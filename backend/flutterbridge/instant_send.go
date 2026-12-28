package flutterbridge

import (
	"context"
	"encoding/json"
	"errors"
	"sort"
	"strings"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

type instantInput struct {
	instantCoin
	script []byte
}
type instantOutput struct {
	value  int64
	script []byte
}
type instantDraft struct {
	id      uint64
	expires time.Time
	wallet  w.Asset
	coins   []instantInput
	outputs []instantOutput
}

func (s *Service) instantCall(req request) (any, error) {
	var p struct {
		WalletID                    *int
		Address, Amount, Passphrase string
		Draft                       uint64
		Rate                        int64
	}
	if json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid Instant request")
	}
	a, err := s.getLoadedWallet(p.WalletID)
	if err != nil {
		return nil, err
	}
	if !isInstant(a) || a.IsWatchingOnlyWallet() || !a.IsWalletBackedUp() {
		return nil, errors.New("verify your Instant wallet backup first")
	}
	if s.manager.IsPrivacyModeOn() {
		return nil, errors.New("public explorers are disabled in privacy mode")
	}
	e, err := explorerFor(a)
	if err != nil {
		return nil, err
	}
	d := s.instantDraft
	s.instantDraft = nil
	if req.Method == "instantSend" {
		if d == nil || d.wallet != a || p.Draft != d.id || time.Now().After(d.expires) || p.Passphrase == "" {
			return nil, errors.New("review the payment again")
		}
		return s.launch("", func(ctx context.Context) (any, error) {
			if err := ctx.Err(); err != nil {
				return nil, err
			}
			signed, hash, err := d.sign(ctx, p.Passphrase)
			if err != nil {
				return nil, err
			}
			s.instantBalances.Delete(a)
			if err := e.publish(ctx, signed, hash); err != nil {
				return nil, err
			}
			return object{"hash": hash}, nil
		})
	}
	if req.Method == "instantRefresh" {
		s.instantBalances.Delete(a)
		return s.launch("", func(ctx context.Context) (any, error) {
			snap, err := e.scan(ctx, a)
			if err != nil {
				return nil, err
			}
			total := a.ToAmount(snap.confirmed).String()
			s.instantBalances.Store(a, total)
			return object{"address": snap.receive, "confirmed": total, "pending": a.ToAmount(snap.pending).String(), "history": snap.history}, nil
		})
	}
	amount, err := parseCoinAmount(p.Amount)
	if e.decred && err == nil && amount < 6030 {
		return nil, errors.New("minimum payment is 0.00006030 DCR")
	}
	if err != nil || amount < 1000 || amount > instantMaxValue {
		return nil, errors.New("enter at least 0.00001000 coins and at most 8 decimal places")
	}
	address := strings.TrimSpace(p.Address)
	script, err := paymentScript(a, address)
	if err != nil {
		return nil, err
	}
	if p.Rate < 1 || p.Rate > 500 || e.decred && p.Rate < 10 {
		return nil, errors.New("use a fee rate between 1 and 500 (minimum 10 for DCR)")
	}
	s.sequence++
	draft := &instantDraft{id: s.sequence, wallet: a}
	return s.launch("", func(ctx context.Context) (any, error) {
		snap, err := e.scan(ctx, a)
		if err != nil {
			return nil, err
		}
		review, err := draft.prepare(ctx, e, snap, address, amount, script, p.Rate)
		if err != nil {
			return nil, err
		}
		draft.expires = time.Now().Add(5 * time.Minute)
		s.instantDraft = draft
		return review, nil
	})
}

func (d *instantDraft) prepare(ctx context.Context, e explorer, snap instantSnapshot, address string, amount int64, script []byte, rate int64) (object, error) {
	a := d.wallet
	d.outputs = []instantOutput{{amount, script}}
	service, charge := sendServiceFee(a)
	review := object{"address": address, "amount": a.ToAmount(amount).String(), "draft": d.id}
	if charge > 0 {
		pay, err := paymentScript(a, service)
		if err != nil {
			return nil, err
		}
		d.outputs = append(d.outputs, instantOutput{charge, pay})
		review["serviceFee"] = a.ToAmount(charge).String()
		review["serviceFeeAddress"] = service
	}
	changeScript, err := paymentScript(a, snap.change)
	if err != nil {
		return nil, err
	}
	// Upper bounds for standard P2WPKH and regular Decred P2PKH inputs.
	size, perInput, overhead := int64(11), int64(69), int64(9)
	if e.decred {
		size, perInput, overhead = 15, 166, 11
	}
	for _, o := range d.outputs {
		size += overhead + int64(len(o.script))
	}
	size += overhead + int64(len(changeScript))
	sort.Slice(snap.coins, func(i, j int) bool { return snap.coins[i].value > snap.coins[j].value })
	var total int64
	for _, coin := range snap.coins {
		if len(d.coins) >= 32 || coin.value <= perInput*rate {
			break
		}
		prev, err := paymentScript(a, coin.address)
		if err != nil {
			return nil, err
		}
		raw, err := e.raw(ctx, coin.hash)
		if err != nil {
			return nil, err
		}
		if err := verifyInstantCoin(coin, raw, prev, e.decred); err != nil {
			return nil, err
		}
		d.coins = append(d.coins, instantInput{coin, prev})
		total += coin.value
		size += perInput
		fee := size * rate
		change := total - amount - charge - fee
		if change < 0 {
			continue
		}
		dust := int64(1000)
		if e.decred {
			dust = 6030
		}
		if change >= dust {
			d.outputs = append(d.outputs, instantOutput{change, changeScript})
			review["change"] = a.ToAmount(change).String()
			review["changeAddress"] = snap.change
		} else {
			fee += change
		}
		review["fee"] = a.ToAmount(fee).String()
		review["total"] = a.ToAmount(amount + charge + fee).String()
		return review, nil
	}
	return nil, errors.New("insufficient confirmed funds for this amount and fees within 32 inputs")
}

func (d *instantDraft) sign(ctx context.Context, pass string) ([]byte, string, error) {
	a := d.wallet
	if err := a.UnlockWallet(pass); err != nil {
		return nil, "", err
	}
	defer a.LockWallet()
	if a.GetAssetType() == utils.DCRWalletAsset {
		return d.signDecred(ctx)
	}
	return d.signWitness()
}
