package flutterbridge

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"time"

	"decred.org/dcrdex/client/comms"
	"decred.org/dcrdex/client/core"
	"decred.org/dcrdex/dex"
	"decred.org/dcrdex/dex/order"
	"github.com/crypto-power/cryptopower/dexc"
	"github.com/crypto-power/cryptopower/libwallet"
)

type dexRequest struct {
	Host, Password, WalletPassword, Market, OrderID, Certificate string
	Account                                                      *int32
	WalletID                                                     *int
	Asset                                                        *uint32
	Sell                                                         bool
	MarketOrder, Immediate                                       bool
	Seed                                                         *string
	QuoteBudget                                                  uint64
	Rate, Lots, Review                                           uint64
}
type dexReview struct {
	id      uint64
	expires time.Time
	trade   *core.TradeForm
	bond    *core.PostBondForm
}

func (s *Service) dexCall(req request) (any, error) {
	if runtime.GOOS == "ios" || s.manager.IsPrivacyModeOn() {
		return nil, errors.New("DEX unavailable on iOS or in privacy mode")
	}
	var p dexRequest
	if json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid DEX parameters")
	}
	return s.start(func(ctx context.Context) (any, error) {
		m := s.manager
		if req.Method == "dexOpen" && !m.DEXCInitialized() {
			life, cancel := context.WithCancel(context.Background())
			m.UpdateDEXCtx(life)
			m.InitializeDEX()
			if !m.DEXCInitialized() {
				cancel()
				return nil, errors.New("DEX initialization failed")
			}
			s.dexCancel = cancel
		}
		c := m.DexClient()
		if c == nil || !c.IsInitialized() {
			return nil, errors.New("open DCRDEX first")
		}
		select {
		case <-c.Ready():
		case <-ctx.Done():
			return nil, ctx.Err()
		}
		if req.Method == "dexOpen" {
			return dexStatus(c)
		}
		if req.Method == "dexLogin" || req.Method == "dexInit" {
			if p.Password == "" {
				return nil, errors.New("trading password required")
			}
			if req.Method == "dexInit" {
				if c.InitializedWithPassword() {
					return nil, errors.New("already initialized")
				}
				if e := c.InitWithPassword([]byte(p.Password), p.Seed); e != nil {
					return nil, e
				}
			}
			if e := c.Login([]byte(p.Password)); e != nil {
				return nil, e
			}
			return dexStatus(c)
		}
		if !c.IsLoggedIn() {
			return nil, errors.New("sign in to DCRDEX first")
		}
		switch req.Method {
		case "dexReset":
			if p.Password == "" || c.Active() {
				return nil, errors.New("provide the trading password and finish all active trades before resetting DCRDEX")
			}
			// Reauthenticate even if a trading session is already open.
			if _, err := c.ExportSeed([]byte(p.Password)); err != nil {
				return nil, errors.New("could not verify trading password")
			}
			if ctx.Err() != nil {
				return nil, ctx.Err()
			}
			if err := m.DeleteDEXData(); err != nil {
				return nil, err
			}
			s.dexReview = nil
			if s.dexCancel != nil {
				s.dexCancel()
				s.dexCancel = nil
			}
			return object{}, nil
		case "dexSeed":
			if p.Password == "" {
				return nil, errors.New("trading password required")
			}
			seed, err := c.ExportSeed([]byte(p.Password))
			if err != nil {
				return nil, err
			}
			return object{"seed": seed}, nil
		case "dexWallet":
			a, err := s.getLoadedWallet(p.WalletID)
			if err != nil {
				return nil, err
			}
			if a.IsWatchingOnlyWallet() || p.Account == nil || !accountCanSendReceive(a, *p.Account) || !accountCanSpend(a, *p.Account) || p.Password == "" || p.WalletPassword == "" {
				return nil, errors.New("select an eligible account and supply both passwords")
			}
			if _, err = a.GetAccount(*p.Account); err != nil {
				return nil, err
			}
			id, ok := dex.BipSymbolID(strings.ToLower(a.GetAssetType().String()))
			if !ok || c.HasWallet(int32(id)) {
				return nil, errors.New("unsupported or already linked asset")
			}
			cfg := map[string]string{dexc.WalletIDConfigKey: fmt.Sprint(*p.WalletID), dexc.WalletAccountNumberConfigKey: fmt.Sprint(*p.Account)}
			return nil, c.AddWallet(id, cfg, []byte(p.Password), []byte(p.WalletPassword))
		case "dexServer", "dexBondReview":
			if p.Host == "" || strings.ContainsAny(p.Host, "/ @\\") {
				return nil, errors.New("enter a server host with optional port")
			}
			var cert any
			if p.Certificate != "" {
				cert = []byte(p.Certificate)
			}
			ex, err := c.GetDEXConfig(p.Host, cert)
			if err != nil {
				return nil, err
			}
			bonds := []object{}
			for symbol, a := range ex.BondAssets {
				if !supportedAsset(a.ID) {
					continue
				}
				if req.Method == "dexBondReview" && p.Asset != nil && a.ID == *p.Asset {
					if !c.HasWallet(int32(a.ID)) || p.Lots == 0 || p.Lots > 100 || a.Amt == 0 || p.Lots > ^uint64(0)/a.Amt {
						return nil, errors.New("link a funding wallet and choose a valid tier")
					}
					maintain := false
					f := &core.PostBondForm{Addr: p.Host, Asset: p.Asset, Bond: p.Lots * a.Amt, Cert: cert, FeeBuffer: c.BondsFeeBuffer(a.ID), MaintainTier: &maintain}
					s.dexReview = &dexReview{id: s.sequence, expires: time.Now().Add(time.Minute), bond: f}
					return object{"review": s.sequence, "asset": symbol, "amount": f.Bond, "buffer": f.FeeBuffer, "host": f.Addr}, nil
				}
				bonds = append(bonds, object{"asset": a.ID, "symbol": symbol, "amount": a.Amt})
			}
			if req.Method == "dexBondReview" {
				return nil, errors.New("unsupported bond asset")
			}
			return object{"host": ex.Host, "bonds": bonds}, nil
		case "dexBook", "dexEstimate", "dexReview":
			ex, err := c.Exchange(p.Host)
			if err != nil {
				return nil, err
			}
			market := ex.Markets[p.Market]
			if market == nil || !supportedAsset(market.BaseID) || !supportedAsset(market.QuoteID) {
				return nil, errors.New("unsupported market")
			}
			if req.Method == "dexBook" {
				book, feed, e := c.SyncBook(p.Host, market.BaseID, market.QuoteID)
				if e != nil {
					return nil, e
				}
				defer feed.Close()
				rows := []object{}
				for _, sell := range []bool{true, false} {
					orders, _, e := book.BestNOrders(10, sell)
					if e != nil {
						return nil, e
					}
					for _, o := range orders {
						rows = append(rows, object{"sell": sell, "quantity": o.Quantity, "rate": o.Rate, "epoch": o.Epoch})
					}
				}
				mid, _ := book.MidGap()
				return object{"orders": rows, "epoch": book.CurrentEpoch(), "mid": mid, "market": dexMarket(c, p.Host, p.Market, ex, market)}, nil
			}
			f, err := p.tradeForm(ex, market)
			if err != nil {
				return nil, err
			}
			if p.MarketOrder {
				// Keep the book subscribed throughout the depth and fee estimate.
				_, feed, e := c.SyncBook(p.Host, market.BaseID, market.QuoteID)
				if e != nil {
					return nil, e
				}
				defer feed.Close()
			}
			estimate, err := c.PreOrder(f)
			if err != nil {
				return nil, err
			}
			if estimate == nil || estimate.Swap == nil || estimate.Swap.Estimate == nil || estimate.Redeem == nil || estimate.Redeem.Estimate == nil {
				return nil, errors.New("unable to estimate order fees")
			}
			if req.Method == "dexEstimate" {
				return object{"estimate": estimate}, nil
			}
			s.dexReview = &dexReview{id: s.sequence, expires: time.Now().Add(time.Minute), trade: f}
			return object{"review": s.sequence, "market": p.Market, "marketOrder": p.MarketOrder, "immediate": f.TifNow, "quantity": f.Qty, "rate": f.Rate, "sell": f.Sell, "host": f.Host, "estimate": estimate}, nil
		case "dexConfirm":
			r := s.dexReview
			s.dexReview = nil
			if r == nil || r.id != p.Review || time.Now().After(r.expires) || p.Password == "" {
				return nil, errors.New("review again before confirming")
			}
			if r.bond != nil {
				if err := s.checkDexFunding(c, *r.bond.Asset); err != nil {
					return nil, err
				}
				r.bond.AppPass = []byte(p.Password)
				res, e := c.PostBond(r.bond)
				if e != nil {
					return nil, e
				}
				return object{"id": res.BondID}, nil
			}
			asset := r.trade.Quote
			if r.trade.Sell {
				asset = r.trade.Base
			}
			if err := s.checkDexFunding(c, asset); err != nil {
				return nil, err
			}
			order, e := c.Trade([]byte(p.Password), r.trade)
			if e != nil {
				return nil, e
			}
			return object{"id": hex.EncodeToString(order.ID)}, nil
		case "dexCancel":
			id, e := hex.DecodeString(p.OrderID)
			if e != nil || len(id) != 32 {
				return nil, errors.New("invalid order ID")
			}
			return nil, c.Cancel(id)
		}
		return nil, errors.New("unknown DEX command")
	})
}

