// Copyright (c) 2019-2021, The Decred developers
// Copyright (c) 2023, The Cryptopower developers
// See LICENSE for details.

package ext

import (
	"context"
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/crypto-power/cryptopower/ui/values"
)

const (
	// These are constants used to represent various rate sources supported.
	binance        = values.BinanceExchange
	binanceUS      = values.BinanceUSExchange
	coinpaprika    = values.Coinpaprika
	messari        = values.Messari
	kucoinExchange = values.KucoinExchange
	none           = values.DefaultExchangeValue

	// MktSep is used repo wide to separate market symbols.
	MktSep = "-"
)

var (
	// According to the docs (See:
	// https://www.binance.com/en/support/faq/frequently-asked-questions-on-api-360004492232),
	// there's a 6,000 request weight per minute (keep in mind that this is not
	// necessarily the same as 6,000 requests) limit for API requests. Multiple
	// tickers are quested in a single call every 5min. We can never get in
	// trouble for this. An HTTP 403 is returned for those that violates this
	// hard rule. More information on limits can be found here:
	// https://binance-docs.github.io/apidocs/spot/en/#limits
	binanceURLs = sourceURLs{
		// See: https://binance-docs.github.io/apidocs/spot/en/#current-average-price
		price: "https://api.binance.com/api/v3/ticker/24hr?symbol=%s",
	}

	binanceUSURLs = sourceURLs{
		// See: https://binance-docs.github.io/apidocs/spot/en/#current-average-price
		price: "https://api.binance.us/api/v3/ticker/24hr?symbol=%s",
	}

	// According to the docs (See:
	// https://api.coinpaprika.com/#section/Rate-limit), the free version is
	// eligible to 20,000 calls per month. All tickers are fetched in one call,
	// that means we only exhaust 288 calls per day and 8928 calls per month if
	// we request rate every 5min. Max of 2000 asset data returned and API is
	// updated every 5min.
	coinpaprikaURLs = sourceURLs{
		price: "https://api.coinpaprika.com/v1/tickers",
	}

	// According to the x-ratelimit-limit header, we can make 4000 requests
	// every 24hours. The x-ratelimit-reset header tells when the next reset
	// will be. See: Header values for
	// https://data.messari.io/api/v1/assets/DCR/metrics/market-data. From a
	// previous research by buck, say "Without an API key requests are rate
	// limited to 20 requests per minute". That means we are limited to 20
	// requests for tickers per minute but with with a 10min refresh interval,
	// we'd only exhaust 2880 call assuming we are fetching data for 20 tickers
	// (assets supported by dex are still below 20, revisit if we implement up
	// to 20 assets).
	messariURLs = sourceURLs{
		price: "https://data.messari.io/api/v1/assets/%s/metrics/market-data",
	}

	// According to the gw-ratelimit-limit header, we can make 2000 requests
	// every 24hours(I think there's only a gw-ratelimit-reset header set to
	// 30000 but can't decipher if it's in seconds or minutes). Multiple tickers
	// can be requested in a single call (Firo and ZCL not supported). See
	// Header values for
	// https://api.kucoin.com/api/v1/prices?currencies=BTC,DCR. Requesting for
	// ticker data every 5min gives us 288 calls per day, with the remaining
	// 1712 calls left unused.

	kucoinURLs = sourceURLs{
		price: "https://api.kucoin.com/api/v1/prices?currencies=%s",   // symbol is asset like BTC
		stats: "https://api.kucoin.com/api/v1/market/stats?symbol=%s", // symbol like BTC-USDT
	}

	// supportedUSDTMarkets is a map of usdt markets supported by rate sources
	// implemented (Binance, Bittrex etc).
	supportedUSDTMarkets = map[values.Market]*struct{}{
		values.BTCUSDTMarket: {},
		values.DCRUSDTMarket: {},
		values.LTCUSDTMarket: {},
	}

	// At the time of implementation, only messari support was added for BTC
	// markets.
	supportedBTCMarkets = map[values.Market]*struct{}{
		values.LTCBTCMarket: {},
		values.DCRBTCMarket: {},
	}

	// Rates exceeding rateExpiry are expired and should be removed unless there
	// was an error fetching a new rate.
	rateExpiry = 30 * time.Minute

	// Rate sources should be refreshed every RateRefreshDuration to replace
	// expired rates and reconnect websocket if need be.
	RateRefreshDuration = 60 * time.Minute
)

