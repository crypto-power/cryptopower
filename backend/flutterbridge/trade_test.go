package flutterbridge

import (
	"testing"

	"decred.org/dcrdex/client/comms"
	"decred.org/dcrdex/client/core"
	"decred.org/dcrdex/client/db"
	"decred.org/dcrdex/dex/msgjson"
	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/instantswap"
)

type marketWallets struct{ libwallet.DEXClient }

func (marketWallets) WalletState(asset uint32) *core.WalletState {
	if asset != 42 {
		return nil
	}
	b := new(db.Balance)
	b.Available = 125
	return &core.WalletState{Balance: &core.WalletBalance{Balance: b}}
}

func TestTradeMarketAndImmediate(t *testing.T) {
	ex := &core.Exchange{ConnectionStatus: comms.Connected, Auth: core.ExchangeAuth{PendingStrength: 1}}
	m := &core.Market{BaseID: 42, QuoteID: 0, LotSize: 1e6, RateStep: 10, MinimumRate: 300, SpotPrice: &msgjson.Spot{Rate: 2500}}
	view := dexMarket(marketWallets{}, "example.org", "dcr_btc", ex, m)
	if view["base"] != "DCR" || view["quote"] != "BTC" || view["pending"] != int64(1) || view["quoteLinked"] != false || view["baseAvailable"] != uint64(125) || view["spot"] != m.SpotPrice {
		t.Fatal("incomplete market summary", view)
	}
	p := dexRequest{Lots: 7, Rate: 2340, Immediate: true}
	if _, e := p.tradeForm(ex, m); e == nil {
		t.Fatal("unconfirmed tier accepted")
	}
	ex.Auth.EffectiveTier = 1
	f, e := p.tradeForm(ex, m)
	if e != nil || !f.IsLimit || !f.TifNow || f.Qty != 7e6 || f.Rate != 2340 || f.Base != 42 || f.Quote != 0 {
		t.Fatal("unexpected immediate order", f, e)
	}
	p.Rate = 200
	if _, e = p.tradeForm(ex, m); e == nil {
		t.Fatal("below minimum accepted")
	}
	p = dexRequest{MarketOrder: true, QuoteBudget: 200, Immediate: true}
	if _, e = p.tradeForm(ex, m); e == nil {
		t.Fatal("market time in force accepted")
	}
	p.Immediate = false
	ex.ConnectionStatus = comms.Disconnected
	if _, e = p.tradeForm(ex, m); e == nil {
		t.Fatal("disconnected server accepted")
	}
}

func TestLocalTradeHistory(t *testing.T) {
	v := orderView(&instantswap.Order{Server: instantswap.GoDex, CreatedAt: 123})
	if v["server"] != instantswap.GoDex || v["created"] != int64(123) {
		t.Fatal("missing legacy order metadata")
	}
	s, err := NewService(t.TempDir(), "testnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	history := callForResult[object](t, s, "trades", "exchangeHistory", "{}")
	if history["lastSynced"] != float64(0) || history["hasMore"] != false || history["enabled"] != false {
		t.Fatal("unexpected empty trade history", history)
	}
	rejected(t, s, "exchangeHistory", `{"offset":-1}`)
	rejected(t, s, "exchangeSync", "{}")
	rejected(t, s, "exchangeRate", "{}")
}
