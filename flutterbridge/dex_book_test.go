package flutterbridge

import (
	"context"
	"strings"
	"testing"
	"time"

	"decred.org/dcrdex/client/core"
	"decred.org/dcrdex/dex/msgjson"
	"decred.org/dcrdex/dex/order"
)

func TestDexVolumeFromClosedCandles(t *testing.T) {
	if got := candleBin([]string{"1h", "1m", "5m", "15m", "1s"}); got != "5m" {
		t.Fatalf("unexpected bin %v", got)
	}
	const hour = dayMS / 24
	rows := []msgjson.Candle{}
	for i := uint64(1); i <= 25; i++ {
		rows = append(rows, msgjson.Candle{EndStamp: i * hour, MatchVolume: 2, QuoteVolume: i})
	}
	v := new(volumeWindow)
	v.update(&core.CandlesPayload{DurMilliSecs: hour, Candles: rows})
	totals := v.totals()
	if totals["quote"] != uint64(300) || totals["base"] != uint64(48) || totals["end"] != uint64(25*hour) {
		t.Fatalf("unexpected candle totals %v", totals)
	}
	v.update(core.CandleUpdate{DurMilliSecs: hour, Candle: &msgjson.Candle{EndStamp: 25*hour + 1, QuoteVolume: 31}})
	v.update(core.CandleUpdate{DurMilliSecs: hour, Candle: &msgjson.Candle{EndStamp: 26 * hour, QuoteVolume: 700}})
	if got := v.totals()["quote"]; got != uint64(330) {
		t.Fatalf("current bin counted twice or partial included %v", got)
	}
	delete(v.rows, 10)
	if v.totals() != nil {
		t.Fatal("published incomplete daily volume")
	}
}

type tradeFeed struct {
	updates chan *core.BookUpdate
	closed  chan struct{}
}

func (f tradeFeed) Next() <-chan *core.BookUpdate { return f.updates }
func (f tradeFeed) Candles(string) error          { return nil }
func (f tradeFeed) Close()                        { close(f.closed) }

func TestDexFeedRelease(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	d := &dexBookStream{id: 23, cancel: cancel, done: make(chan struct{}), lastRead: time.Now()}
	s := &Service{dexStream: d}
	f := tradeFeed{make(chan *core.BookUpdate), make(chan struct{})}
	go d.listen(ctx, f)
	select {
	case f.updates <- &core.BookUpdate{Action: core.FreshCandlesAction, Payload: &core.CandlesPayload{DurMilliSecs: dayMS / 24}}:
	case <-time.After(time.Second):
		t.Fatal("feed not consumed")
	}
	s.closeDEXBook()
	if s.dexStream != nil || d.candles.bin != dayMS/24 {
		t.Fatal("stale handle or missing candle")
	}
	select {
	case <-f.closed:
	default:
		t.Fatal("feed not closed")
	}
	s.closeDEXBook()
	if response, _ := s.dexBookUpdates(dexRequest{Stream: d.id}); response["closed"] != true {
		t.Fatal("expired handle accepted")
	}
}

type tradeReviews struct{ marketWallets }

func (tradeReviews) HasWallet(id int32) bool      { return id == 42 }
func (tradeReviews) BondsFeeBuffer(uint32) uint64 { return 10 }
func (tradeReviews) UpdateBondOptions(*core.BondOptionsForm) error {
	panic("review must never update options")
}
func (tradeReviews) PostBond(*core.PostBondForm) (*core.PostBondResult, error) {
	panic("review must never post a bond")
}

func TestDexRenewalApproval(t *testing.T) {
	ex := &core.Exchange{Host: "example.test", BondAssets: map[string]*core.BondAsset{"dcr": {ID: 42, Amt: 100}}}
	c := tradeReviews{}
	s := new(Service)
	asset := uint32(42)
	p := dexRequest{Asset: &asset, Lots: 2}
	if _, err := s.dexBondReview(c, p, ex, false, nil, false); err != nil || *s.dexReview.bond.MaintainTier || s.dexReview.bond.MaxBondedAmt != nil {
		t.Fatalf("renewal must default off: %v", err)
	}
	p.MaintainTier = true
	out, err := s.dexBondReview(c, p, ex, false, nil, false)
	if err != nil || !*s.dexReview.bond.MaintainTier || out["cap"] != uint64(800) || *s.dexReview.bond.MaxBondedAmt != 800 {
		t.Fatalf("missing renewal cap: %v %v", out, err)
	}
	if _, err = s.dexBondReview(c, p, ex, true, nil, false); err == nil {
		t.Fatal("existing account must use separate renewal settings")
	}
	ex.Auth.TargetTier = 3
	ex.Auth.BondAssetID = 42
	out, err = s.dexBondReview(c, p, ex, true, nil, true)
	if err != nil || s.dexReview.bond != nil || *s.dexReview.options.TargetTier != 2 || out["cap"] != uint64(1200) {
		t.Fatalf("wrong renewal settings: %v %v", out, err)
	}
	p.Lots = 0
	p.MaintainTier = false
	if _, err = s.dexBondReview(c, p, ex, true, nil, true); err != nil || *s.dexReview.options.TargetTier != 0 || s.dexReview.options.MaxBondedAmt != nil {
		t.Fatalf("invalid stop request: %v", err)
	}
	if _, err = s.dexBondReview(c, p, ex, false, nil, true); err == nil {
		t.Fatal("renewal without registration")
	}
}

type tradeHistory struct {
	marketWallets
	filter *core.OrderFilter
}

func (h *tradeHistory) Orders(f *core.OrderFilter) ([]*core.Order, error) {
	h.filter = f
	orders := make([]*core.Order, 51)
	for i := range orders {
		id := make([]byte, order.OrderIDSize)
		id[0] = byte(i)
		orders[i] = &core.Order{ID: id, Type: order.LimitOrderType, Qty: 1, Status: order.OrderStatusExecuted}
	}
	return orders, nil
}

func TestDexHistoryCursor(t *testing.T) {
	c := new(tradeHistory)
	p := dexRequest{Host: "example.test", OrderID: strings.Repeat("ac", order.OrderIDSize)}
	m := &core.Market{BaseID: 42, QuoteID: 0}
	page, err := dexOrders(c, p, m)
	if err != nil || len(page["orders"].([]object)) != 50 || page["next"] != "31"+strings.Repeat("00", order.OrderIDSize-1) {
		t.Fatalf("pagination error %v", err)
	}
	if c.filter.Market.Base != 42 || c.filter.Market.Quote != 0 || c.filter.Hosts[0] != p.Host || c.filter.Offset[0] != 0xac {
		t.Fatal("history not scoped to requested pair")
	}
	p.OrderID = "ff"
	if _, err = dexOrders(c, p, m); err == nil {
		t.Fatal("malformed cursor accepted")
	}
}