// RateSource is the interface that binds different rate sources. Most of the
// methods are implemented by CommonRateSource, but Refresh is implemented in
// the individual rate source.
type RateSource interface {
	Name() string
	Ready() bool
	Refresh(force bool)
	Refreshing() bool
	LastUpdate() time.Time
	GetTicker(market values.Market, cacheOnly bool) *Ticker
	ToggleStatus(disable bool)
	ToggleSource(newSource string) error
	AddRateListener(listener *RateListener, uniqueIdentifier string) error
	RemoveRateListener(uniqueIdentifier string)
	AddWarningMsgListener(listener *WarningMsgListener, uniqueIdentifier string) error
	RemoveWarningMsgListener(uniqueIdentifier string)
	IsRateListenerExist(uniqueIdentifier string) bool
	IsWarningMsgListenerExist(uniqueIdentifier string) bool
}

// RateListener listens for new tickers and rate source change notifications.
type RateListener struct {
	OnRateUpdated func()
}

// WarningMsgListener listens for new fetch exchange rate settings warning message.
type WarningMsgListener struct {
	OnWarningMsgUpdated func(string)
}

type tickerFunc func(market values.Market) (*Ticker, error)

// CommonRateSource is an external rate source for fiat and crypto-currency
// rates. These rates are estimates and maybe be affected by server latency and
// should not be used for actual buy or sell orders except to display reasonable
// estimates. CommonRateSource is embedded in all of the rate sources supported.
type CommonRateSource struct {
	ctx        context.Context
	source     string
	disabled   bool
	mtx        sync.RWMutex
	tickers    map[values.Market]*Ticker
	refreshing bool
	cond       *sync.Cond
	getTicker  tickerFunc
	generation uint64
	lastUpdate time.Time

	notificationListenersMu sync.RWMutex
	ratesListeners          map[string]*RateListener
	warningMsgListeners     map[string]*WarningMsgListener
}

// Used to initialize a rate source.
func NewCommonRateSource(ctx context.Context, source string, _ func()) (*CommonRateSource, error) {
	if !isValidSource(source) {
		return nil, fmt.Errorf("new rate source %s is not supported", source)
	}

	s := &CommonRateSource{
		ctx:     ctx,
		source:  source,
		tickers: make(map[values.Market]*Ticker),

		ratesListeners:      make(map[string]*RateListener),
		warningMsgListeners: make(map[string]*WarningMsgListener),
	}
	s.getTicker = s.sourceGetTickerFunc(source)
	s.cond = sync.NewCond(&s.mtx)

	return s, nil
}

// Name is the string associated with the rate source for display.
func (cs *CommonRateSource) Name() string {
	cs.mtx.RLock()
	defer cs.mtx.RUnlock()
	return cs.source
}

func (cs *CommonRateSource) Ready() bool {
	cs.mtx.RLock()
	defer cs.mtx.RUnlock()
	return len(cs.tickers) > 0 && !cs.disabled
}

func (cs *CommonRateSource) LastUpdate() time.Time {
	cs.mtx.RLock()
	defer cs.mtx.RUnlock()
	return cs.lastUpdate
}

func (cs *CommonRateSource) Refreshing() bool {
	cs.mtx.RLock()
	defer cs.mtx.RUnlock()
	return cs.refreshing
}

func (cs *CommonRateSource) ToggleStatus(disable bool) {
	cs.mtx.Lock()
	defer cs.mtx.Unlock()
	if cs.disabled != disable {
		cs.disabled = disable
		cs.generation++
		cs.tickers = make(map[values.Market]*Ticker)
		cs.lastUpdate = time.Time{}
	}
}

