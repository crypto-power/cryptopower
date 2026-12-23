package flutterbridge

import (
	"github.com/crypto-power/cryptopower/libwallet/assets/btc"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	"github.com/crypto-power/cryptopower/libwallet/assets/ltc"

	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

type recipient struct{ Address, Amount string }
type plan struct {
	WalletID        *int
	AccountNumber   *int32
	Address, Amount string
	SendMax         bool
	Recipients      []recipient
	Inputs          []string
	FeeRate         *int64 // Sat/kvB (BTC) or Lit/kvB (LTC). Omit for wallet default.
}

const processingOutputID = -1

type processingReview struct {
	ServiceFee        string `json:"serviceFee"`
	ServiceFeeAddress string `json:"serviceFeeAddress"`
}
type sendDraft struct {
	processingReview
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
	if !accountCanSpend(a, *p.AccountNumber) {
		return nil, errors.New("unavailable spending account")
	}
	if !a.IsSynced() || a.IsRescanning() || a.ConnectedPeers() < 1 {
		return nil, errors.New("wait for wallet sync and a peer connection before sending")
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
	if p.FeeRate != nil {
		tx, ok := author(a).(interface{ SetFeeRatePerKVByte(int64) error })
		if !ok {
			return nil, errors.New("manual fee rates are available for BTC and LTC only")
		}
		if e = tx.SetFeeRatePerKVByte(*p.FeeRate); e != nil {
			return nil, e
		}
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
	var processing processingReview
	if address, amount := sendServiceFee(a); amount > 0 {
		if total+amount < total {
			return nil, errors.New("total including processing fee too large")
		}
		// Reserve a separate output before coin selection, including for Send Max.
		if e = a.AddSendDestination(processingOutputID, address, amount, false); e != nil {
			return nil, fmt.Errorf("processing fee: %w", e)
		}
		processing = processingReview{a.ToAmount(amount).String(), address}
	}
	fee, e := a.EstimateFeeAndSize()
	if e != nil {
		// The transaction author also reports too few confirmations when
		// there are no inputs at all. Check the current source account.
		if balance, err := a.GetAccountBalance(*p.AccountNumber); err == nil {
			return nil, feeEstimateError(balance, e)
		}
		return nil, e
	}
	if p.FeeRate != nil && *p.FeeRate != fee.FeeRate {
		return nil, errors.New("wallet did not apply the requested fee rate")
	}
	if p.SendMax {
		if fee.Change == nil || fee.Change.UnitValue <= 0 {
			return nil, errors.New("no spendable change for send max")
		}
		total = fee.Change.UnitValue
		p.Amount = ""
	}
	s.sequence++
	s.draft = &sendDraft{processingReview: processing, plan: p, id: s.sequence,
		expires: time.Now().Add(5 * time.Minute), fee: fee.Fee.UnitValue, author: author(a)}
	unit := "B"
	switch a.(type) {
	case *btc.Asset, *ltc.Asset:
		unit = "vB"
	}
	result := object{
		"estimatedSizeUnit": unit,
		"amount":            a.ToAmount(total).String(),
		"fee":               a.ToAmount(fee.Fee.UnitValue).String(),
		"draft":             s.sequence,
		"estimatedSize":     fee.EstimatedSignedSize,
		"feeRate":           fee.FeeRate,
	}
	if processing.ServiceFee != "" {
		result["serviceFee"] = processing.ServiceFee
		result["serviceFeeAddress"] = processing.ServiceFeeAddress
	}
	return result, nil
}
func (s *Service) sendBroadcast(raw json.RawMessage) (map[string]string, error) {
	var p struct {
		plan
		processingReview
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
	if d == nil || p.Draft != d.id || p.processingReview != d.processingReview || time.Now().After(d.expires) || !reflect.DeepEqual(p.plan, d.plan) {
		return nil, errors.New("review transaction again")
	}
	a, e := s.getLoadedWallet(p.WalletID)
	if e != nil {
		return nil, e
	}
	if p.AccountNumber == nil || !accountCanSpend(a, *p.AccountNumber) || d.author == nil || author(a) != d.author {
		return nil, errors.New("wallet transaction changed")
	}
	if !a.IsSynced() || a.IsRescanning() || a.ConnectedPeers() < 1 {
		return nil, errors.New("connection or sync lost, review the transaction again")
	}
	fee, e := a.EstimateFeeAndSize()
	if e != nil {
		return nil, e
	}
	if fee.Fee.UnitValue != d.fee || (p.FeeRate != nil && *p.FeeRate != fee.FeeRate) {
		return nil, errors.New("transaction fee changed")
	}
	if d.ServiceFee != "" {
		output := a.SendDestination(processingOutputID)
		if output == nil || output.SendMax || output.Address != d.ServiceFeeAddress ||
			a.ToAmount(output.UnitAmount).String() != d.ServiceFee {
			return nil, errors.New("processing fee changed, review transaction again")
		}
	}
	hash, e := a.Broadcast(p.Passphrase, strings.TrimSpace(p.Label))
	if e != nil {
		// Decred returns a hash only after successful publication. Saving
		// its optional local label can still fail. BTC and LTC compute the
		// hash even if publication failed, so preserve the uncertainty there.
		if validTxID(hash) {
			if _, ok := a.(*dcr.Asset); ok {
				return map[string]string{"hash": hash, "warning": "Transaction sent, but its label could not be saved."}, nil
			}
			return nil, fmt.Errorf("broadcast status unknown for %s, check history before retrying", hash)
		}
		return nil, e
	}
	if !validTxID(hash) {
		return nil, errors.New("broadcast status unknown, check history before retrying")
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

func validTxID(hash string) bool {
	if len(hash) != 64 || hash == strings.Repeat("0", 64) {
		return false
	}
	_, err := hex.DecodeString(hash)
	return err == nil
}

func feeEstimateError(balance *w.Balance, cause error) error {
	if balance != nil && balance.Spendable != nil && balance.Spendable.ToInt() == 0 {
		if balance.Total != nil && balance.Total.ToInt() == 0 {
			return errors.New("account is empty. Receive funds before reviewing the fee")
		}
		return errors.New("no spendable funds in this account. Check locked funds and pending confirmations")
	}
	return cause
}
