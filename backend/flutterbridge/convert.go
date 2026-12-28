package flutterbridge

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"sort"
	"strings"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	swap "github.com/crypto-power/cryptopower/libwallet/instantswap"
	api "github.com/crypto-power/instantswap/instantswap"
	"github.com/ethereum/go-ethereum/common"
)

// No recipient, refund address or provider credentials come from the UI.
type convertAsset struct {
	WalletID                           int
	Account                            int32
	ProfileID, Chain, Symbol, Contract string
	ChainID                            int64
}

type convertEndpoint struct {
	address   string
	networks  []string // explicit provider network names, never inferred from an address
	precision int
}

func (s *Service) resolveConvert(a convertAsset, spend bool) (convertEndpoint, error) {
	invalid := errors.New("unavailable or unverified conversion account")
	if a.ChainID != 0 {
		if a.Chain != "" {
			return convertEndpoint{}, invalid
		}
		if a.ProfileID != "" && !profileID.MatchString(a.ProfileID) {
			return convertEndpoint{}, invalid
		}
		addr, verified, err := s.vault(a.ProfileID).Account()
		if err != nil || !verified || addr == (common.Address{}) {
			return convertEndpoint{}, invalid
		}
		names := map[int64][]string{1: {"ethereum", "erc20", "eth"}, 56: {"bsc", "bep20"}, 137: {"polygon", "matic"}, 43114: {"avaxc", "avalanche c-chain"}, 8453: {"base"}, 42161: {"arbitrum", "arbitrum one"}, 10: {"optimism"}}
		for _, n := range selectedNetworks(evm.Networks("mainnet"), s.evmSelection(a.ProfileID)) {
			if n.ID != a.ChainID || len(names[n.ID]) == 0 || (spend && n.ReadOnly) {
				continue
			}
			if a.Contract == "" && a.Symbol == n.Symbol {
				return convertEndpoint{addr.Hex(), names[n.ID], 8}, nil
			}
			for _, t := range n.Tokens {
				if !t.Custom && a.Contract == t.Contract && a.Symbol == t.Symbol {
					return convertEndpoint{addr.Hex(), names[n.ID], min(8, t.Decimals)}, nil
				}
			}
		}
		return convertEndpoint{}, invalid
	}
	if a.Contract != "" || a.ProfileID != "" {
		return convertEndpoint{}, invalid
	}
	if a.Chain != "" {
		p, _, err := s.profileSource(&a.WalletID)
		if err != nil {
			return convertEndpoint{}, invalid
		}
		for _, c := range s.profileChains(p.ID) {
			if c != a.Chain || (a.Symbol != c && !(a.Symbol == "USDT" && s.usdtEnabled(p.ID, c))) {
				continue
			}
			address := s.publicAddress("profile/" + p.ID + "/" + c)
			if address == "" {
				return convertEndpoint{}, errors.New("open Receive for this network to unlock its address first")
			}
			names := []string{"tron", "trx", "trc20"}
			if c == "SOL" {
				names = []string{"solana", "sol", "spl"}
			}
			precision := 6
			if a.Symbol == "SOL" {
				precision = 8
			}
			return convertEndpoint{address, names, precision}, nil
		}
		return convertEndpoint{}, invalid
	}
	w, err := s.getLoadedWallet(&a.WalletID)
	if err != nil || w.GetAssetType().String() != a.Symbol || !accountCanSendReceive(w, a.Account) || spend && (w.IsWatchingOnlyWallet() || !accountCanSpend(w, a.Account)) {
		return convertEndpoint{}, invalid
	}
	address, err := w.CurrentAddress(a.Account)
	if err != nil || !w.IsAddressValid(address) {
		return convertEndpoint{}, invalid
	}
	return convertEndpoint{address, nil, 8}, nil
}

// Some legacy providers ignore network parameters entirely. Restrict them
// to the existing unambiguous BTC/LTC/DCR pairs.
func convertNetwork(symbol string, endpoint convertEndpoint, currencies []api.Currency) (string, error) {
	if len(endpoint.networks) == 0 {
		return networkFor(symbol, currencies)
	}
	for _, c := range currencies {
		if !strings.EqualFold(c.Symbol, symbol) {
			continue
		}
		for _, name := range c.Networks {
			for _, allowed := range endpoint.networks {
				if strings.EqualFold(name, allowed) {
					return name, nil
				}
			}
		}
	}
	return "", errors.New("unsupported network")
}