func (cs *CommonRateSource) AddWarningMsgListener(listener *WarningMsgListener, uniqueIdentifier string) error {
	cs.notificationListenersMu.Lock()
	defer cs.notificationListenersMu.Unlock()
	if _, ok := cs.warningMsgListeners[uniqueIdentifier]; ok {
		return errors.New(utils.ErrListenerAlreadyExist)
	}
	cs.warningMsgListeners[uniqueIdentifier] = listener
	return nil
}

func (cs *CommonRateSource) AddRateListener(listener *RateListener, uniqueIdentifier string) error {
	cs.notificationListenersMu.Lock()
	defer cs.notificationListenersMu.Unlock()
	if _, ok := cs.ratesListeners[uniqueIdentifier]; ok {
		return errors.New(utils.ErrListenerAlreadyExist)
	}

	cs.ratesListeners[uniqueIdentifier] = listener
	return nil
}

func (cs *CommonRateSource) IsRateListenerExist(uniqueIdentifier string) bool {
	cs.notificationListenersMu.RLock()
	defer cs.notificationListenersMu.RUnlock()
	_, ok := cs.ratesListeners[uniqueIdentifier]
	return ok
}

func (cs *CommonRateSource) IsWarningMsgListenerExist(uniqueIdentifier string) bool {
	cs.notificationListenersMu.RLock()
	defer cs.notificationListenersMu.RUnlock()
	_, ok := cs.warningMsgListeners[uniqueIdentifier]
	return ok
}

func (cs *CommonRateSource) RemoveWarningMsgListener(uniqueIdentifier string) {
	cs.notificationListenersMu.Lock()
	defer cs.notificationListenersMu.Unlock()
	delete(cs.warningMsgListeners, uniqueIdentifier)
}

func (cs *CommonRateSource) RemoveRateListener(uniqueIdentifier string) {
	cs.notificationListenersMu.Lock()
	defer cs.notificationListenersMu.Unlock()
	delete(cs.ratesListeners, uniqueIdentifier)
}

func (cs *CommonRateSource) pushlishRateUpdated() {
	// Callbacks may unregister themselves. Do not hold the lock during delivery.
	cs.notificationListenersMu.RLock()
	listeners := make([]*RateListener, 0, len(cs.ratesListeners))
	for _, l := range cs.ratesListeners {
		listeners = append(listeners, l)
	}
	cs.notificationListenersMu.RUnlock()
	for _, listener := range listeners {
		if listener.OnRateUpdated != nil {
			listener.OnRateUpdated()
		}
	}
}

func (cs *CommonRateSource) pushlishWarningMsgUpdated(warningMsg string) {
	cs.notificationListenersMu.RLock()
	var snapshot []*WarningMsgListener
	for _, v := range cs.warningMsgListeners {
		snapshot = append(snapshot, v)
	}
	cs.notificationListenersMu.RUnlock()
	for _, listener := range snapshot {
		if listener.OnWarningMsgUpdated != nil {
			listener.OnWarningMsgUpdated(warningMsg)
		}
	}
}

// Publish the preference immediately. HTTP work runs outside the settings call.
func (cs *CommonRateSource) ToggleSource(newSource string) error {
	getter := cs.sourceGetTickerFunc(newSource)
	if getter == nil {
		return fmt.Errorf("unsupported rate source %s", newSource)
	}
	cs.mtx.Lock()
	cs.generation++
	cs.source, cs.getTicker = newSource, getter
	cs.tickers = make(map[values.Market]*Ticker)
	cs.lastUpdate = time.Time{}
	cs.mtx.Unlock()
	if newSource != none {
		go cs.Refresh(true)
	}
	return nil
}

func (cs *CommonRateSource) copyRates() map[values.Market]*Ticker {
	cs.mtx.RLock()
	defer cs.mtx.RUnlock()
	tickers := make(map[values.Market]*Ticker, len(cs.tickers))
	for m, t := range cs.tickers {
		tickerCopy := *t
		tickers[m] = &tickerCopy
	}
	return tickers
}

