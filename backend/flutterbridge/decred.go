package flutterbridge

import (
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"sort"
	"strings"

	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// Progress describes balances in the two designated accounts. Unrelated
// accounts count toward walletBalance only, as in Gio.
func mixerBalances(accounts []*w.Account, mixed, unmixed int32) object {
	var total, mixedAmount, unmixedAmount int64
	rows := make([]object, 0, len(accounts))
	for _, account := range accounts {
		if account == nil || account.Balance == nil || account.Balance.Total == nil {
			continue
		}
		amount := account.Balance.Total.ToInt()
		total += amount
		if account.Number < 0 || account.Number == 2147483647 {
			continue
		}
		rows = append(rows, object{"name": account.Name, "number": account.Number})
		switch account.Number {
		case mixed:
			mixedAmount = amount
		case unmixed:
			unmixedAmount = amount
		}
	}
	var progress float64
	if sum := mixedAmount + unmixedAmount; sum > 0 {
		progress = float64(mixedAmount) / float64(sum)
	}
	return object{
		"walletBalance": dcr.Amount(total).String(), "mixedBalance": dcr.Amount(mixedAmount).String(),
		"unmixedBalance": dcr.Amount(unmixedAmount).String(), "progress": progress, "accounts": rows,
	}
}

type mixerSummary struct {
	Phase          string   `json:"phase,omitempty"`
	UnmixedBalance string   `json:"unmixedBalance,omitempty"`
	Progress       *float64 `json:"progress,omitempty"`
}

func mixerActivity(wallet w.Asset) (bool, string) {
	if b := btcMixerFor(wallet); b != nil {
		return b.BitcoinMixerActivity()
	}
	a, ok := wallet.(*dcr.Asset)
	return ok && a.IsAccountMixerActive(), ""
}

// A temporary balance error should not hide a running mixer or prevent
// loading the rest of the wallet. Never run a readiness scan for Overview.
func activeMixerSummary(wallet w.Asset) *mixerSummary {
	if b := btcMixerFor(wallet); b != nil {
		active, phase := b.BitcoinMixerActivity()
		if !active {
			return nil
		}
		summary := &mixerSummary{Phase: phase}
		if state, err := b.BitcoinMixerStatus(); err == nil {
			summary.UnmixedBalance, _ = state["unmixedBalance"].(string)
		}
		return summary
	}
	a, ok := wallet.(*dcr.Asset)
	if !ok || !a.IsAccountMixerActive() {
		return nil
	}
	summary := &mixerSummary{}
	accounts, err := a.GetAccountsRaw()
	if err != nil || accounts == nil {
		return summary
	}
	b := mixerBalances(accounts.Accounts, a.MixedAccountNumber(), a.UnmixedAccountNumber())
	summary.UnmixedBalance = b["unmixedBalance"].(string)
	progress := b["progress"].(float64)
	summary.Progress = &progress
	return summary
}

// Changing the mixed account also changes which funds can be spent. Require
// a fresh, explicit choice and never swap the existing privacy roles.
func validateMixerChange(p featureParams, mixed, unmixed int32) error {
	if p.Choice != "reassign" || p.Name != "" || p.Value != fmt.Sprintf("%d/%d", mixed, unmixed) {
		return errors.New("refresh the mixer accounts and review the change")
	}
	if p.Account == nil || p.Other == nil || *p.Account <= 0 || *p.Other <= 0 || *p.Account == 2147483647 || *p.Other == 2147483647 ||
		*p.Account == *p.Other || *p.Account == unmixed || *p.Other == mixed || (*p.Account == mixed && *p.Other == unmixed) {
		return errors.New("select distinct dedicated accounts without reversing the existing roles")
	}
	return nil
}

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
		accounts, err := a.GetAccountsRaw()
		if err != nil {
			return nil, err
		}
		mixed, unmixed := a.MixedAccountNumber(), a.UnmixedAccountNumber()
		result := mixerBalances(accounts.Accounts, mixed, unmixed)
		configured, active := a.AccountMixerConfigIsSet(), a.IsAccountMixerActive()
		synced := a.IsSynced() && !a.IsRescanning()
		result["mixed"], result["unmixed"] = mixed, unmixed
		result["configured"], result["active"], result["synced"] = configured, active, synced
		result["watchOnly"] = a.IsWatchingOnlyWallet()
		result["canReassign"] = configured && !active && !a.IsAutoTicketsPurchaseActive() && !a.IsRescanning() && !a.IsWatchingOnlyWallet()
		if configured && !active && synced && unmixed >= 0 {
			ready, e := a.ReadyToMix(a.GetWalletID())
			if e != nil {
				return nil, e
			}
			result["ready"] = ready
		}
		return result, nil
	}
	if method == "staking" {
		overview, err := a.StakingOverview()
		if err != nil {
			return nil, err
		}
		vsps := []object{}
		for _, v := range a.KnownVSPs() {
			if m.IsHTTPAPIPrivacyModeOff(utils.VspAPI) && v != nil && v.VspInfoResponse != nil && !v.VspClosed {
				vsps = append(vsps, object{"host": v.Host, "fee": v.FeePercentage})
			}
		}
		sort.Slice(vsps, func(i, j int) bool { return vsps[i]["host"].(string) < vsps[j]["host"].(string) })
		result := object{"summary": overview, "vspEnabled": m.IsHTTPAPIPrivacyModeOff(utils.VspAPI), "mixerConfigured": a.AccountMixerConfigIsSet(), "watchOnly": a.IsWatchingOnlyWallet(), "vsps": vsps, "auto": a.IsAutoTicketsPurchaseActive(), "synced": a.IsSynced()}
		if a.IsSynced() {
			if price, e := a.TicketPrice(); e == nil {
				result["price"] = price.TicketPrice
				result["formatted"] = a.ToAmount(price.TicketPrice).String()
			}
		}
		return result, nil
	}
	if method == "proposalDescription" {
		if m.IsPrivacyModeOn() || !m.IsHTTPAPIPrivacyModeOff(utils.GovernanceHTTPAPI) || m.Politeia == nil {
			return nil, errors.New("enable Governance API in settings")
		}
		if m.NetType() == utils.Testnet {
			return s.browseDescription(p.Token)
		}
		item, err := m.Politeia.GetProposalRaw(p.Token)
		if err != nil || item == nil || p.Token == "" {
			return nil, errors.New("proposal unavailable")
		}
		if item.IndexFile != "" && item.IndexFileVersion == item.Version {
			return object{"body": item.IndexFile}, nil
		}
		return s.launch("description", func(ctx context.Context) (any, error) {
			body, err := m.Politeia.FetchProposalDescription(item.Token)
			if err != nil {
				return nil, err
			}
			return object{"body": body}, ctx.Err()
		})
	}
	if method == "governance" {
		if m.Politeia == nil {
			return nil, errors.New("proposal service unavailable")
		}
		rows, err := s.proposalRows(100, p.Name)
		if err != nil {
			return nil, err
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
		return object{"browseOnly": m.NetType() == utils.Testnet, "proposals": rows, "agendas": agendas, "choices": choices, "keys": keys}, nil
	}
	gate := func(k utils.HTTPAPIType) error {
		if m.IsPrivacyModeOn() || !m.IsHTTPAPIPrivacyModeOff(k) {
			return errors.New("enable this service in Network Privacy settings")
		}
		return nil
	}
	switch method {
	case "governanceSync":
		if err := gate(utils.GovernanceHTTPAPI); err != nil {
			return nil, err
		}
		if m.NetType() == utils.Testnet && p.Choice == "public" {
			return s.launch("governance", s.browseProposals)
		}
		if m.NetType() != utils.Testnet && m.NetType() != utils.Mainnet {
			return nil, errors.New("governance unavailable on this network")
		}
		return s.launch("governance", func(ctx context.Context) (any, error) {
			if m.NetType() == utils.Testnet {
				if err := m.ConsensusAgenda.Sync(ctx); err != nil {
					return nil, errors.New("agenda status unavailable on Testnet. Showing local consensus changes")
				}
				return object{}, nil
			}
			var failures []error
			defer s.proposalRevision.Add(1)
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
		return s.launch("vsp", func(ctx context.Context) (any, error) { return nil, a.RefreshProviders(ctx) })
	case "stopBuyer":
		return nil, a.StopAutoTicketsPurchase()
	case "mixerStop":
		// A block notification can finish the last mix between the UI's
		// status read and its stop request. The requested state is already
		// reached in that case.
		err := a.StopAccountMixer()
		if err != nil && a.AccountMixerConfigIsSet() && !a.IsAccountMixerActive() {
			return nil, nil
		}
		return nil, err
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
		if a.IsAccountMixerActive() || a.IsAutoTicketsPurchaseActive() || a.IsRescanning() {
			return nil, errors.New("finish mixing, ticket buying and rescanning before changing accounts")
		}
		configured := a.AccountMixerConfigIsSet()
		if configured {
			if err := validateMixerChange(p, a.MixedAccountNumber(), a.UnmixedAccountNumber()); err != nil {
				return nil, err
			}
		} else if p.Choice != "" {
			return nil, errors.New("set up the mixer first")
		}
		if p.Name == "automatic" {
			err = a.CreateMixerAccounts("Mixed", "Unmixed", p.Passphrase)
		} else {
			if !validAccount(p.Account) || !validAccount(p.Other) || *p.Account == *p.Other || *p.Account == 0 || *p.Other == 0 {
				return nil, errors.New("select two different dedicated accounts")
			}
			err = a.SetAccountMixerConfig(*p.Account, *p.Other, p.Passphrase)
		}
		if err != nil {
			return nil, err
		}
		if s.draft != nil && s.draft.plan.WalletID != nil && *s.draft.plan.WalletID == a.GetWalletID() {
			s.draft = nil
		}
		if s.quote != nil && (s.quote.order.SourceWalletID == a.GetWalletID() || s.quote.order.DestinationWalletID == a.GetWalletID()) {
			s.quote = nil
		}
		return object{}, nil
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
		if !a.AccountMixerConfigIsSet() {
			return nil, errors.New("set up mixed and unmixed accounts before buying tickets")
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
		if m.NetType() != utils.Mainnet {
			return nil, errors.New("public proposals are read only on this network")
		}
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