// The mixer policy can change while an account is linked or awaiting confirmation.
func (s *Service) checkDexFunding(c libwallet.DEXClient, asset uint32) error {
	settings, err := c.WalletSettings(asset)
	if err != nil {
		return err
	}
	id, err := strconv.Atoi(settings[dexc.WalletIDConfigKey])
	if err != nil {
		return errors.New("invalid trading wallet")
	}
	wallet, err := s.getLoadedWallet(&id)
	if err != nil {
		return err
	}
	account, err := strconv.ParseInt(settings[dexc.WalletAccountNumberConfigKey], 10, 32)
	if err != nil || !accountCanSpend(wallet, int32(account)) {
		return errors.New("the linked account cannot currently spend")
	}
	return nil
}

func supportedAsset(id uint32) bool { return id == 0 || id == 2 || id == 42 }
func dexStatus(c libwallet.DEXClient) (object, error) {
	out := object{"initialized": c.InitializedWithPassword(), "loggedIn": c.IsLoggedIn()}
	if !c.IsLoggedIn() {
		return out, nil
	}
	markets := []object{}
	for host, ex := range c.Exchanges() {
		for id, m := range ex.Markets {
			if supportedAsset(m.BaseID) && supportedAsset(m.QuoteID) {
				markets = append(markets, dexMarket(c, host, id, ex, m))
			}
		}
	}
	sort.Slice(markets, func(i, j int) bool {
		a, b := markets[i], markets[j]
		if a["host"] != b["host"] {
			return a["host"].(string) < b["host"].(string)
		}
		return a["market"].(string) < b["market"].(string)
	})
	orders, e := c.Orders(&core.OrderFilter{N: 100})
	if e != nil {
		return nil, e
	}
	rows := []object{}
	for _, o := range orders {
		rows = append(rows, object{"id": hex.EncodeToString(o.ID), "host": o.Host, "market": o.MarketID, "sell": o.Sell, "status": o.Status.String(), "quantity": o.Qty, "filled": o.Filled, "active": o.Status.IsActive(),
			"stamp": o.Stamp, "type": o.Type.String(), "rate": o.Rate, "immediate": o.TimeInForce == order.ImmediateTiF, "cancelling": o.Cancelling,
			"canCancel": o.Status.IsActive() && !o.Cancelling && o.Type == order.LimitOrderType && o.TimeInForce == order.StandingTiF})
	}
	out["markets"] = markets
	out["orders"] = rows
	return out, nil
}