// A stale response cannot restore rates after disabling or changing source.
func (cs *CommonRateSource) Refresh(force bool) {
	cs.mtx.Lock()
	generation := cs.generation
	for cs.refreshing {
		cs.cond.Wait()
	}
	if cs.disabled || cs.source == none || cs.generation != generation || cs.ctx.Err() != nil {
		cs.mtx.Unlock()
		return
	}
	cs.refreshing = true
	cs.mtx.Unlock()
	tickers := cs.copyRates()
	updated := false
	markets := []values.Market{values.DCRUSDTMarket, values.BTCUSDTMarket, values.LTCUSDTMarket}
	for _, market := range append(markets, values.EVMQuoteMarkets...) {
		if t := tickers[market]; !force && t != nil && time.Since(t.lastUpdate) < rateExpiry {
			continue
		}
		ticker, err := cs.retryGetTicker(market, generation)
		if err != nil {
			log.Debugf("Could not refresh %s: %v", market, err)
			continue
		}
		tickers[market] = ticker
		updated = true
	}
	cs.mtx.Lock()
	publish := generation == cs.generation && cs.ctx.Err() == nil
	if publish && updated {
		cs.tickers = tickers
		cs.lastUpdate = time.Now()
	}
	cs.refreshing = false
	cs.cond.Broadcast()
	cs.mtx.Unlock()
	if publish {
		cs.pushlishRateUpdated()
	}
}

// GetTicker retrieves ticker information for the provided market. Data will be
// retrieved from cache if its available and still valid. Returns nil if valid,
// cached isn't available and cacheOnly is true. If cacheOnly is false and no
// valid, cached data is available, a network call will be made to fetch the
// latest ticker information and update the cache.
func (cs *CommonRateSource) GetTicker(market values.Market, cacheOnly bool) *Ticker {
	marketName, ok := isSupportedMarket(market, cs.Name())
	if !ok {
		return nil
	}

	cs.mtx.RLock()
	ticker, ok := cs.tickers[marketName]
	generation := cs.generation
	cs.mtx.RUnlock()

	// Get rate if market ticker does not exist
	if !ok {
		if cacheOnly {
			return nil
		}
		return cs.fetchRate(marketName, generation)
	}

	t := *ticker
	if !cacheOnly && time.Since(t.lastUpdate) > rateExpiry {
		if ticker := cs.fetchRate(marketName, generation); ticker != nil {
			return ticker
		}
	}

	return &t
}

// fetchRate retrieves new ticker information via the rate source's HTTP API.
func (cs *CommonRateSource) fetchRate(market values.Market, generation uint64) *Ticker {
	t, err := cs.retryGetTicker(market, generation)
	if err != nil {
		return nil
	}
	cs.mtx.Lock()
	defer cs.mtx.Unlock()
	if cs.generation != generation {
		return nil
	}
	cs.tickers[market] = t
	return t
}

// Fallback is local to this quote. A provider outage must never change the
// user's configured exchange or turn the dummy "none" ticker into a price.
func (cs *CommonRateSource) retryGetTicker(market values.Market, generation uint64) (*Ticker, error) {
	cs.mtx.RLock()
	preferred, get := cs.source, cs.getTicker
	cs.mtx.RUnlock()
	for i, source := range append([]string{preferred}, sources...) {
		if source == none || (i > 0 && source == preferred) {
			continue
		}
		if i > 0 {
			if _, btc := supportedBTCMarkets[market]; btc && source != messari {
				continue
			}
			get = cs.sourceGetTickerFunc(source)
		}
		cs.mtx.RLock()
		active := cs.generation == generation && !cs.disabled && cs.ctx.Err() == nil
		cs.mtx.RUnlock()
		if !active {
			return nil, context.Canceled
		}
		log.Infof("fetching %s rate from %s", market, source)
		t, err := get(market)
		if err == nil && t != nil && t.LastTradePrice > 0 && !math.IsInf(t.LastTradePrice, 0) && (t.PriceChangePercent == nil || (!math.IsNaN(*t.PriceChangePercent) && !math.IsInf(*t.PriceChangePercent, 0))) {
			if i > 0 {
				cs.pushlishWarningMsgUpdated(fmt.Sprintf(values.String(values.StrFetchRateWarningContent), preferred, source))
			}
			return t, nil
		}
	}
	return nil, errors.New("no market price available")
}