type convertRequest struct {
	From, To convertAsset
	Amount   string
	Quote    uint64
}
type convertPlan struct {
	request convertRequest
	quote   quote
	receive float64
}

type convertOffer struct {
	server   swap.ExchangeServer
	from, to string
	rate     api.ExchangeRateInfo
	at       time.Time
}

func validLimits(r api.ExchangeRateInfo) bool {
	return r.Min >= 0 && !math.IsInf(r.Min, 0) && (r.Max == 0 || r.Max >= r.Min && !math.IsInf(r.Max, 0))
}

func validRate(r api.ExchangeRateInfo, value float64) bool {
	return validLimits(r) && r.ExchangeRate > 0 && !math.IsInf(r.ExchangeRate, 0) &&
		r.EstimatedAmount > 0 && !math.IsInf(r.EstimatedAmount, 0) &&
		value >= r.Min && (r.Max == 0 || value <= r.Max)
}

func (p convertRequest) offer(client api.IDExchange, from, to convertEndpoint, value float64) (convertOffer, error) {
	currencies, err := client.GetCurrencies()
	if err != nil {
		return convertOffer{}, err
	}
	a, err := convertNetwork(p.From.Symbol, from, currencies)
	if err != nil {
		return convertOffer{}, err
	}
	b, err := convertNetwork(p.To.Symbol, to, currencies)
	if err != nil {
		return convertOffer{}, err
	}
	r, err := client.GetExchangeRateInfo(api.ExchangeRateRequest{From: p.From.Symbol, To: p.To.Symbol, FromNetwork: a, ToNetwork: b, Amount: value})
	return convertOffer{from: a, to: b, rate: r, at: time.Now()}, err
}

func (s *Service) convert(req request, servers []swap.ExchangeServer) (any, error) {
	var p convertRequest
	if json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid conversion request")
	}
	previous := s.conversion
	s.conversion = nil
	if req.Method == "convertCreate" {
		if previous == nil || p.Quote == 0 || previous.quote.id != p.Quote || !time.Now().Before(previous.quote.until) {
			return nil, errors.New("preview this conversion again")
		}
		p = previous.request
	}
	from, err := s.resolveConvert(p.From, true)
	if err != nil {
		return nil, err
	}
	if req.Method == "convertMax" {
		if len(from.networks) != 0 || s.draft != nil && time.Now().Before(s.draft.expires) {
			return nil, errors.New("finish pending transfer reviews before estimating Max")
		}
		// Use a local address as a size estimate. The actual deposit has a new review.
		raw, err := json.Marshal(plan{WalletID: &p.From.WalletID, AccountNumber: &p.From.Account, Address: from.address, SendMax: true})
		if err != nil {
			return nil, err
		}
		estimate, err := s.sendPrepare(raw)
		s.draft = nil
		if err != nil {
			return nil, err
		}
		value := strings.Fields(estimate["amount"].(string))
		if len(value) == 0 {
			return nil, errors.New("no spendable balance")
		}
		atoms, err := parseCoinAmount(value[0])
		if err != nil {
			return nil, err
		}
		return object{"amount": fmt.Sprintf("%d.%08d", atoms/1e8, atoms%1e8), "fee": estimate["fee"]}, nil
	}
	to, err := s.resolveConvert(p.To, false)
	if err != nil {
		return nil, err
	}
	if p.From.Symbol == p.To.Symbol {
		return nil, errors.New("choose two different assets")
	}
	exchange := s.manager.InstantSwap
	if req.Method == "convertCreate" {
		order := previous.quote.order
		if order.RefundAddress != from.address || order.DestinationAddress != to.address {
			return nil, errors.New("account changed, preview again")
		}
		return s.start(func(context.Context) (any, error) {
			client, err := exchange.NewExchangeServer(order.ExchangeServer)
			if err != nil {
				return nil, errors.New("provider unavailable")
			}
			order.ExchangeServer.Config = swap.ExchangeConfig{}
			changed := errors.New("provider changed the order details. Do not fund it. Check with the provider before retrying")
			created, err := exchange.CreateCheckedOrder(client, order, func(created *swap.Order) error {
				if !matchesConversion(order, *created, previous.receive) {
					return changed
				}
				return nil
			})
			if err == changed {
				return nil, changed
			}
			if err != nil {
				return nil, errors.New("order status uncertain. Check provider and history before retrying")
			}
			return orderView(created), nil
		})
	}
	units, err := parseCoinAmount(p.Amount)
	if err != nil {
		return nil, err
	}
	value := float64(units) / 1e8
	if units > 1<<53 || int64(math.Round(value*1e8)) != units || units%int64(math.Pow10(8-from.precision)) != 0 {
		return nil, errors.New("amount exceeds asset precision")
	}
	if p.From.ChainID == 0 && p.From.Chain == "" {
		w, err := s.getLoadedWallet(&p.From.WalletID)
		if err != nil {
			return nil, err
		}
		balance, err := w.GetAccountBalance(p.From.Account)
		if err != nil || balance == nil || balance.Spendable == nil || balance.Spendable.ToInt() <= units {
			return nil, errors.New("leave sufficient spendable balance for the transfer fee")
		}
	}
	// Capture a unique ID outside the worker. Subsequent jobs may advance sequence.
	id := s.sequence + 1
	return s.start(func(parent context.Context) (any, error) {
		ctx, cancel := context.WithTimeout(parent, 20*time.Second)
		defer cancel()
		results := make(chan convertOffer, len(servers))
		pending := 0
		for _, server := range servers {
			if (len(from.networks) > 0 || len(to.networks) > 0) && server.Server != swap.Trocador {
				continue
			}
			client, err := exchange.NewExchangeServer(server)
			if err != nil {
				continue
			}
			pending++
			go func() {
				offer, err := p.offer(client, from, to, value)
				if err != nil {
					offer = convertOffer{}
				}
				offer.server = server
				results <- offer
			}()
		}
		var offers []convertOffer
		limits := []object{}
		for pending > 0 {
			select {
			case <-ctx.Done():
				pending = 0
			case offer := <-results:
				pending--
				r := offer.rate
				if validRate(r, value) {
					offers = append(offers, offer)
				} else if validLimits(r) && (value < r.Min || r.Max > 0 && value > r.Max) {
					limits = append(limits, object{"server": offer.server.Server, "min": r.Min, "max": r.Max})
				}
			}
		}
		if parent.Err() != nil {
			return nil, parent.Err()
		}
		return s.selectConversion(id, p, value, from.address, to.address, offers, limits), nil
	})
}

