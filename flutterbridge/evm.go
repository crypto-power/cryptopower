package flutterbridge

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"path/filepath"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	"github.com/ethereum/go-ethereum/common"
)

type evmRequest struct {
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
	v := evm.Vault{File: filepath.Join(s.manager.RootDir(), "evm", string(s.manager.NetType()), "account.json")}
	var p evmRequest
	if len(req.Params) > 0 && json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid EVM parameters")
	}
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
	if err != nil {
		return nil, err
	}
	if verified {
		if err := v.LoadTokens(networks); err != nil {
			return nil, err
		}
	}
	switch req.Method {
	case "evmCreate", "evmRestore", "evmStatus", "evmWallets":
		info := object{"mainnet": mainnet, "networks": networks, "exists": from != (common.Address{}), "verified": verified, "privacy": s.manager.IsPrivacyModeOn()}
		if req.Method == "evmWallets" {
			balances := object{}
			if verified {
				s.evmBalances.Range(func(k, v any) bool { balances[k.(string)] = v; return true })
			}
			info["balances"] = balances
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
				s.evmBalances.Store(fmt.Sprintf("%d/%s", n.ID, p.Asset), amount)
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