func binanceGetTicker(market values.Market, source string) (*Ticker, error) {

	reqCfg := &utils.ReqConfig{
		HTTPURL: fmt.Sprintf(binanceURLs.price, market.MarketWithoutSep()),
		Method:  "GET", Timeout: 6 * time.Second,
	}
	if source == binanceUS {
		reqCfg.HTTPURL = fmt.Sprintf(binanceUSURLs.price, market.MarketWithoutSep())
	}

	resp := new(BinanceTickerResponse)
	_, err := utils.HTTPRequest(reqCfg, &resp)
	if err != nil {
		return nil, fmt.Errorf("%s failed to fetch ticker for %s: %w", source, market, err)
	}

	percentChange := resp.PriceChangePercent
	ticker := &Ticker{
		Market:             market.String(),
		LastTradePrice:     resp.LastPrice,
		PriceChangePercent: &percentChange,
		lastUpdate:         time.Now(),
	}

	return ticker, nil
}

func (cs *CommonRateSource) coinpaprikaGetTicker(market values.Market) (*Ticker, error) {
	id := map[values.Market]string{values.DCRUSDTMarket: "dcr-decred", values.BTCUSDTMarket: "btc-bitcoin", values.LTCUSDTMarket: "ltc-litecoin",
		"ETH-USDT": "eth-ethereum", "BNB-USDT": "bnb-binance-coin", "POL-USDT": "pol-polygon-ecosystem-token", "SOL-USDT": "sol-solana", "TRX-USDT": "trx-tron", "AVAX-USDT": "avax-avalanche", "USDC-USDT": "usdc-usd-coin", "USDT-USD": "usdt-tether"}[market]
	if id == "" {
		return nil, errors.New("unsupported Coinpaprika market")
	}
	var res struct {
		Quotes struct {
			USD struct {
				Price  float64
				Change float64 `json:"percent_change_24h"`
			}
		}
	}
	_, err := utils.HTTPRequest(&utils.ReqConfig{Method: "GET", HTTPURL: coinpaprikaURLs.price + "/" + id, Timeout: 6 * time.Second}, &res)
	if err != nil {
		return nil, err
	}
	return &Ticker{Market: market.String(), LastTradePrice: res.Quotes.USD.Price, PriceChangePercent: &res.Quotes.USD.Change, lastUpdate: time.Now()}, nil
}

func messariGetTicker(market values.Market) (*Ticker, error) {
	reqCfg := &utils.ReqConfig{
		HTTPURL: fmt.Sprintf(messariURLs.price, market.AssetString()),
		Method:  "GET", Timeout: 6 * time.Second,
	}
	var res struct {
		Data struct {
			MarketData struct {
				Price         float64 `json:"price_usd"`
				BTCPrice      float64 `json:"price_btc"`
				PercentChange float64 `json:"percent_change_usd_last_24_hours"`
			} `json:"market_data"`
		} `json:"data"`
	}

	_, err := utils.HTTPRequest(reqCfg, &res)
	if err != nil {
		return nil, fmt.Errorf("%s failed to fetch ticker for %s: %w", messari, market, err)
	}

	ticker := &Ticker{
		Market:             market.String(), // Ok: e.g BTC-USDT
		lastUpdate:         time.Now(),
		PriceChangePercent: &res.Data.MarketData.PercentChange,
	}

	if market == values.DCRBTCMarket || market == values.LTCBTCMarket {
		ticker.LastTradePrice = res.Data.MarketData.BTCPrice
	} else {
		ticker.LastTradePrice = res.Data.MarketData.Price
	}

	return ticker, nil
}

