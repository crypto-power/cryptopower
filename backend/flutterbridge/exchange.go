package flutterbridge

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"runtime"
	"sort"
	"strings"
	"time"

	"github.com/crypto-power/cryptopower/libwallet"
	swap "github.com/crypto-power/cryptopower/libwallet/instantswap"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	api "github.com/crypto-power/instantswap/instantswap"
)

type quote struct {
	id    uint64
	until time.Time
	order swap.Order
}
type exchangeRequest struct {
	WalletID, DestinationID     *int
	Account, DestinationAccount *int32
	Server, Amount, UUID        string
	Quote                       uint64
	Offset                      int32
}

// The stored order contains provider credentials. Never marshal it to Flutter.
func orderServer(o *swap.Order) swap.Server {
	if o.ExchangeServer.Server != "" {
		return o.ExchangeServer.Server
	}
	return o.Server
}
func orderView(o *swap.Order) object {
	return object{
		"awaitingDeposit": o.Status == api.OrderStatusWaitingForDeposit || o.Status == api.OrderStatusNew,
		"fromNetwork":     o.FromNetwork,
		"toNetwork":       o.ToNetwork,
		"id":              o.UUID,
		"completed":       o.Status == api.OrderStatusCompleted,
		"status":          o.Status.String(),
		"server":          orderServer(o),
		"created":         o.CreatedAt,
		"rate":            o.ExchangeRate,
		"fee":             o.ChargedFee,
		"confirmations":   o.Confirmations,
		"ordered":         o.OrderedAmount,
		"from":            o.FromCurrency,
		"to":              o.ToCurrency,
		"amount":          o.InvoicedAmount,
		"receive":         o.ReceiveAmount,
		"address":         o.DepositAddress,
		"destination":     o.DestinationAddress,
		"refund":          o.RefundAddress,
		"txid":            o.TxID,
		"extraID":         o.ExtraID,
		"expiry":          o.ExpiryTime,
	}
}
func networkFor(symbol string, currencies []api.Currency) (string, error) {
	for _, c := range currencies {
		if strings.EqualFold(c.Symbol, symbol) {
			if len(c.Networks) == 0 {
				return "", nil
			}
			for _, n := range c.Networks {
				if strings.EqualFold(symbol, n) || strings.EqualFold(n, "mainnet") {
					return n, nil
				}
			}
		}
	}
	return "", errors.New("native asset network unavailable")
}
func (s *Service) exchange(req request) (any, error) {
	quick := req.Method == "convertMax" || req.Method == "convertPreview" || req.Method == "convertCreate"
	history := req.Method == "exchangeHistory" || req.Method == "exchangeRefresh" || req.Method == "exchangeSync"
	if runtime.GOOS == "ios" && !quick && !history {
		return nil, errors.New("trading unavailable on iOS")
	}
	m := s.manager
	var p exchangeRequest
	if json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid exchange parameters")
	}
	servers := m.InstantSwap.ExchangeServers()
	if req.Method == "exchangeHistory" {
		if p.Offset < 0 {
			return nil, errors.New("invalid order offset")
		}
		orders, err := m.InstantSwap.GetOrdersRaw(p.Offset, 101, true, "", "")
		if err != nil {
			return nil, err
		}
		names := []string{}
		for _, server := range servers {
			names = append(names, string(server.Server))
		}
		sort.Strings(names)
		rows := []object{}
		for _, order := range orders[:min(100, len(orders))] {
			rows = append(rows, orderView(order))
		}
		return object{"servers": names, "orders": rows, "hasMore": len(orders) > 100, "lastSynced": m.InstantSwap.GetLastSyncedTimeStamp(), "enabled": m.IsHTTPAPIPrivacyModeOff(utils.ExchangeHTTPAPI) && m.NetType() == utils.Mainnet}, nil
	}
	if m.NetType() != utils.Mainnet || !m.IsHTTPAPIPrivacyModeOff(utils.ExchangeHTTPAPI) {
		return nil, errors.New("exchange requires mainnet and Exchange API permission")
	}
	if quick {
		return s.convert(req, servers)
	}
	if req.Method == "exchangeSync" {
		return s.start(func(ctx context.Context) (any, error) {
			if err := m.InstantSwap.SyncContext(ctx); err != nil {
				return nil, err
			}
			return object{"lastSynced": m.InstantSwap.GetLastSyncedTimeStamp()}, nil
		})
	}
	if req.Method == "exchangeCreate" {
		q := s.quote
		s.quote = nil
		if q == nil || p.Quote != q.id || time.Now().After(q.until) {
			return nil, errors.New("request a fresh quote")
		}
		if _, e := s.getLoadedWallet(&q.order.SourceWalletID); e != nil {
			return nil, e
		}
		if _, e := s.getLoadedWallet(&q.order.DestinationWalletID); e != nil {
			return nil, e
		}
		return s.start(func(context.Context) (any, error) {
			service, e := m.InstantSwap.NewExchangeServer(q.order.ExchangeServer)
			if e != nil {
				return nil, e
			}
			// Provider credentials are only needed to construct the client.
			q.order.ExchangeServer.Config = swap.ExchangeConfig{}
			order, e := m.InstantSwap.CreateOrder(service, q.order)
			if e != nil {
				return nil, e
			}
			return orderView(order), nil
		})
	}
	if req.Method == "exchangeRefresh" {
		o, e := m.InstantSwap.GetOrderByUUIDRaw(p.UUID)
		if e != nil {
			return nil, e
		}
		p.Server = string(orderServer(o))
	}
	var provider swap.ExchangeServer
	for _, server := range servers {
		if string(server.Server) == p.Server {
			provider = server
			break
		}
	}
	if provider.Server == "" {
		return nil, errors.New("unknown provider")
	}
	service, e := m.InstantSwap.NewExchangeServer(provider)
	if e != nil {
		return nil, e
	}
	if req.Method == "exchangeRefresh" {
		return s.start(func(context.Context) (any, error) {
			o, e := m.InstantSwap.GetOrderInfo(service, p.UUID)
			if e != nil {
				return nil, e
			}
			return orderView(o), nil
		})
	}
	if req.Method == "exchangeQuote" {
		s.quote = nil
	}
	src, e := s.getLoadedWallet(p.WalletID)
	if e != nil {
		return nil, e
	}
	dst, e := s.getLoadedWallet(p.DestinationID)
	if e != nil {
		return nil, e
	}
	if src.GetAssetType() == dst.GetAssetType() || src.IsWatchingOnlyWallet() || p.Account == nil || p.DestinationAccount == nil || !accountCanSendReceive(src, *p.Account) || !accountCanSpend(src, *p.Account) || !accountCanSendReceive(dst, *p.DestinationAccount) {
		return nil, errors.New("select eligible accounts on two different chains")
	}
	from, to := src.GetAssetType().String(), dst.GetAssetType().String()
	coins := libwallet.DefaultRateRequestAmt(from)
	if req.Method == "exchangeQuote" {
		amount, e := parseCoinAmount(p.Amount)
		if e != nil {
			return nil, e
		}
		coins = float64(amount) / 1e8
		if math.Round(coins*1e8) != float64(amount) || amount > 1<<53 {
			return nil, errors.New("amount cannot be represented accurately")
		}
	}
	return s.start(func(ctx context.Context) (any, error) {
		currencies, e := service.GetCurrencies()
		if e != nil {
			return nil, e
		}
		a, e := networkFor(from, currencies)
		if e != nil {
			return nil, e
		}
		b, e := networkFor(to, currencies)
		if e != nil {
			return nil, e
		}
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		r, e := m.InstantSwap.GetExchangeRateInfo(service, api.ExchangeRateRequest{From: from, To: to, Amount: coins, FromNetwork: a, ToNetwork: b})
		if e != nil {
			return nil, e
		}
		if r == nil || r.ExchangeRate <= 0 || math.IsInf(r.ExchangeRate, 0) || math.IsNaN(r.ExchangeRate) {
			return nil, errors.New("no exchange rate available")
		}
		if req.Method == "exchangeRate" {
			return object{"from": from, "to": to, "rate": r.ExchangeRate, "min": r.Min, "max": r.Max}, nil
		}
		if coins < r.Min || (r.Max > 0 && coins > r.Max) || r.EstimatedAmount <= 0 || math.IsNaN(r.EstimatedAmount) || math.IsInf(r.EstimatedAmount, 0) {
			return nil, errors.New("amount outside provider limits or no rate available")
		}
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		// Do not derive or share addresses during price discovery.
		refund, e := src.CurrentAddress(*p.Account)
		if e != nil {
			return nil, e
		}
		destination, e := dst.CurrentAddress(*p.DestinationAccount)
		if e != nil {
			return nil, e
		}
		if !src.IsAddressValid(refund) || !dst.IsAddressValid(destination) {
			return nil, errors.New("invalid wallet address")
		}
		s.quote = &quote{s.sequence, time.Now().Add(time.Minute), swap.Order{Server: provider.Server, ExchangeServer: provider, SourceWalletID: *p.WalletID, SourceAccountNumber: *p.Account, DestinationWalletID: *p.DestinationID, DestinationAccountNumber: *p.DestinationAccount, InvoicedAmount: coins, FromCurrency: from, ToCurrency: to, FromNetwork: a, ToNetwork: b, Provider: r.Provider, Signature: r.Signature, RefundAddress: refund, DestinationAddress: destination}}
		return object{"quote": s.sequence, "rate": r.ExchangeRate, "receive": r.EstimatedAmount, "refund": refund, "destination": destination, "amount": p.Amount, "from": from, "to": to, "server": p.Server}, nil
	})
}
