package flutterbridge

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sync/atomic"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/crypto-power/cryptopower/ui/values"
)

type object = map[string]any

var services = map[string]utils.HTTPAPIType{"Governance API(s)": utils.GovernanceHTTPAPI, "Exchange API": utils.ExchangeHTTPAPI, "VSP API": utils.VspAPI, "Fee Rates API": utils.FeeRateHTTPAPI, "Check for Update API": utils.UpdateAPI}

func (s *Service) settings() object {
	m := s.manager
	out := object{"privacy": m.IsPrivacyModeOn(), "notifications": m.IsTransactionNotificationsOn(), "dark": m.IsDarkModeOn(), "language": m.GetLanguagePreference(), "exchange": m.GetCurrencyConversionExchange(), "startup": m.IsStartupSecuritySet()}
	for name, k := range services {
		out[name] = m.IsHTTPAPIPrivacyModeOff(k)
	}
	return out
}

type featureParams struct {
	WalletID                                                    *int
	Account, Other                                              *int32
	Enabled                                                     *bool
	Name, Value, Passphrase, NewPassphrase, Choice, Token, Host string
	Count                                                       int32
	Price                                                       int64
	Operation                                                   uint64
}

func (s *Service) setPreference(p featureParams) (any, error) {
	m := s.manager
	switch p.Name {
	case "startup":
		if p.NewPassphrase == "" && !m.IsStartupSecuritySet() {
			return nil, errors.New("startup password required")
		}
		if err := m.ChangeStartupPassphrase(p.Passphrase, p.NewPassphrase, w.PassphraseTypePass); err != nil {
			return nil, err
		}
	case "language":
		switch p.Value {
		case "en", "fr", "es", "zh":
			m.SetLanguagePreference(p.Value)
		default:
			return nil, errors.New("unsupported language")
		}
	case "exchange":
		if m.IsPrivacyModeOn() {
			return nil, errors.New("privacy mode is enabled")
		}
		switch p.Value {
		case "none", "binance", "binanceus", "kucoin", "coinpaprika", "messari":
			m.SetCurrencyConversionExchange(p.Value)
		default:
			return nil, errors.New("unknown rate source")
		}
		out := s.settings()
		out["exchange"] = p.Value
		return out, nil
	default:
		if p.Enabled == nil {
			return nil, errors.New("setting value required")
		}
		switch p.Name {
		case "privacy":
			m.SetPrivacyMode(*p.Enabled)
		case "notifications":
			m.SetTransactionsNotifications(*p.Enabled)
		case "dark":
			m.SetDarkMode(*p.Enabled)
		default:
			k, ok := services[p.Name]
			if !ok || m.IsPrivacyModeOn() {
				return nil, errors.New("unavailable setting")
			}
			m.SetHTTPAPIPrivacyMode(k, *p.Enabled)
		}
	}
	return s.settings(), nil
}

type activity struct {
	wallet   w.Asset
	revision atomic.Uint64
	percent  atomic.Int32
	target   atomic.Int32
}

const listenerID = "flutterbridge"

func (s *Service) watch(wallet w.Asset) (any, error) {
	id := wallet.GetWalletID()
	a := s.activity[id]
	if a == nil {
		a = &activity{wallet: wallet}
		changed := func() { a.revision.Add(1) }
		progress := func(g *w.GeneralSyncProgress) {
			if g != nil {
				a.percent.Store(g.TotalSyncProgress)
			}
		}
		err := wallet.AddSyncProgressListener(&w.SyncProgressListener{
			OnSyncStarted:        func() { a.target.Store(0); a.percent.Store(0); changed() },
			OnSyncCompleted:      func() { a.percent.Store(100); changed() },
			OnSyncEndedWithError: func(error) { changed() }, OnSyncCanceled: func(bool) { changed() },
			OnPeerConnectedOrDisconnected: func(int32) { changed() },
			OnCFiltersFetchProgress: func(r *w.CFiltersFetchProgressReport) {
				if r != nil {
					progress(r.GeneralSyncProgress)
				}
			},
			OnHeadersFetchProgress: func(r *w.HeadersFetchProgressReport) {
				if r != nil {
					a.target.Store(r.TotalHeadersToFetch)
					progress(r.GeneralSyncProgress)
				}
			},
			OnHeadersRescanProgress: func(r *w.HeadersRescanProgressReport) {
				if r != nil {
					progress(r.GeneralSyncProgress)
				}
			},
			OnAddressDiscoveryProgress: func(r *w.AddressDiscoveryProgressReport) {
				if r != nil {
					progress(r.GeneralSyncProgress)
				}
			},
		}, listenerID)
		if err != nil {
			return nil, err
		}
		err = wallet.AddTxAndBlockNotificationListener(&w.TxAndBlockNotificationListener{
			OnTransaction: func(int, *w.Transaction) { changed() }, OnBlockAttached: func(int, int32) { changed() }, OnTransactionConfirmed: func(int, string, int32) { changed() },
		}, listenerID)
		if err != nil {
			wallet.RemoveSyncProgressListener(listenerID)
			return nil, err
		}
		s.activity[id] = a
	}
	// Whole percentages can stay at zero for minutes on a long initial
	// download. Give iOS the actual header counts for continued processing.
	var height int32
	target := a.target.Load()
	if target > 0 && wallet.IsSyncing() {
		if block := wallet.GetBestBlock(); block != nil {
			height = block.Height
		}
	}
	return object{
		"syncHeight":    height,
		"syncTarget":    target,
		"network":       s.manager.NetType(),
		"autoSync":      wallet.ReadBoolConfigValueForKey(w.AutoSyncConfigKey, false),
		"ratesRevision": s.rateRevision.Load(),
		"walletId":      id,
		"revision":      a.revision.Load(),
		"progress":      a.percent.Load(),
		"peers":         wallet.ConnectedPeers(),
		"synced":        wallet.IsSynced(),
		"syncing":       wallet.IsSyncing(),
		"rescanning":    wallet.IsRescanning(),
	}, nil
}

