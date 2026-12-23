package flutterbridge

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/chains"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// Public addresses are scoped to one profile and chain. The checksum detects
// accidental corruption or mixing up records, not malicious database edits.
func addressRecord(key, address string) string {
	return fmt.Sprintf("%s:%x", address, sha256.Sum256([]byte(key+":"+address)))
}

func (s *Service) savePublicAddress(key, address string) {
	s.manager.SaveAppConfigValue(key+"/address", addressRecord(key, address))
	s.chainAddresses.Store(key, address)
}

func (s *Service) publicAddress(key string) string {
	if v, ok := s.chainAddresses.Load(key); ok {
		return v.(string)
	}
	var record string
	s.manager.ReadAppConfigValue(key+"/address", &record)
	address, _, ok := strings.Cut(record, ":")
	if !ok || address == "" || record != addressRecord(key, address) {
		return ""
	}
	s.chainAddresses.Store(key, address)
	return address
}

func (s *Service) chainClient() (chains.Client, bool) {
	switch s.manager.NetType() {
	case utils.Mainnet:
		return chains.Mainnet(), true
	case utils.Testnet:
		return chains.Testnet(), true
	default:
		return chains.Client{}, false
	}
}

func (s *Service) profileChains(id string) []string {
	if _, ok := s.chainClient(); !ok || !profileID.MatchString(id) {
		return nil
	}
	var enabled []string
	for _, chain := range []string{chains.SOL, chains.TRX} {
		var active bool
		s.manager.ReadAppConfigValue("profile/"+id+"/"+chain, &active)
		if active {
			enabled = append(enabled, chain)
		}
	}
	return enabled
}

type chainReview struct {
	profile  string
	transfer *chains.Review
}

func (s *Service) chainCall(req request) (any, error) {
	var p struct {
		WalletID                                                       *int
		Chain, Address, Passphrase, Asset, Amount, Recipient, ReviewID string
		ConfirmMainnet                                                 bool
	}
	client, ok := s.chainClient()
	if json.Unmarshal(req.Params, &p) != nil || !ok || (p.Chain != chains.SOL && p.Chain != chains.TRX) {
		return nil, errors.New("invalid network")
	}
	w, err := s.getLoadedWallet(p.WalletID)
	if err != nil {
		return nil, err
	}
	id := w.WalletProfile().ID
	if !profileID.MatchString(id) || !w.IsWalletBackedUp() {
		return nil, errors.New("verify your profile backup first")
	}
	active := false
	for _, chain := range s.profileChains(id) {
		if chain == p.Chain {
			active = true
		}
	}
	if !active {
		return nil, errors.New("enable this network in Add assets first")
	}
	key := "profile/" + id + "/" + p.Chain
	if req.Method == "chainLocal" {
		return object{"transfers": s.cachedActivity(key)}, nil
	}
	if req.Method == "chainAddress" {
		if p.Passphrase == "" {
			if address := s.publicAddress(key); address != "" {
				return object{"address": address}, nil
			}
			return object{"needsUnlock": true}, nil
		}
		words, err := w.DecryptSeed(p.Passphrase)
		if err != nil {
			return nil, errors.New("incorrect spending password")
		}
		// Upgrade all enabled networks together on the first unlock of an older profile.
		for _, chain := range s.profileChains(id) {
			address, err := chains.Address(words, chain)
			if err != nil {
				return nil, err
			}
			s.savePublicAddress("profile/"+id+"/"+chain, address)
		}
		return object{"address": s.publicAddress(key)}, nil
	}
	if s.manager.IsPrivacyModeOn() {
		return nil, errors.New("network privacy is enabled")
	}
	if req.Method == "chainBalance" || req.Method == "chainHistory" {
		if address, ok := s.chainAddresses.Load(key); !ok || address != p.Address {
			return nil, errors.New("unlock this network again")
		}
	}

	// Lock out competing wallet changes until the worker completes.
	return s.launch("", func(parent context.Context) (any, error) {
		ctx, cancel := context.WithTimeout(parent, 25*time.Second)
		defer cancel()
		switch req.Method {
		case "chainBalance":
			b, err := client.Balances(ctx, p.Chain, p.Address)
			if err == nil {
				s.chainBalances.Store(key, b)
				s.balanceRevision.Add(1)
			}
			return b, err
		case "chainHistory":
			rows, err := client.History(ctx, p.Chain, p.Address)
			if err != nil {
				return nil, err
			}
			return object{"transfers": s.rememberActivity(key, rows)}, nil
		case "chainReview":
			s.chainReview = nil
			r, err := client.Prepare(ctx, p.Chain, p.Asset, p.Address, p.Recipient, p.Amount)
			if err != nil {
				return nil, err
			}
			s.chainReview = &chainReview{id, r}
			return r, nil
		case "chainSend":
			review := s.chainReview
			s.chainReview = nil
			if p.ConfirmMainnet != (s.manager.NetType() == utils.Mainnet) || review == nil || review.profile != id || review.transfer.ID != p.ReviewID || review.transfer.Chain != p.Chain {
				return nil, errors.New("review and confirm this transfer again")
			}
			words, err := w.DecryptSeed(p.Passphrase)
			if err != nil {
				return nil, errors.New("incorrect spending password")
			}
			result, err := client.Send(ctx, review.transfer, words)
			if result.Hash != "" {
				s.chainBalances.Delete(key)
				s.balanceRevision.Add(1)
				r := review.transfer
				s.rememberActivity(key, []chains.Activity{{Hash: result.Hash, Time: time.Now().Unix(), State: result.State, Label: r.Amount + " " + r.Asset, Direction: "Sent", To: r.To}})
			}
			return result, err
		}
		return nil, errors.New("unsupported network action")
	})
}

// Scope cached public activity to the verified profile, independent of which
// native wallet is currently used to unlock it.
func (s *Service) cachedActivity(key string) []chains.Activity {
	var data string
	s.manager.ReadAppConfigValue(key+"/activity", &data)
	var rows []chains.Activity
	if data != "" {
		if json.Unmarshal([]byte(data), &rows) != nil {
			return nil
		}
	}
	return rows
}
func (s *Service) rememberActivity(key string, fresh []chains.Activity) []chains.Activity {
	byHash := map[string]chains.Activity{}
	for _, r := range s.cachedActivity(key) {
		byHash[r.Hash] = r
	}
	for _, r := range fresh {
		old := byHash[r.Hash]
		if r.Label == "TRON activity" && strings.HasSuffix(old.Label, " USDT") && r.State != "Failed" {
			continue
		}
		if old.Direction == "Sent" && r.Direction == "" && (r.Label == "Solana activity" || r.Label == "USDT account activity" || r.Label == "TRON activity") {
			r.Direction = old.Direction
			r.Label = old.Label
			r.To = old.To
		}
		byHash[r.Hash] = r
	}
	rows := make([]chains.Activity, 0, len(byHash))
	for _, r := range byHash {
		rows = append(rows, r)
	}
	sort.Slice(rows, func(i, j int) bool {
		if rows[i].Time == rows[j].Time {
			return rows[i].Hash < rows[j].Hash
		}
		return rows[i].Time > rows[j].Time
	})
	data, err := json.Marshal(rows)
	if err == nil {
		s.manager.SaveAppConfigValue(key+"/activity", string(data))
	}
	return rows
}
