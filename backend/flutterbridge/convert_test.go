package flutterbridge

import (
	"encoding/json"
	"math"
	"strings"
	"testing"
	"time"

	swap "github.com/crypto-power/cryptopower/libwallet/instantswap"
	api "github.com/crypto-power/instantswap/instantswap"
)

func TestConvertExplicitRoutes(t *testing.T) {
	c := []api.Currency{{Symbol: "ETH", Networks: []string{"BEP20", "ERC20", "Base"}}}
	eth := convertEndpoint{networks: []string{"ethereum", "erc20"}}
	if n, err := convertNetwork("ETH", eth, c); err != nil || n != "ERC20" {
		t.Fatal(n, err)
	}
	for _, bad := range [][]api.Currency{nil, {{Symbol: "eth"}}, {{Symbol: "ETH", Networks: []string{"BEP20", "mainnet"}}}, {{Symbol: "USDT", Networks: []string{"ERC20"}}}} {
		if _, err := convertNetwork("ETH", eth, bad); err == nil {
			t.Fatal("accepted ambiguous network", bad)
		}
	}
}

func TestConvertLimits(t *testing.T) {
	r := api.ExchangeRateInfo{ExchangeRate: 2, EstimatedAmount: 3, Min: 1, Max: 2}
	if !validRate(r, 1) || !validRate(r, 2) || validRate(r, .99) || validRate(r, 2.01) {
		t.Fatal("bad provider limits")
	}
	r.Max = 0
	if !validRate(r, 10) {
		t.Fatal("zero maximum should be unbounded")
	}
	for _, bad := range []float64{0, -1, math.NaN(), math.Inf(1)} {
		r.EstimatedAmount = bad
		if validRate(r, 1) {
			t.Fatal("invalid estimate", bad)
		}
	}
}

func TestConvertRankingAndBinding(t *testing.T) {
	s := new(Service)
	p := convertRequest{From: convertAsset{WalletID: 1, Account: 2, Symbol: "BTC"}, To: convertAsset{WalletID: 3, Symbol: "DCR"}}
	offer := func(name swap.Server, amount float64) convertOffer {
		return convertOffer{server: swap.ExchangeServer{Server: name, Config: swap.ExchangeConfig{APIKey: "secret-key"}}, rate: api.ExchangeRateInfo{EstimatedAmount: amount, ExchangeRate: 10 - amount, Signature: "secret-signature"}, at: time.Now()}
	}
	view := s.selectConversion(5, p, 1, "refund", "dest", []convertOffer{offer(swap.GoDex, 3), offer(swap.ChangeNow, 4)}, nil)
	raw, err := json.Marshal(view)
	if err != nil || strings.Contains(string(raw), "secret-") {
		t.Fatal("provider secret exposed")
	}
	q := s.conversion.quote.order
	if q.Server != swap.ChangeNow || q.SourceAccountNumber != 2 || q.DestinationWalletID != 3 || q.Signature != "secret-signature" {
		t.Fatal("wrong order binding")
	}
	order := q
	order.UUID = "abc"
	order.DepositAddress = "deposit"
	order.OrderedAmount = 4
	if !matchesConversion(q, order, 4) {
		t.Fatal("valid order rejected")
	}
	for _, change := range []func(*swap.Order){
		func(o *swap.Order) { o.DestinationAddress = "wrong" }, func(o *swap.Order) { o.OrderedAmount = 3.999 }, func(o *swap.Order) { o.InvoicedAmount = 2 }, func(o *swap.Order) { o.ExtraID = "memo" }, func(o *swap.Order) { o.FromCurrency = "ETH" },
	} {
		altered := order
		change(&altered)
		if matchesConversion(q, altered, 4) {
			t.Fatal("accepted changed order")
		}
	}
	s.conversion.quote.until = time.Now().Add(-time.Minute)
	for range 2 {
		if _, err := s.convert(request{Method: "convertCreate", Params: json.RawMessage(`{"quote":5}`)}, nil); err == nil || s.conversion != nil {
			t.Fatal("expired or replayed quote accepted")
		}
	}
}

type convertClient struct {
	api.IDExchange
	request api.ExchangeRateRequest
}

func (c *convertClient) GetCurrencies() ([]api.Currency, error) {
	return []api.Currency{{Symbol: "usdt", Networks: []string{"TRC20", "ERC20"}}, {Symbol: "ETH", Networks: []string{"Base", "ERC20"}}}, nil
}

func (c *convertClient) GetExchangeRateInfo(r api.ExchangeRateRequest) (api.ExchangeRateInfo, error) {
	c.request = r
	return api.ExchangeRateInfo{EstimatedAmount: 0.003, ExchangeRate: 0.0003}, nil
}

func TestConvertExactAmountAndNetworks(t *testing.T) {
	client := new(convertClient)
	p := convertRequest{From: convertAsset{Symbol: "USDT"}, To: convertAsset{Symbol: "ETH"}}
	offer, err := p.offer(client, convertEndpoint{networks: []string{"trc20"}}, convertEndpoint{networks: []string{"erc20"}}, 10)
	if err != nil || client.request.Amount != 10 || client.request.FromNetwork != "TRC20" || client.request.ToNetwork != "ERC20" || offer.rate.EstimatedAmount != 0.003 {
		t.Fatal("wrong quote", client.request, err)
	}
}