func (s *Service) selectConversion(id uint64, p convertRequest, value float64, refund, destination string, offers []convertOffer, limits []object) object {
	sort.Slice(offers, func(i, j int) bool {
		if offers[i].rate.EstimatedAmount == offers[j].rate.EstimatedAmount {
			return offers[i].server.Server < offers[j].server.Server
		}
		return offers[i].rate.EstimatedAmount > offers[j].rate.EstimatedAmount
	})
	rows := []object{}
	for _, o := range offers {
		rows = append(rows, object{"server": o.server.Server, "receive": o.rate.EstimatedAmount, "rate": o.rate.ExchangeRate, "min": o.rate.Min, "max": o.rate.Max})
	}
	result := object{"offers": rows, "limits": limits}
	if len(offers) == 0 {
		return result
	}
	best := offers[0]
	r := best.rate
	order := swap.Order{
		Server: best.server.Server, ExchangeServer: best.server,
		SourceWalletID: p.From.WalletID, SourceAccountNumber: p.From.Account,
		DestinationWalletID: p.To.WalletID, DestinationAccountNumber: p.To.Account,
		InvoicedAmount: value, FromCurrency: p.From.Symbol, ToCurrency: p.To.Symbol,
		FromNetwork: best.from, ToNetwork: best.to,
		Provider: r.Provider, Signature: r.Signature,
		RefundAddress: refund, DestinationAddress: destination,
	}
	until := best.at.Add(time.Minute)
	s.conversion = &convertPlan{p, quote{id, until, order}, r.EstimatedAmount}
	result["quote"], result["expires"], result["refund"], result["destination"] = id, until.Unix(), refund, destination
	return result
}

func matchesConversion(q, o swap.Order, received float64) bool {
	return o.UUID != "" && o.DepositAddress != "" && o.ExtraID == "" &&
		strings.EqualFold(o.FromCurrency, q.FromCurrency) && strings.EqualFold(o.ToCurrency, q.ToCurrency) &&
		o.DestinationAddress == q.DestinationAddress && q.InvoicedAmount == o.InvoicedAmount &&
		o.OrderedAmount >= received && !math.IsInf(o.OrderedAmount, 0)
}