func dexMarket(c libwallet.DEXClient, host, name string, ex *core.Exchange, m *core.Market) object {
	result := object{
		"host": host, "market": name, "base": strings.ToUpper(dex.BipIDSymbol(m.BaseID)), "quote": strings.ToUpper(dex.BipIDSymbol(m.QuoteID)),
		"lot": m.LotSize, "step": m.RateStep, "minRate": m.MinimumRate, "spot": m.SpotPrice, "buyBuffer": m.MarketBuyBuffer,
		"tier": ex.Auth.EffectiveTier, "pending": ex.Auth.PendingStrength, "target": ex.Auth.TargetTier, "connected": ex.ConnectionStatus == comms.Connected && !ex.Disabled,
	}
	for key, id := range map[string]uint32{"base": m.BaseID, "quote": m.QuoteID} {
		wallet := c.WalletState(id)
		result[key+"Linked"] = wallet != nil && !wallet.Disabled
		if wallet != nil && wallet.Balance != nil && wallet.Balance.Balance != nil {
			result[key+"Available"] = wallet.Balance.Available
		}
	}
	return result
}

func (p dexRequest) tradeForm(ex *core.Exchange, m *core.Market) (*core.TradeForm, error) {
	if ex.Disabled || ex.ConnectionStatus != comms.Connected || ex.Auth.EffectiveTier < 1 {
		return nil, errors.New("trading requires a connected server and an effective tier of at least 1")
	}
	if p.MarketOrder && p.Immediate || !p.MarketOrder && p.Rate < m.MinimumRate {
		return nil, errors.New("invalid time in force or price below market minimum")
	}
	qty, err := p.quantity(m.LotSize, m.RateStep)
	if err != nil {
		return nil, err
	}
	return &core.TradeForm{Host: p.Host, IsLimit: !p.MarketOrder, Sell: p.Sell, Base: m.BaseID, Quote: m.QuoteID, Qty: qty, Rate: p.Rate, TifNow: p.Immediate}, nil
}

// Core takes quote atoms for market buys and base atoms for all other trades.
func (p dexRequest) quantity(lotSize, step uint64) (uint64, error) {
	if lotSize == 0 || (!p.MarketOrder && (step == 0 || p.Rate == 0 || p.Rate%step != 0)) || (p.MarketOrder && p.Rate != 0) {
		return 0, errors.New("invalid market or price step")
	}
	if p.MarketOrder && !p.Sell {
		if p.QuoteBudget == 0 || p.Lots != 0 {
			return 0, errors.New("specify a quote budget only")
		}
		return p.QuoteBudget, nil
	}
	if p.QuoteBudget != 0 || p.Lots == 0 || p.Lots > ^uint64(0)/lotSize {
		return 0, errors.New("invalid lot count")
	}
	return p.Lots * lotSize, nil
}
