package flutterbridge

import (
	"context"
	"errors"
	"math"
	"sort"
	"sync"
	"time"

	"decred.org/dcrdex/client/core"
	"decred.org/dcrdex/client/orderbook"
	"decred.org/dcrdex/dex/msgjson"
	"github.com/crypto-power/cryptopower/libwallet"
)

// A live core subscription is retained across Flutter frames. Snapshot reads
// never own the remote-operation slot. A lease handles abrupt UI termination.
type dexBookStream struct {
	id           uint64
	host, market string
	book         *orderbook.OrderBook
	cancel       context.CancelFunc
	done         chan struct{}
	mu           sync.Mutex
	lastRead     time.Time
	candles      volumeWindow
}

// Volume is for the last complete day of server candle bins, with no partial
// bin interpolation and no assumption that every trade used the spot price.
type volumeWindow struct {
	bin    uint64
	rows   map[uint64]msgjson.Candle
	newest uint64
}

const dayMS = uint64(24 * time.Hour / time.Millisecond)

func candleBin(durations []string) string {
	var selected string
	var size time.Duration
	for _, name := range durations {
		d, err := time.ParseDuration(name)
		if err != nil || d <= 0 || d > time.Hour || 24*time.Hour%d != 0 || 24*time.Hour/d >= 1000 {
			continue
		}
		if size == 0 || d < size {
			size = d
			selected = name
		}
	}
	return selected
}

func (v *volumeWindow) add(c msgjson.Candle) {
	if v.bin == 0 || c.EndStamp == 0 {
		return
	}
	k := c.EndStamp / v.bin
	if v.newest < k {
		v.newest = k
	}
	if k+dayMS/v.bin < v.newest {
		return
	}
	// CandleUpdate contains the entire current bin, not a volume delta.
	if v.rows[k].EndStamp <= c.EndStamp {
		v.rows[k] = c
	}
	if len(v.rows) > int(dayMS/v.bin)+1 {
		for old := range v.rows {
			if old+dayMS/v.bin < v.newest {
				delete(v.rows, old)
			}
		}
	}
}
func (v *volumeWindow) update(payload any) {
	switch p := payload.(type) {
	case *core.CandlesPayload:
		if p == nil || p.DurMilliSecs == 0 || dayMS%p.DurMilliSecs != 0 || dayMS/p.DurMilliSecs >= 1000 {
			return
		}
		*v = volumeWindow{bin: p.DurMilliSecs, rows: make(map[uint64]msgjson.Candle)}
		for _, c := range p.Candles {
			v.add(c)
		}
	case core.CandleUpdate:
		if p.Candle != nil && v.bin == p.DurMilliSecs {
			v.add(*p.Candle)
		}
	}
}
func (v *volumeWindow) totals() object {
	if v.bin == 0 || v.newest < dayMS/v.bin {
		return nil
	}
	var base, quote uint64
	for i := v.newest - dayMS/v.bin; i < v.newest; i++ {
		c, ok := v.rows[i]
		if !ok || math.MaxUint64-quote < c.QuoteVolume || math.MaxUint64-base < c.MatchVolume {
			return nil
		}
		quote += c.QuoteVolume
		base += c.MatchVolume
	}
	return object{"quote": quote, "base": base, "end": v.newest * v.bin}
}

func (s *Service) closeDEXBook() {
	if d := s.dexStream; d != nil {
		s.dexStream = nil
		d.cancel()
		<-d.done
	}
}

func (d *dexBookStream) listen(ctx context.Context, feed core.BookFeed) {
	defer close(d.done)
	defer feed.Close()
	ticker := time.NewTicker(10 * time.Second)
	defer ticker.Stop()
	updates := feed.Next()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			d.mu.Lock()
			expired := time.Since(d.lastRead) > 30*time.Second
			d.mu.Unlock()
			if expired {
				return
			}
		case u, ok := <-updates:
			if !ok {
				return
			}
			if u != nil && (u.Action == core.FreshCandlesAction || u.Action == core.CandleUpdateAction) {
				d.mu.Lock()
				d.candles.update(u.Payload)
				d.mu.Unlock()
			}
		}
	}
}

func (s *Service) openDEXBook(c libwallet.DEXClient, p dexRequest, ex *core.Exchange, m *core.Market) (object, error) {
	s.closeDEXBook()
	book, feed, err := c.SyncBook(p.Host, m.BaseID, m.QuoteID)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithCancel(context.Background())
	d := &dexBookStream{id: s.sequence, host: p.Host, market: p.Market, book: book, cancel: cancel, done: make(chan struct{}), lastRead: time.Now()}
	s.dexStream = d
	go d.listen(ctx, feed)
	if bin := candleBin(ex.CandleDurs); bin != "" {
		// Candles performs a network request and sends the result through Next.
		// Keep depth available immediately, even if the server has no history.
		go func() { _ = feed.Candles(bin) }()
	}
	return d.snapshot(c, p, ex, m), nil
}

func (s *Service) dexBookUpdates(p dexRequest) (object, error) {
	d := s.dexStream
	if d == nil || d.id != p.Stream || d.host != p.Host || d.market != p.Market {
		return object{"closed": true}, nil
	}
	select {
	case <-d.done:
		return object{"closed": true}, nil
	default:
	}
	c := s.manager.DexClient()
	if c == nil || !c.IsInitialized() || !c.IsLoggedIn() {
		return nil, errors.New("sign in to DCRDEX first")
	}
	ex, err := c.Exchange(p.Host)
	if err != nil {
		return nil, err
	}
	market := ex.Markets[p.Market]
	if market == nil {
		return nil, errors.New("market unavailable")
	}
	return d.snapshot(c, p, ex, market), nil
}

func (d *dexBookStream) snapshot(c libwallet.DEXClient, p dexRequest, ex *core.Exchange, m *core.Market) object {
	d.mu.Lock()
	d.lastRead = time.Now()
	volume := d.candles.totals()
	d.mu.Unlock()
	depth := p.Depth
	if depth != 25 && depth != 50 {
		depth = 10
	}
	buys, sells, epoch := d.book.Orders()
	rows := make([]object, 0, 2*depth)
	for _, sell := range []bool{true, false} {
		side := buys
		if sell {
			side = sells
		}
		var cumulative uint64
		for _, o := range side[:min(len(side), depth)] {
			cumulative += o.Quantity
			rows = append(rows, object{"sell": sell, "quantity": o.Quantity, "rate": o.Rate, "epoch": o.Epoch, "cumulative": cumulative})
		}
	}
	mid, _ := d.book.MidGap()
	active := []object{}
	for _, o := range m.Orders {
		if row := dexOrder(o); row["active"] == true {
			active = append(active, row)
		}
	}
	sort.Slice(active, func(i, j int) bool { return active[i]["stamp"].(uint64) > active[j]["stamp"].(uint64) })
	return object{"stream": d.id, "orders": rows, "epoch": d.book.CurrentEpoch(), "queued": len(epoch), "mid": mid,
		"market": dexMarket(c, p.Host, p.Market, ex, m), "activeOrders": active, "volume": volume}
}
