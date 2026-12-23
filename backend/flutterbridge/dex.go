package flutterbridge

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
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
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

type dexRequest struct {
	Stream                                                       uint64
	Depth                                                        int
	MaintainTier                                                 bool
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
	options        *core.BondOptionsForm
	previousTarget uint64
	previousAsset  uint32
	id             uint64
	expires        time.Time
	trade          *core.TradeForm
	bond           *core.PostBondForm
}

func (s *Service) dexCall(req request) (any, error) {
	if runtime.GOOS == "ios" || s.manager.IsPrivacyModeOn() {
		return nil, errors.New("DEX unavailable on iOS or in privacy mode")
	}
	var p dexRequest
	if json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid DEX parameters")
	}
	switch req.Method {
	case "dexBookUpdates":
		return s.dexBookUpdates(p)
	case "dexBookClose":
		if s.dexStream != nil && s.dexStream.id == p.Stream {
			s.closeDEXBook()
		}
		return object{}, nil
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
			return dexStatus(c, m.NetType())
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
			return dexStatus(c, m.NetType())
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
			s.closeDEXBook()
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
		case "dexServer", "dexWatch", "dexDiscover", "dexBondReview", "dexBondOptionsReview":
			if p.Host == "" || strings.ContainsAny(p.Host, "/ @\\\n\r\t") {
				return nil, errors.New("enter a server host with optional port")
			}
			var cert any
			if p.Certificate != "" {
				cert = []byte(p.Certificate)
			}
			ex := c.Exchanges()[p.Host]
			configured := ex != nil
			registered := configured && !ex.ViewOnly
			if req.Method == "dexWatch" {
				if configured || p.Password != "" {
					return nil, errors.New("view-only mode requires a new server and no password")
				}
				viewer, ok := c.(interface {
					AddDEX([]byte, string, any) error
				})
				if !ok {
					return nil, errors.New("view-only mode is unavailable")
				}
				// Providing a password would also attempt account discovery.
				if err := viewer.AddDEX(nil, p.Host, cert); err != nil {
					return nil, err
				}
				return dexStatus(c, m.NetType())
			}
			var err error
			if req.Method == "dexDiscover" {
				if p.Password == "" {
					return nil, errors.New("trading password required")
				}
				ex, registered, err = c.DiscoverAccount(p.Host, []byte(p.Password), cert)
			} else if ex == nil {
				ex, err = c.GetDEXConfig(p.Host, cert)
			}
			if err != nil {
				return nil, err
			}
			if ex == nil {
				return nil, errors.New("server configuration unavailable")
			}
			if req.Method == "dexBondReview" || req.Method == "dexBondOptionsReview" {
				return s.dexBondReview(c, p, ex, registered, cert, req.Method == "dexBondOptionsReview")
			}
			bonds := []object{}
			for symbol, a := range ex.BondAssets {
				if !supportedAsset(a.ID) {
					continue
				}
				bonds = append(bonds, object{"asset": a.ID, "symbol": strings.ToUpper(symbol), "amount": a.Amt, "required": a.Confs, "linked": c.HasWallet(int32(a.ID))})
			}
			sort.Slice(bonds, func(i, j int) bool { return bonds[i]["symbol"].(string) < bonds[j]["symbol"].(string) })
			return object{"host": ex.Host, "configured": configured, "bonds": bonds, "registered": registered, "pendingBonds": dexPending(ex),
				"tier": ex.Auth.EffectiveTier, "target": ex.Auth.TargetTier, "asset": ex.Auth.BondAssetID, "cap": ex.Auth.MaxBondedAmt}, nil
		case "dexBook", "dexMax", "dexOrders", "dexEstimate", "dexReview":
			ex, err := c.Exchange(p.Host)
			if err != nil {
				return nil, err
			}
			market := ex.Markets[p.Market]
			if market == nil || !supportedAsset(market.BaseID) || !supportedAsset(market.QuoteID) {
				return nil, errors.New("unsupported market")
			}
			switch req.Method {
			case "dexBook":
				return s.openDEXBook(c, p, ex, market)
			case "dexOrders":
				return dexOrders(c, p, market)
			case "dexMax":
				return dexMaximum(c, p, market)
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
			if f := r.options; f != nil {
				updater, ok := c.(bondSettings)
				if !ok {
					return nil, errors.New("bond rotation unavailable")
				}
				// DiscoverAccount verifies the password locally on an already registered host.
				ex, found, e := c.DiscoverAccount(f.Host, []byte(p.Password), nil)
				if e != nil {
					return nil, e
				}
				if !found || ex == nil || ex.Auth.TargetTier != r.previousTarget || ex.Auth.BondAssetID != r.previousAsset {
					return nil, errors.New("bond settings changed, review again")
				}
				if f.BondAssetID != nil {
					if e = s.checkDexFunding(c, *f.BondAssetID); e != nil {
						return nil, e
					}
				}
				if ctx.Err() != nil {
					return nil, ctx.Err()
				}
				if e = updater.UpdateBondOptions(f); e != nil {
					return nil, e
				}
				return object{"target": *f.TargetTier}, nil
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
func dexStatus(c libwallet.DEXClient, net utils.NetworkType) (object, error) {
	out := object{"initialized": c.InitializedWithPassword(), "loggedIn": c.IsLoggedIn()}
	if !c.IsLoggedIn() {
		return out, nil
	}
	markets := []object{}
	exchanges := c.Exchanges()
	out["servers"] = dexServers(net, exchanges)
	for host, ex := range exchanges {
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
		if o.Type != order.CancelOrderType {
			rows = append(rows, dexOrder(o))
		}
	}
	out["markets"] = markets
	out["orders"] = rows
	return out, nil
}

func dexMarket(c libwallet.DEXClient, host, name string, ex *core.Exchange, m *core.Market) object {
	result := object{
		"host": host, "market": name, "base": strings.ToUpper(dex.BipIDSymbol(m.BaseID)), "quote": strings.ToUpper(dex.BipIDSymbol(m.QuoteID)),
		"lot": m.LotSize, "step": m.RateStep, "minRate": m.MinimumRate, "spot": m.SpotPrice, "buyBuffer": m.MarketBuyBuffer,
		"viewOnly": ex.ViewOnly, "tier": ex.Auth.EffectiveTier, "pending": ex.Auth.PendingStrength, "pendingBonds": dexPending(ex), "target": ex.Auth.TargetTier, "connected": ex.ConnectionStatus == comms.Connected && !ex.Disabled,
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
	if ex.ViewOnly || ex.Disabled || ex.ConnectionStatus != comms.Connected || ex.Auth.EffectiveTier < 1 {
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

func dexServers(net utils.NetworkType, exchanges map[string]*core.Exchange) []string {
	var network dex.Network
	switch net {
	case utils.Mainnet:
		network = dex.Mainnet
	case utils.Testnet:
		network = dex.Testnet
	default:
		network = dex.Simnet
	}
	// The linked DEX core supplies network-specific TLS certificates for these hosts.
	seen := make(map[string]bool)
	var names []string
	add := func(host string) {
		if !seen[host] {
			seen[host] = true
			names = append(names, host)
		}
	}
	for host := range core.CertStore[network] {
		add(host)
	}
	for host := range exchanges {
		add(host)
	}
	sort.Strings(names)
	return names
}

func dexPending(ex *core.Exchange) []object {
	pending := []object{}
	for _, b := range ex.Auth.PendingBonds {
		if b == nil {
			continue
		}
		row := object{"symbol": strings.ToUpper(b.Symbol), "id": b.CoinID, "confirmations": b.Confs}
		for _, asset := range ex.BondAssets {
			if asset.ID == b.AssetID {
				row["required"] = asset.Confs
			}
		}
		pending = append(pending, row)
	}
	return pending
}

func dexOrder(o *core.Order) object {
	reader := core.OrderReader{Order: o}
	live := o.Status.IsActive()
	matches := []object{}
	for _, match := range o.Matches {
		if match == nil || match.IsCancel {
			continue
		}
		live = live || match.Active
		row := object{"id": hex.EncodeToString(match.MatchID), "quantity": match.Qty, "rate": match.Rate, "status": match.Status.String(), "revoked": match.Revoked}
		for k, coin := range map[string]*core.Coin{"swap": match.Swap, "redeem": match.Redeem, "refund": match.Refund} {
			if coin != nil {
				row[k] = coin.StringID
			}
		}
		matches = append(matches, row)
	}
	out := object{"id": hex.EncodeToString(o.ID), "host": o.Host, "market": o.MarketID, "sell": o.Sell, "status": reader.StatusString(),
		"quantity": o.Qty, "filled": o.Filled, "active": live, "stamp": o.Stamp, "type": o.Type.String(), "rate": o.Rate,
		"immediate": o.Type == order.LimitOrderType && o.TimeInForce == order.ImmediateTiF, "cancelling": o.Cancelling,
		"canCancel": o.Status.IsActive() && !o.Cancelling && reader.Cancelable(), "matches": matches, "fees": o.FeesPaid}
	if o.Qty > 0 {
		out["settled"] = reader.SettledPercent()
		out["fillPercent"] = reader.FilledPercent()
	}
	return out
}

func dexOrders(c libwallet.DEXClient, p dexRequest, m *core.Market) (object, error) {
	cursor, err := hex.DecodeString(p.OrderID)
	if err != nil || len(cursor) != 0 && len(cursor) != order.OrderIDSize {
		return nil, errors.New("invalid order cursor")
	}
	f := &core.OrderFilter{N: 51, Hosts: []string{p.Host}, Offset: cursor, Market: &struct {
		Base  uint32 `json:"baseID"`
		Quote uint32 `json:"quoteID"`
	}{m.BaseID, m.QuoteID}}
	orders, err := c.Orders(f)
	if err != nil {
		return nil, err
	}
	out := object{}
	if len(orders) > 50 {
		orders = orders[:50]
		out["next"] = hex.EncodeToString(orders[49].ID)
	}
	rows := []object{}
	for _, o := range orders {
		if o.Type != order.CancelOrderType {
			rows = append(rows, dexOrder(o))
		}
	}
	out["orders"] = rows
	return out, nil
}

func dexMaximum(c libwallet.DEXClient, p dexRequest, m *core.Market) (object, error) {
	var result *core.MaxOrderEstimate
	var err error
	if p.Sell {
		result, err = c.MaxSell(p.Host, m.BaseID, m.QuoteID)
	} else {
		if p.Rate == 0 || p.Rate < m.MinimumRate || m.RateStep == 0 || p.Rate%m.RateStep != 0 {
			return nil, errors.New("enter a valid limit price")
		}
		result, err = c.MaxBuy(p.Host, m.BaseID, m.QuoteID, p.Rate)
	}
	if err != nil {
		return nil, err
	}
	if result == nil || result.Swap == nil || result.Swap.Lots == 0 {
		return nil, errors.New("no lots available at this price")
	}
	return object{"lots": result.Swap.Lots, "value": result.Swap.Value, "maxFees": result.Swap.MaxFees}, nil
}

type bondSettings interface {
	UpdateBondOptions(*core.BondOptionsForm) error
}

// The core's minimum bond cap is four times the tier value, including
// penalty compensation. Pin that cap in the reviewed form before submission.
func bondLimit(tiers, unit uint64) (uint64, error) {
	if tiers == 0 || tiers > 100000 || unit == 0 || unit > math.MaxInt64/4/tiers {
		return 0, errors.New("invalid bond cap")
	}
	return 4 * tiers * unit, nil
}

func (s *Service) dexBondReview(c libwallet.DEXClient, p dexRequest, ex *core.Exchange, registered bool, cert any, options bool) (object, error) {
	if p.Asset == nil || !supportedAsset(*p.Asset) || p.Lots > 100 {
		return nil, errors.New("select a supported asset and tier")
	}
	id := *p.Asset
	var unit uint64
	for _, a := range ex.BondAssets {
		if a.ID == id {
			unit = a.Amt
		}
	}
	disable := options && !p.MaintainTier
	if !disable && (!c.HasWallet(int32(id)) || p.Lots == 0 || unit == 0 || unit > math.MaxInt64/p.Lots) {
		return nil, errors.New("link a funding wallet and choose a valid tier")
	}
	r := &dexReview{id: s.sequence, expires: time.Now().Add(time.Minute)}
	out := object{"review": r.id, "host": ex.Host, "asset": strings.ToUpper(dex.BipIDSymbol(id)), "tier": p.Lots,
		"maintainTier": p.MaintainTier, "registered": registered, "target": ex.Auth.TargetTier, "currentTier": ex.Auth.EffectiveTier}
	if options {
		if !registered {
			return nil, errors.New("register before changing renewal settings")
		}
		if _, ok := c.(bondSettings); !ok {
			return nil, errors.New("bond rotation is unavailable")
		}
		f := &core.BondOptionsForm{Host: ex.Host, TargetTier: &p.Lots}
		if disable {
			if p.Lots != 0 || ex.Auth.TargetTier == 0 || id != ex.Auth.BondAssetID {
				return nil, errors.New("invalid renewal stop request")
			}
		} else {
			limit, err := bondLimit(max(ex.Auth.TargetTier, p.Lots)+uint64(ex.Auth.PenaltyComps), unit)
			if err != nil {
				return nil, err
			}
			f.BondAssetID = &id
			f.MaxBondedAmt = &limit
			out["cap"], out["amount"], out["buffer"] = limit, unit*p.Lots, c.BondsFeeBuffer(id)
		}
		r.options = f
		r.previousTarget = ex.Auth.TargetTier
		r.previousAsset = ex.Auth.BondAssetID
	} else {
		f := &core.PostBondForm{Addr: ex.Host, Asset: &id, Bond: p.Lots * unit, Cert: cert, FeeBuffer: c.BondsFeeBuffer(id)}
		if registered {
			if p.MaintainTier {
				return nil, errors.New("use renewal settings for an existing account")
			}
		} else {
			f.MaintainTier = &p.MaintainTier
			if p.MaintainTier {
				limit, err := bondLimit(p.Lots, unit)
				if err != nil {
					return nil, err
				}
				f.MaxBondedAmt = &limit
				out["cap"] = limit
			}
		}
		r.bond = f
		out["amount"], out["buffer"] = f.Bond, f.FeeBuffer
	}
	s.dexReview = r
	return out, nil
}
