package flutterbridge

import (
	"testing"
	"time"

	"decred.org/dcrdex/client/comms"
	"decred.org/dcrdex/client/core"
	"decred.org/dcrdex/dex/order"
	"decred.org/dcrdex/server/book"
	"decred.org/dcrdex/server/matcher"
)

// Exercise the actual DCRDEX order book and matching engine with order forms
// from the bridge. The in-process market has no network or settlement layer.
func TestLocalDEXMatch(t *testing.T) {
	localDEXMatch(t)
}

func localDEXMatch(t *testing.T) *order.MatchSet {
	t.Helper()
	market := &core.Market{BaseID: 42, QuoteID: 0, LotSize: 1e8, RateStep: 10, MinimumRate: 10}
	ex := &core.Exchange{ConnectionStatus: comms.Connected, Auth: core.ExchangeAuth{EffectiveTier: 1}}
	b := book.New(market.LotSize, 0)
	engine := matcher.New()
	var seq byte
	submit := func(req dexRequest) []*order.MatchSet {
		t.Helper()
		f, err := req.tradeForm(ex, market)
		if err != nil {
			t.Fatal(err)
		}
		seq++
		now := time.Unix(int64(1700000000)+int64(seq), 0)
		preimage := order.Preimage{seq}
		prefix := order.Prefix{BaseAsset: f.Base, QuoteAsset: f.Quote, OrderType: order.LimitOrderType, ServerTime: now, ClientTime: now, Commit: preimage.Commit()}
		prefix.AccountID[0] = seq
		var o order.Order
		if f.IsLimit {
			force := order.StandingTiF
			if f.TifNow {
				force = order.ImmediateTiF
			}
			o = &order.LimitOrder{P: prefix, T: order.Trade{Sell: f.Sell, Quantity: f.Qty}, Rate: f.Rate, Force: force}
		} else {
			prefix.OrderType = order.MarketOrderType
			o = &order.MarketOrder{P: prefix, T: order.Trade{Sell: f.Sell, Quantity: f.Qty}}
		}
		_, matches, _, _, _, _, _, _, _, _, _ := engine.Match(b, []*matcher.OrderRevealed{{Order: o, Preimage: preimage}})
		return matches
	}
	if len(submit(dexRequest{Sell: true, Lots: 3, Rate: 21000})) != 0 || b.SellCount() != 1 {
		t.Fatal("expected standing maker")
	}
	if len(submit(dexRequest{Lots: 1, Rate: 20000, Immediate: true})) != 0 || b.BuyCount() != 0 {
		t.Fatal("unmatched immediate order rested on book")
	}
	matched := submit(dexRequest{MarketOrder: true, QuoteBudget: 42000})
	if len(matched) != 1 || matched[0].Total != 2e8 || b.BestSell().Remaining() != 1e8 {
		t.Fatal("market buy failed to consume two lots")
	}
	matched = submit(dexRequest{Lots: 2, Rate: 22000, Immediate: true})
	if len(matched) != 1 || matched[0].Total != 1e8 || matched[0].Rates[0] != 21000 || b.SellCount() != 0 || b.BuyCount() != 0 {
		t.Fatal("incorrect price or immediate remainder")
	}
	return matched[0]
}