func (s *Service) unwatch(id int) {
	if a := s.activity[id]; a != nil {
		a.wallet.RemoveSyncProgressListener(listenerID)
		a.wallet.RemoveTxAndBlockNotificationListener(listenerID)
		delete(s.activity, id)
	}
}

// A single remote job owns mutating access until its result is collected.
// Call stays available for progress, cancellation and orderly shutdown.
type operation struct {
	id     uint64
	cancel context.CancelFunc
	done   chan struct{}
	result any
	err    error
}

func (s *Service) start(run func(context.Context) (any, error)) (any, error) {
	s.sequence++
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	j := &operation{s.sequence, cancel, make(chan struct{}), nil, nil}
	s.job = j
	go func() { defer close(j.done); defer cancel(); j.result, j.err = run(ctx) }()
	return object{"operation": j.id}, nil
}
func (s *Service) shutdown() {
	if s.job != nil {
		s.job.cancel()
		<-s.job.done
		s.job = nil
	}
	for id := range s.activity {
		s.unwatch(id)
	}
	s.manager.RemoveAssetChange()
	s.manager.Shutdown()
	if s.dexCancel != nil {
		s.dexCancel()
	}
}
func (s *Service) feature(req request) (any, error) {
	var p featureParams
	if len(req.Params) > 0 && json.Unmarshal(req.Params, &p) != nil {
		return nil, errors.New("invalid parameters")
	}
	switch req.Method {
	case "dexOpen", "dexLogin", "dexInit", "dexWallet", "dexBook", "dexServer", "dexBondReview", "dexReview", "dexConfirm", "dexCancel", "dexSeed":
		return s.dexCall(req)
	case "exchangeHistory", "exchangeCreate", "exchangeQuote", "exchangeRefresh":
		return s.exchange(req)
	case "operation", "cancelOperation":
		j := s.job
		if j == nil || j.id != p.Operation {
			return nil, errors.New("unknown operation")
		}
		if req.Method == "cancelOperation" {
			j.cancel()
		}
		select {
		case <-j.done:
			s.job = nil
			return object{"done": true, "data": j.result}, j.err
		default:
			return object{"done": false}, nil
		}
	case "settings":
		return s.settings(), nil
	case "setPreference":
		result, err := s.setPreference(p)
		if err == nil && (p.Name == "privacy" || p.Name == "exchange") {
			s.rateRevision.Add(1)
		}
		return result, err
	case "rates":
		rates := object{}
		if s.manager.ExchangeRateFetchingEnabled() {
			for asset, market := range values.AssetExchangeMarketValue {
				if t := s.manager.RateSource.GetTicker(market, true); t != nil && t.LastTradePrice > 0 {
					rates[asset.String()] = t.LastTradePrice
				}
			}
		}
		return rates, nil
	case "walletActivity", "resumeSync", "startRescan", "cancelRescan", "unspent":
		wallet, err := s.getLoadedWallet(p.WalletID)
		if err != nil {
			return nil, err
		}
		switch req.Method {
		case "walletActivity":
			return s.watch(wallet)
		case "resumeSync":
			// A delayed lifecycle event must never undo the user's Stop action.
			if wallet.ReadBoolConfigValueForKey(w.AutoSyncConfigKey, false) && !wallet.IsConnectedToNetwork() && !wallet.IsRescanning() {
				if err := wallet.SpvSync(); err != nil {
					return nil, err
				}
			}
			return s.watch(wallet)
		case "startRescan":
			if !wallet.IsSynced() || wallet.IsRescanning() {
				return nil, errors.New("sync the wallet before rescanning")
			}
			return nil, wallet.RescanBlocks()
		case "cancelRescan":
			wallet.CancelRescan()
			return nil, nil
		default:
			if p.Account == nil {
				return nil, errors.New("account required")
			}
			outputs, err := wallet.UnspentOutputs(*p.Account)
			if err != nil {
				return nil, err
			}
			rows := []object{}
			for _, u := range outputs {
				if u.Spendable {
					rows = append(rows, object{"id": outpoint(u), "amount": u.Amount.String(), "confirmations": u.Confirmations})
				}
			}
			return object{"outputs": rows}, nil
		}
	case "staking", "mixer", "mixerSetup", "mixerStart", "mixerStop", "vspRefresh", "purchase", "autoBuyer", "stopBuyer", "governance", "governanceSync", "agendaVote", "treasuryVote", "proposalVote", "proposalDetails":
		return s.decred(req.Method, p)
	}
	return nil, fmt.Errorf("unknown method %q", req.Method)
}
func outpoint(u *w.UnspentOutput) string { return fmt.Sprintf("%s:%d:%d", u.TxID, u.Vout, u.Tree) }
