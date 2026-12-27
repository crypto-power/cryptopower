package flutterbridge

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	"github.com/ethereum/go-ethereum/common"
)

type evmRequest struct {
	ProfileID                                            string
	ConfirmMainnet                                       bool
	Speed                                                string
	Cursor                                               *evm.Cursor
	Token                                                evm.Token
	ChainID                                              int64
	Asset, Amount, Recipient, ReviewID, Passphrase, Seed string
	Hash                                                 common.Hash
}

// evmCall is dispatched after the same startup lock as native wallets.
// Only public network operations run asynchronously. Seeds are never
// retained as pollable operation results.
func (s *Service) evmCall(req request) (any, error) {
	networks := evm.Networks(string(s.manager.NetType()))
	if len(networks) == 0 {
		return nil, errors.New("EVM accounts unavailable on this network")
	}

	var p evmRequest
	if len(req.Params) > 0 && json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid EVM parameters")
	}
	if p.ProfileID != "" && (!profileID.MatchString(p.ProfileID) || req.Method == "evmCreate" || req.Method == "evmRestore") {
		return nil, errors.New("invalid EVM profile")
	}
	v := s.vault(p.ProfileID)
	prefix := p.ProfileID + "/"
	mainnet := string(s.manager.NetType()) == "mainnet"
	if mainnet && !p.ConfirmMainnet {
		switch req.Method {
		case "evmCreate", "evmRestore", "evmSend":
			return nil, errors.New("explicit mainnet confirmation required")
		}
	}
	switch req.Method {
	case "evmCreate", "evmRestore":
		if err := v.Create(p.Passphrase, p.Seed, req.Method == "evmRestore"); err != nil {
			return nil, err
		}
	case "evmGetSeed":
		seed, err := v.Seed(p.Passphrase)
		return object{"value": seed}, err
	case "evmVerifySeed":
		ok, err := v.Verify(p.Passphrase, p.Seed)
		return object{"verified": ok}, err
	}
	from, verified, err := v.Account()
	if err == nil && verified {
		err = v.LoadTokens(networks)
	}
	if err != nil {
		// The aggregate list must remain usable even if the standalone
		// account or its token file cannot be read. All direct calls fail closed.
		if req.Method != "evmWallets" || p.ProfileID != "" {
			return nil, err
		}
		verified = false
	}
	unavailable := err != nil
	switch req.Method {
	case "evmCreate", "evmRestore", "evmStatus", "evmWallets":
		info := object{"mainnet": mainnet, "networks": selectedNetworks(networks, s.evmSelection(p.ProfileID)), "exists": from != (common.Address{}), "verified": verified, "privacy": s.manager.IsPrivacyModeOn()}
		if req.Method == "evmWallets" || req.Method == "evmStatus" {
			balances := object{}
			if verified {
				s.evmBalances.Range(func(k, v any) bool {
					if key, ok := strings.CutPrefix(k.(string), prefix); ok {
						balances[key] = v
					}
					return true
				})
			}
			info["balances"] = balances
		}
		if req.Method == "evmWallets" {
			if state, ok := s.evmDiscovery.Load(p.ProfileID); ok {
				info["discovery"] = state
			}
			if p.ProfileID == "" {
				info["unavailable"] = unavailable
				vaults, err := s.profileVaults()
				if err != nil {
					return nil, err
				}
				names := map[string]string{}
				for _, w := range s.manager.AllWallets() {
					profile := w.WalletProfile()
					names[profile.ID] = profile.Name
				}
				for id, row := range s.verifiedProfiles() {
					names[id] = row.Name
				}
				var profiles []object
				for _, vault := range vaults {
					id := vault.id
					name := names[id]
					if name == "" {
						name = "EVM · " + id[:8]
					}
					profiles = append(profiles, object{"id": id, "name": name, "unavailable": vault.unreadable})
				}
				info["profiles"] = profiles
			}
			return info, nil
		}
		if verified {
			info["address"] = from.Hex()
			rows, err := v.History()
			if err != nil {
				info["historyError"] = true
			} else {
				info["transfers"] = rows
			}
		}
		return info, nil
	}
	if !verified {
		return nil, errors.New("verify your EVM backup first")
	}
	if s.manager.IsPrivacyModeOn() {
		return nil, errors.New("network privacy is enabled")
	}
	if state, _ := s.evmDiscovery.Load(p.ProfileID); state == "running" {
		return nil, errors.New("account discovery in progress, try again shortly")
	}
	if req.Method == "evmRefreshAssets" {
		if err := s.discoverEVM(p.ProfileID); err != nil {
			return nil, err
		}
		return object{}, nil
	}
	var n evm.Network
	for _, net := range networks {
		if net.ID == p.ChainID {
			n = net
		}
	}
	if n.ID == 0 {
		return nil, errors.New("unsupported EVM network")
	}
	// Only one worker may read or replace a review at a time. launch enforces
	// this without blocking unrelated wallet calls while waiting for the RPC.
	return s.launch("evm", func(parent context.Context) (any, error) {
		ctx, cancel := context.WithTimeout(parent, 25*time.Second)
		defer cancel()
		switch req.Method {
		case "evmInspectToken", "evmImportToken":
			token, err := n.InspectToken(ctx, p.Asset)
			if err != nil {
				return nil, err
			}
			if req.Method == "evmImportToken" {
				if token != p.Token {
					return nil, errors.New("token metadata changed. Review the contract again")
				}
				s.evmReview = nil
				return token, v.SetToken(n.ID, token, true)
			}
			return token, nil
		case "evmRemoveToken":
			s.evmReview = nil
			return object{}, v.SetToken(n.ID, p.Token, false)
		case "evmHistory":
			page, err := n.Activity(ctx, from, p.Cursor)
			if err != nil {
				return nil, err
			}
			page.Rows, err = v.MergeHistory(page.Rows)
			return page, err
		case "evmBalance":
			amount, err := n.Balance(ctx, from, p.Asset)
			if err == nil {
				s.evmBalances.Store(prefix+fmt.Sprintf("%d/%s", n.ID, p.Asset), amount)
				s.balanceRevision.Add(1)
			}
			return object{"amount": amount}, err
		case "evmSpeedUp":
			s.evmReview = nil
			r, err := n.SpeedUp(ctx, from, p.Hash)
			if err != nil {
				return nil, err
			}
			s.evmReview = r
			return r, nil
		case "evmReview":
			s.evmReview = nil
			r, err := n.ReviewWithSpeed(ctx, from, p.Recipient, p.Amount, p.Asset, p.Speed)
			if err != nil {
				return nil, err
			}
			s.evmReview = r
			return r, nil
		case "evmSend":
			r := s.evmReview
			s.evmReview = nil
			if r == nil || r.ID != p.ReviewID || r.Network.ID != n.ID || r.From != from {
				return nil, errors.New("review this transfer again")
			}
			hash, err := v.Send(ctx, r, p.Passphrase)
			if hash == (common.Hash{}) {
				return nil, err
			}
			s.evmBalances.Clear()
			s.balanceRevision.Add(1)
			state := "Submitted"
			if err != nil {
				state = "Broadcast uncertain. Check the hash before retrying"
			}
			row := evm.Transfer{Replaces: r.Replaces, ChainID: n.ID, Hash: hash, Label: r.Amount + " " + r.Asset, State: state,
				From: from.Hex(), To: r.Recipient.Hex(), Contract: r.Contract, Direction: "Sent", Time: time.Now().Unix()}
			if err := v.Remember(row); err != nil {
				row.State += ". History unavailable. Save the transaction hash"
			}
			return row, nil
		case "evmReceipt":
			if p.Hash == (common.Hash{}) {
				return nil, errors.New("missing transfer hash")
			}
			state, err := n.Receipt(ctx, p.Hash)
			if err == nil {
				if saveErr := v.Remember(evm.Transfer{ChainID: n.ID, Hash: p.Hash, State: state}); saveErr != nil {
					state += ". History unavailable"
				}
			}
			return object{"state": state}, err
		}
		return nil, errors.New("unknown EVM operation")
	})
}