func kucoinGetTicker(market values.Market) (*Ticker, error) {
	reqCfg := &utils.ReqConfig{
		HTTPURL: fmt.Sprintf(kucoinURLs.price, market.AssetString()),
		Method:  "GET", Timeout: 6 * time.Second,
	}
	var res struct {
		Data map[string]string `json:"data"`
	}

	_, err := utils.HTTPRequest(reqCfg, &res)
	if err != nil {
		return nil, fmt.Errorf("%s failed to fetch ticker for %s: %w", kucoinExchange, market, err)
	}

	rate, err := strconv.ParseFloat(res.Data[market.AssetString()], 64)
	if err != nil {
		return nil, fmt.Errorf("kucoin: failed to convert fiat rate for %s to float64: %v", market.String(), err)
	}

	// Get Stats
	reqStatsCfg := &utils.ReqConfig{
		HTTPURL: fmt.Sprintf(kucoinURLs.stats, market.String()),
		Method:  "GET", Timeout: 6 * time.Second,
	}
	var statsRes struct {
		Data struct {
			ChangeRate string `json:"changeRate"`
		} `json:"data"`
	}

	_, err = utils.HTTPRequest(reqStatsCfg, &statsRes)
	if err != nil {
		return nil, fmt.Errorf("%s failed to fetch stat for %s: %w", kucoinExchange, market, err)
	}

	changeRate, err := strconv.ParseFloat(statsRes.Data.ChangeRate, 64)
	if err != nil {
		return nil, fmt.Errorf("kucoin: failed to convert fiat changeRate to float64: %v", err)
	}

	changeRate *= 100
	ticker := &Ticker{
		Market:             market.String(), // Ok: e.g BTC-USDT
		LastTradePrice:     rate,
		lastUpdate:         time.Now(),
		PriceChangePercent: &changeRate,
	}

	return ticker, nil
}

// isSupportedMarket returns a proper market name for the provided rate source
// and returns false if the market is not supported.
func isSupportedMarket(market values.Market, rateSource string) (values.Market, bool) {
	if rateSource == none {
		return "", false
	}

	marketStr := strings.ToTitle(market.String())
	currencies := strings.Split(marketStr, MktSep)
	if len(currencies) != 2 {
		return "", false
	}

	fromCur, toCur := currencies[0], currencies[1]
	btcToOthersExceptUsdt := strings.EqualFold(fromCur, "btc") && !strings.EqualFold(toCur, "usdt")
	if btcToOthersExceptUsdt {
		fromCur, toCur = toCur, fromCur // e.g DCR/BTC, LTC/BTC and not BTC/LTC or BTC/DCR
	}

	marketName := values.NewMarket(fromCur, toCur)
	_, notUSDTMarket := supportedUSDTMarkets[marketName]
	_, notBTCMarket := supportedBTCMarkets[marketName]
	for _, m := range values.EVMQuoteMarkets {
		if m == marketName {
			return m, true
		}
	}
	if !notUSDTMarket && !notBTCMarket {
		return "", false
	}

	return marketName, true
}

func isValidSource(source string) bool {
	switch source {
	case binance, binanceUS, coinpaprika, messari, kucoinExchange, none:
		return true
	default:
		return false
	}
}

func (cs *CommonRateSource) sourceGetTickerFunc(source string) func(values.Market) (*Ticker, error) {
	switch source {
	case binance, binanceUS:
		return func(m values.Market) (*Ticker, error) { return binanceGetTicker(m, source) }
	case messari:
		return messariGetTicker
	case kucoinExchange:
		return kucoinGetTicker
	case coinpaprika:
		return cs.coinpaprikaGetTicker
	case none:
		return dummyGetTickerFunc
	default:
		return nil
	}
}

var sources = []string{
	binance,
	kucoinExchange,
	coinpaprika,
	binanceUS,
}

func dummyGetTickerFunc(values.Market) (*Ticker, error) {
	return &Ticker{}, nil
}
