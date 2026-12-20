package flutterbridge

import (
	"github.com/crypto-power/cryptopower/libwallet/assets/btc"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	"github.com/crypto-power/cryptopower/libwallet/assets/ltc"

	"encoding/json"
	"errors"
	"fmt"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"reflect"
	"strings"
	"time"
)

type recipient struct{ Address, Amount string }
type plan struct {
	WalletID        *int
	AccountNumber   *int32
	Address, Amount string
	SendMax         bool
	Recipients      []recipient
	Inputs          []string
}
type sendDraft struct {
	plan    plan
	id      uint64
	expires time.Time
	fee     int64
	author  any
}

// Retain the reviewed transaction. Rebuilding it at confirmation could silently
// change selected inputs, change output, or the amount sent by Send Max.
func (s *Service) sendPrepare(raw json.RawMessage) (object, error) {
	s.draft = nil
	var p plan
	if json.Unmarshal(raw, &p) != nil || p.AccountNumber == nil {
		return nil, errors.New("invalid source account")
	}
	a, e := s.getLoadedWallet(p.WalletID)
	if e != nil {
		return nil, e
	}
	if a.IsWatchingOnlyWallet() || !accountCanSendReceive(a, *p.AccountNumber) {
		return nil, errors.New("unavailable spending account")
	}
	if len(p.Recipients) > 63 || p.SendMax && (len(p.Recipients) > 0 || len(p.Inputs) > 0) {
		return nil, errors.New("send max requires one destination and automatic coin selection")
	}
	var selected []*w.UnspentOutput
	if len(p.Inputs) > 0 {
		outputs, err := a.UnspentOutputs(*p.AccountNumber)
		if err != nil {
			return nil, err
		}
		coins := map[string]*w.UnspentOutput{}
		for _, u := range outputs {
			if u.Spendable {
				coins[outpoint(u)] = u
			}
		}
		for _, id := range p.Inputs {
			u := coins[id]
			if u == nil {
				return nil, errors.New("selected output unavailable")
			}
			delete(coins, id)
			selected = append(selected, u)
		}
	}
	if e = a.NewUnsignedTx(*p.AccountNumber, selected); e != nil {
		return nil, e
	}
	var total int64
	for i, r := range append([]recipient{{p.Address, p.Amount}}, p.Recipients...) {
		address := strings.TrimSpace(r.Address)
		if address == "" {
			return nil, errors.New("destination address required")
		}
		var amount int64
		if !p.SendMax {
			amount, e = parseCoinAmount(r.Amount)
			if e != nil {
				return nil, e
			}
			if total+amount < total {
				return nil, errors.New("total too large")
			}
			total += amount
		}
		if e = a.AddSendDestination(i, address, amount, p.SendMax); e != nil {
			return nil, fmt.Errorf("destination %d: %w", i+1, e)
		}
	}
	fee, e := a.EstimateFeeAndSize()
	if e != nil {
		return nil, e
	}
	if p.SendMax {
		if fee.Change == nil || fee.Change.UnitValue <= 0 {
			return nil, errors.New("no spendable change for send max")
		}
		total = fee.Change.UnitValue
		p.Amount = ""
	}
	s.sequence++
	s.draft = &sendDraft{p, s.sequence, time.Now().Add(5 * time.Minute), fee.Fee.UnitValue, author(a)}
	return object{"amount": a.ToAmount(total).String(), "fee": a.ToAmount(fee.Fee.UnitValue).String(), "draft": s.sequence, "estimatedSize": fee.EstimatedSignedSize}, nil
}
func (s *Service) sendBroadcast(raw json.RawMessage) (map[string]string, error) {
	var p struct {
		plan
		Draft             uint64
		Passphrase, Label string
	}
	if json.Unmarshal(raw, &p) != nil || p.Passphrase == "" {
		return nil, errors.New("transaction and password required")
	}
	if p.SendMax {
		p.Amount = ""
	}
	d := s.draft
	s.draft = nil
	if d == nil || p.Draft != d.id || time.Now().After(d.expires) || !reflect.DeepEqual(p.plan, d.plan) {
		return nil, errors.New("review transaction again")
	}
	a, e := s.getLoadedWallet(p.WalletID)
	if e != nil {
		return nil, e
	}
	if a.IsWatchingOnlyWallet() || d.author == nil || author(a) != d.author {
		return nil, errors.New("wallet transaction changed")
	}
	fee, e := a.EstimateFeeAndSize()
	if e != nil {
		return nil, e
	}
	if fee.Fee.UnitValue != d.fee {
		return nil, errors.New("transaction fee changed")
	}
	hash, e := a.Broadcast(p.Passphrase, strings.TrimSpace(p.Label))
	if e != nil {
		return nil, e
	}
	return map[string]string{"hash": hash}, nil
}
func author(a w.Asset) any {
	switch v := a.(type) {
	case *dcr.Asset:
		return v.GetUnsignedTx()
	case *btc.Asset:
		return v.GetUnsignedTx()
	case *ltc.Asset:
		return v.GetUnsignedTx()
	}
	return nil
}