// discoverEVM fetches the first activity page and known token balances.
// The existing history screen can continue paging on each network. No
// password or recovery material is captured by this background operation.
func (s *Service) discoverEVM(id string) error {
	v := s.vault(id)
	from, verified, err := v.Account()
	if err != nil || !verified {
		return errors.New("profile vault unavailable")
	}
	networks := evm.Networks(string(s.manager.NetType()))
	networks = selectedNetworks(networks, s.evmSelection(id))
	s.evmDiscovery.Store(id, "running")
	_, err = s.launch("evm-discovery-"+id, func(parent context.Context) (any, error) {
		ctx, cancel := context.WithTimeout(parent, 25*time.Second)
		defer cancel()
		var mu sync.Mutex
		var rows []evm.Transfer
		var group sync.WaitGroup
		partial := false
		for _, n := range networks {
			group.Go(func() {
				assets := []string{n.Symbol}
				for _, token := range n.Tokens {
					assets = append(assets, token.Contract)
				}
				failed := false
				for _, asset := range assets {
					amount, err := n.Balance(ctx, from, asset)
					if err != nil {
						failed = true
						continue
					}
					s.evmBalances.Store(fmt.Sprintf("%s/%d/%s", id, n.ID, asset), amount)
					s.balanceRevision.Add(1)
				}
				page, err := n.Activity(ctx, from, nil)
				mu.Lock()
				defer mu.Unlock()
				partial = partial || failed || err != nil
				if err == nil {
					rows = append(rows, page.Rows...)
				}
			})
		}
		group.Wait()
		if len(rows) > 0 {
			if _, err := v.MergeHistory(rows); err != nil {
				partial = true
			}
		}
		if partial {
			s.evmDiscovery.Store(id, "partial")
		} else {
			s.evmDiscovery.Delete(id)
		}
		return object{}, nil
	})
	if err != nil {
		s.evmDiscovery.Delete(id)
	}
	return err
}
