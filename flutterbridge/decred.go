package flutterbridge

import (
	"context"
	"encoding/hex"
	"errors"
	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"strings"
)

func (s *Service) decred(method string, p featureParams) (any, error) {
	asset, err := s.getLoadedWallet(p.WalletID)
	if err != nil {
		return nil, err
	}
	a, ok := asset.(*dcr.Asset)
	if !ok {
		return nil, errors.New("select an open DCR wallet")
	}
	m := s.manager
	if method == "mixer" {
		return object{"configured": a.AccountMixerConfigIsSet(), "active": a.IsAccountMixerActive(), "mixed": a.MixedAccountNumber(), "unmixed": a.UnmixedAccountNumber()}, nil
	}
	if method == "staking" {
		overview, err := a.StakingOverview()
		if err != nil {
			return nil, err
		}
		vsps := []object{}
		for _, v := range a.KnownVSPs() {
			if v != nil && v.VspInfoResponse != nil {
				vsps = append(vsps, object{"host": v.Host, "fee": v.FeePercentage})
			}
		}
		result := object{"summary": overview, "vsps": vsps, "auto": a.IsAutoTicketsPurchaseActive(), "synced": a.IsSynced()}
		if a.IsSynced() {
			if price, e := a.TicketPrice(); e == nil {
				result["price"] = price.TicketPrice
				result["formatted"] = a.ToAmount(price.TicketPrice).String()
			}
		}
		return result, nil
	}
	if method == "governance" {
		proposals, err := m.Politeia.GetProposalsRaw(libwallet.ProposalCategoryAll, 0, 100, true, p.Name)
		if err != nil {
			return nil, err
		}
		rows := []object{}
		for _, q := range proposals {
			rows = append(rows, object{"token": q.Token, "name": q.Name, "author": q.Username, "category": q.Category, "active": q.Category == libwallet.ProposalCategoryActive})
		}
		agendas, err := m.AllVoteAgendas(true)
		if err != nil {
			return nil, err
		}
		choices, err := a.AgendaChoices("")
		if err != nil {
			return nil, err
		}
		keys := []object{}
		for _, key := range m.PiKeys() {
			id := hex.EncodeToString(key)
			policies, e := a.TreasuryPolicies(id, "")
			if e != nil {
				return nil, e
			}
			policy := "abstain"
			for _, item := range policies {
				if item.TicketHash == "" {
					policy = item.Policy
				}
			}
			keys = append(keys, object{"key": id, "policy": policy})
		}
		return object{"proposals": rows, "agendas": agendas, "choices": choices, "keys": keys}, nil
	}
	gate := func(k utils.HTTPAPIType) error {
		if !m.IsHTTPAPIPrivacyModeOff(k) {
			return errors.New("enable this service in Network Privacy settings")
		}
		return nil
	}
	switch method {
	case "governanceSync":
		if err := gate(utils.GovernanceHTTPAPI); err != nil {
			return nil, err
		}
		return s.start(func(ctx context.Context) (any, error) {
			var failures []error
			if err := m.Politeia.SyncOnce(ctx); err != nil {
				failures = append(failures, errors.New("proposal service unavailable"))
			}
			if ctx.Err() != nil {
				return nil, ctx.Err()
			}
			if err := m.ConsensusAgenda.Sync(ctx); err != nil {
				failures = append(failures, errors.New("agenda service unavailable"))
			}
			return nil, errors.Join(failures...)
		})
	case "vspRefresh":
		if err := gate(utils.VspAPI); err != nil {
			return nil, err
		}
		return s.start(func(ctx context.Context) (any, error) { a.ReloadVSPList(ctx); return nil, ctx.Err() })
	case "stopBuyer":
		return nil, a.StopAutoTicketsPurchase()
	case "mixerStop":
		return nil, a.StopAccountMixer()
	}
	if a.IsWatchingOnlyWallet() {
		return nil, errors.New("watch-only wallet")
	}
	if method != "proposalDetails" && p.Passphrase == "" {
		return nil, errors.New("wallet password required")
	}
	validAccount := func(n *int32) bool {
		if n == nil || *n < 0 || *n == 2147483647 {
			return false
		}
		_, err := a.GetAccount(*n)
		return err == nil
	}
	if method == "mixerSetup" {
		if a.AccountMixerConfigIsSet() || a.IsAccountMixerActive() {
			return nil, errors.New("mixer already configured")
		}
		if p.Name == "automatic" {
			return nil, a.CreateMixerAccounts("Mixed", "Unmixed", p.Passphrase)
		}
		if !validAccount(p.Account) || !validAccount(p.Other) || *p.Account == *p.Other {
			return nil, errors.New("select two different accounts")
		}
		return nil, a.SetAccountMixerConfig(*p.Account, *p.Other, p.Passphrase)
	}
	if !a.IsSynced() {
		return nil, errors.New("sync the wallet first")
	}
	switch method {
	case "mixerStart":
		if !a.AccountMixerConfigIsSet() || a.IsAccountMixerActive() {
			return nil, errors.New("check mixer setup and current status")
		}
		return nil, a.StartAccountMixer(p.Passphrase)
	case "autoBuyer", "purchase":
		if err := gate(utils.VspAPI); err != nil {
			return nil, err
		}
		if !validAccount(p.Account) || a.IsAutoTicketsPurchaseActive() {
			return nil, errors.New("check the account and ticket buyer status")
		}
		for _, v := range a.KnownVSPs() {
			if v == nil || v.Host != p.Host || v.VspInfoResponse == nil {
				continue
			}
			if method == "autoBuyer" {
				reserve, e := parseCoinAmount(p.Value)
				if e != nil {
					return nil, e
				}
				return s.start(func(ctx context.Context) (any, error) {
					provider, e := a.VerifiedProvider(v)
					if e != nil {
						return nil, e
					}
					if ctx.Err() != nil {
						return nil, ctx.Err()
					}
					if e := a.UnlockWallet(p.Passphrase); e != nil {
						return nil, e
					}
					a.LockWallet()
					a.SetAutoTicketsBuyerConfig(v.Host, *p.Account, reserve)
					return nil, a.StartTicketBuyerWithProvider(p.Passphrase, provider)
				})
			}
			if p.Count < 1 || p.Count > 64 {
				return nil, errors.New("choose 1 to 64 tickets")
			}
			price, e := a.TicketPrice()
			if e != nil {
				return nil, e
			}
			if price.TicketPrice != p.Price {
				return nil, errors.New("ticket price changed, refresh and review again")
			}
			return s.start(func(ctx context.Context) (any, error) {
				provider, e := a.VerifiedProvider(v)
				if e != nil {
					return nil, e
				}
				if ctx.Err() != nil {
					return nil, ctx.Err()
				}
				latest, e := a.TicketPrice()
				if e != nil {
					return nil, e
				}
				if latest.TicketPrice != p.Price {
					return nil, errors.New("ticket price changed, refresh and review again")
				}
				hashes, e := a.PurchaseTickets(*p.Account, p.Count, provider.Host, p.Passphrase, provider.PubKey)
				if e != nil {
					return nil, e
				}
				return object{"hashes": hashes}, nil
			})
		}
		return nil, errors.New("refresh the VSP list and select a known provider")
	}
	if err := gate(utils.GovernanceHTTPAPI); err != nil {
		return nil, err
	}
	switch method {
	case "agendaVote":
		if !validAccount(p.Account) || p.Token == "" || p.Choice == "" {
			return nil, errors.New("missing account or vote")
		}
		return s.start(func(context.Context) (any, error) {
			return nil, a.SetVoteChoice(*p.Account, p.Token, p.Choice, "", p.Passphrase)
		})
	case "treasuryVote":
		for _, k := range m.PiKeys() {
			if hex.EncodeToString(k) == p.Token && (p.Choice == "yes" || p.Choice == "no" || p.Choice == "abstain") {
				return s.start(func(context.Context) (any, error) {
					return nil, a.SetTreasuryPolicy(p.Token, p.Choice, "", p.Passphrase)
				})
			}
		}
	case "proposalDetails", "proposalVote":
		if strings.TrimSpace(p.Token) == "" {
			return nil, errors.New("missing proposal")
		}
		proposal, e := m.Politeia.GetProposalRaw(p.Token)
		if e != nil {
			return nil, e
		}
		if proposal == nil || proposal.Category != libwallet.ProposalCategoryActive {
			return nil, errors.New("proposal is not active")
		}
		return s.start(func(ctx context.Context) (any, error) {
			d, e := m.Politeia.ProposalVoteDetailsRaw(ctx, a.Internal().DCR, p.Token)
			if e != nil {
				return nil, e
			}
			if d == nil {
				return nil, errors.New("vote details unavailable")
			}
			if method == "proposalDetails" {
				return object{"eligible": len(d.EligibleTickets), "yes": d.YesVotes, "no": d.NoVotes}, nil
			}
			if p.Count < 1 || int(p.Count) != len(d.EligibleTickets) {
				return nil, errors.New("review eligible tickets again")
			}
			bit := libwallet.VoteBitYes
			if p.Choice == "no" {
				bit = libwallet.VoteBitNo
			} else if p.Choice != "yes" {
				return nil, errors.New("choose yes or no")
			}
			votes := make([]*libwallet.ProposalVote, 0, len(d.EligibleTickets))
			for _, t := range d.EligibleTickets {
				votes = append(votes, libwallet.WrapVote(t.Hash, t.Address, bit))
			}
			return nil, m.Politeia.CastVotes(ctx, a.Internal().DCR, libwallet.ConvertVotes(votes), p.Token, p.Passphrase)
		})
	}
	return nil, errors.New("invalid action")
}
