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
	"github.com/decred/slog"
)

type object = map[string]any

var services = map[string]utils.HTTPAPIType{"Governance API(s)": utils.GovernanceHTTPAPI, "Exchange API": utils.ExchangeHTTPAPI, "VSP API": utils.VspAPI, "Fee Rates API": utils.FeeRateHTTPAPI, "Check for Update API": utils.UpdateAPI}

func (s *Service) settings() object {
	m := s.manager
	out := object{"logLevel": m.GetLogLevels(), "dexConfigured": m.DEXDBExists(), "privacy": m.IsPrivacyModeOn(), "notifications": m.IsTransactionNotificationsOn(), "dark": m.IsDarkModeOn(), "language": m.GetLanguagePreference(), "exchange": m.GetCurrencyConversionExchange(), "startup": m.IsStartupSecuritySet()}
	for name, k := range services {
		out[name] = m.IsHTTPAPIPrivacyModeOff(k)
	}
	return out
}

type featureParams struct {
	Cursor                                                      *uint64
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
	case "logLevel":
		switch p.Value {
		case utils.LogLevelTrace, utils.LogLevelDebug, utils.LogLevelInfo, utils.LogLevelWarn, utils.LogLevelError, utils.LogLevelCritical:
			m.SetLogLevels(p.Value)
			s.logs.setLevel(p.Value)
		default:
			return nil, errors.New("unknown log level")
		}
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
			if *p.Enabled {
				s.closeDEXBook()
			}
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

// BTC recovery advances in batches independently of the header tip.
// Only watch (serialized by the service) updates these timing samples.
type recoverySample struct {
	start, last     int32
	since, advanced time.Time
}

func (r *recoverySample) progress(current, target int32, now time.Time) syncReport {
	current = max(0, min(current, target))
	if r.since.IsZero() || current < r.last || now.Sub(r.advanced) > 90*time.Second {
		*r = recoverySample{start: current, last: current, since: now, advanced: now}
	}
	if current > r.last {
		r.last, r.advanced = current, now
	}
	report := syncReport{stage: "recovery", current: current, target: target, updated: now}
	if target <= 0 {
		return report
	}
	report.units = min(99999, int32(int64(current)*100000/int64(target)))
	// Estimate throughput only from blocks processed during this session.
	if elapsed := now.Sub(r.since); current > r.start && elapsed >= 15*time.Second {
		report.remaining = int64(elapsed.Seconds() * float64(target-current) / float64(current-r.start))
	}
	return report
}

type activity struct {
	recovery     recoverySample
	events       *diagnosticLog
	wallet       w.Asset
	revision     atomic.Uint64
	transactions atomic.Uint64
	syncReport   atomic.Pointer[syncReport]
}

// Store related fields in a single snapshot so an ETA never belongs to
// a different progress update. The iOS task uses 100,000 units per sync.
type syncReport struct {
	units, target int32
	stage         string
	current       int32
	remaining     int64
	updated       time.Time
}

func (a *activity) report(g *w.GeneralSyncProgress, headers *w.HeadersFetchProgressReport) {
	a.stageReport(g, headers, "headers", 0, 0)
}

func (a *activity) stageReport(g *w.GeneralSyncProgress, headers *w.HeadersFetchProgressReport, stage string, current, target int32) {
	if g == nil {
		return
	}
	r := &syncReport{stage: stage, current: current, target: target,
		units:     min(99, max(0, g.TotalSyncProgress)) * 1000,
		remaining: max(0, int64(g.TotalTimeRemaining/time.Second)),
		updated:   time.Now(),
	}
	if headers != nil {
		r.target = headers.TotalHeadersToFetch
		// The asset estimators clamp zero fetched headers to one to avoid
		// division by zero. Ignore that provisional percentage and ETA.
		if f := headers.SessionFraction; r.target > 0 && f > 0 && f <= 1 {
			r.units = min(99999, int32(f*100000))
		} else {
			r.units, r.remaining = 0, 0
		}
	}
	a.syncReport.Store(r)
}

func (a *activity) syncStatus(synced bool, peers int32) syncReport {
	if synced {
		return syncReport{units: 100000}
	}
	r := a.syncReport.Load()
	if r == nil {
		return syncReport{}
	}
	result := *r
	// Early throughput varies dramatically while peers connect. Keep the
	// sub-percent bar moving but wait for a stable sample before showing ETA.
	if result.units < 1000 || peers <= 0 || time.Since(r.updated) > 90*time.Second {
		result.remaining = 0
	}
	return result
}

const listenerID = "flutterbridge"

func (s *Service) watch(wallet w.Asset) (any, error) {
	id := wallet.GetWalletID()
	a := s.activity[id]
	if a == nil {
		a = &activity{wallet: wallet, events: s.logs.wallets[wallet.GetAssetType()]}
		changed := func() { a.revision.Add(1) }
		reset := func() { a.syncReport.Store(nil); changed() }
		err := wallet.AddSyncProgressListener(&w.SyncProgressListener{
			OnSyncStarted: func() {
				a.events.event(slog.LevelInfo, "Sync started")
				s.logs.app.add(slog.LevelInfo, "CRPW: Wallet sync started")
				reset()
			},
			OnSyncCompleted: func() {
				a.events.event(slog.LevelInfo, "Sync completed")
				s.logs.app.add(slog.LevelInfo, "CRPW: Wallet sync completed")
				reset()
			},
			OnSyncEndedWithError: func(error) {
				a.events.event(slog.LevelError, "Sync failed")
				s.logs.app.add(slog.LevelError, "CRPW: Wallet sync failed")
				reset()
			},
			OnSyncCanceled: func(bool) {
				a.events.event(slog.LevelInfo, "Sync canceled")
				s.logs.app.add(slog.LevelInfo, "CRPW: Wallet sync canceled")
				reset()
			},
			OnPeerConnectedOrDisconnected: a.recordPeerCount,
			OnCFiltersFetchProgress: func(r *w.CFiltersFetchProgressReport) {
				if r != nil {
					a.stageReport(r.GeneralSyncProgress, nil, "filters", r.CurrentCFilterHeight, r.TotalCFiltersToFetch)
				}
			},
			OnHeadersFetchProgress: func(r *w.HeadersFetchProgressReport) {
				if r != nil {
					a.report(r.GeneralSyncProgress, r)
				}
			},
			OnHeadersRescanProgress: func(r *w.HeadersRescanProgressReport) {
				if r != nil {
					a.stageReport(r.GeneralSyncProgress, nil, "rescan", r.CurrentRescanHeight, r.TotalHeadersToScan)
				}
			},
			OnAddressDiscoveryProgress: func(r *w.AddressDiscoveryProgressReport) {
				if r != nil {
					a.stageReport(r.GeneralSyncProgress, nil, "discovery", 0, 0)
				}
			},
		}, listenerID)
		if err != nil {
			return nil, err
		}
		// SPV peers can first reveal an incoming payment in a block, while
		// outgoing payments can be seen before confirmation. Notify once.
		notify := func(hash string) {
			if hash != "" && wallet.IsSynced() && !wallet.IsRescanning() &&
				s.manager.IsTransactionNotificationsOn() && s.alerts.publish(id, hash) {
				a.transactions.Add(1)
			}
			changed()
		}
		err = wallet.AddTxAndBlockNotificationListener(&w.TxAndBlockNotificationListener{
			OnTransaction: func(_ int, tx *w.Transaction) {
				if tx != nil {
					notify(tx.Hash)
				}
			},
			OnBlockAttached:        func(int, int32) { changed() },
			OnTransactionConfirmed: func(_ int, hash string, _ int32) { notify(hash) },
		}, listenerID)
		if err != nil {
			wallet.RemoveSyncProgressListener(listenerID)
			return nil, err
		}
		a.events.event(slog.LevelInfo, fmt.Sprintf("Monitoring %s wallet on %s", wallet.GetAssetType(), wallet.NetType()))
		a.recordPeerCount(wallet.ConnectedPeers())
		s.logs.app.add(slog.LevelDebug, "CRPW: Listening for wallet activity")
		s.activity[id] = a
	}
	// Whole percentages can stay at zero for minutes on a long initial
	// download. Give iOS the actual header counts for continued processing.
	var height int32
	var timestamp int64
	synced, peers := wallet.IsSynced(), wallet.ConnectedPeers()
	rescanning := wallet.IsRescanning()
	syncing := wallet.IsSyncing()
	report := a.syncStatus(synced && !rescanning, peers)
	if block := wallet.GetBestBlock(); block != nil {
		height, timestamp = block.Height, block.Timestamp
	}
	active, phase := mixerActivity(wallet)

	if wallet.GetAssetType() == utils.BTCWalletAsset && syncing && !synced &&
		height > 0 && height >= report.target && wallet.WalletOpened() && wallet.Internal().BTC != nil {
		scanned := wallet.Internal().BTC.Manager.SyncedTo().Height
		report = a.recovery.progress(scanned, height, time.Now())
		if peers == 0 {
			report.remaining = 0
		}
	} else {
		a.recovery = recoverySample{}
	}
	return object{
		"discoveryPasswordRequired": discoveryPasswordRequired(wallet),
		"mixerActive":               active,
		"mixerPhase":                phase,
		"syncHeight":                height, "blockTimestamp": timestamp, "syncStage": report.stage, "syncCurrent": report.current,
		"syncTarget":           report.target,
		"network":              s.manager.NetType(),
		"autoSync":             wallet.ReadBoolConfigValueForKey(w.AutoSyncConfigKey, false),
		"balanceRevision":      s.balanceRevision.Load(),
		"ratesRevision":        s.rateRevision.Load(),
		"proposalRevision":     s.proposalRevision.Load(),
		"walletId":             id,
		"revision":             a.revision.Load(),
		"transactionEvents":    a.transactions.Load(),
		"progress":             report.units / 1000,
		"syncProgressUnits":    report.units,
		"syncRemainingSeconds": report.remaining,
		"peers":                peers,
		"synced":               synced,
		"syncing":              syncing,
		"rescanning":           rescanning,
	}, nil
}

func (s *Service) unwatch(id int) {
	if a := s.activity[id]; a != nil {
		a.wallet.RemoveSyncProgressListener(listenerID)
		a.wallet.RemoveTxAndBlockNotificationListener(listenerID)
		delete(s.activity, id)
	}
}

// Only wallet mutations require exclusive access. Public requests may overlap.
// Call stays available for progress, cancellation and orderly shutdown.
type operation struct {
	id      uint64
	service string
	expires time.Time
	cancel  context.CancelFunc
	done    chan struct{}
	result  any
	err     error
}

func (s *Service) start(run func(context.Context) (any, error)) (any, error) {
	return s.launch("", run)
}

func (op *operation) finished() bool {
	select {
	case <-op.done:
		return true
	default:
		return false
	}
}

// An interrupted poll must not leave the service locked. Retain the result
// for a late poll without allowing a caller to reuse an operation ID.
func (s *Service) reapOperations() {
	for id, op := range s.operations {
		if op.finished() {
			if s.job == op {
				s.job = nil
			}
			if op.expires.IsZero() {
				op.expires = time.Now().Add(3 * time.Minute)
			}
			if time.Now().After(op.expires) {
				delete(s.operations, id)
			}
		}
	}
}

func (s *Service) launch(service string, run func(context.Context) (any, error)) (any, error) {
	if s.operations == nil {
		s.operations = make(map[uint64]*operation)
	}
	if service != "" {
		for _, op := range s.operations {
			if op.service == service && !op.finished() {
				return nil, errors.New("refresh already in progress")
			}
		}
	}
	s.sequence++
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	j := &operation{id: s.sequence, service: service, cancel: cancel, done: make(chan struct{})}
	s.operations[j.id] = j
	if service == "" {
		s.job = j
	}
	go func() { defer close(j.done); defer cancel(); j.result, j.err = run(ctx) }()
	return object{"operation": j.id}, nil
}
func (s *Service) shutdown() {
	defer func() {
		if s.logs != nil {
			s.logs.register(false)
			s.logs.close()
		}
	}()
	for _, op := range s.operations {
		op.cancel()
	}
	for _, op := range s.operations {
		<-op.done
	}
	s.operations = nil
	s.job = nil
	for id := range s.activity {
		s.unwatch(id)
	}
	s.alerts.set(nil)
	s.closeDEXBook()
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
	case "dexWatch", "dexDiscover", "dexBondOptionsReview", "dexOrders", "dexMax", "dexBookUpdates", "dexBookClose", "dexReset", "dexEstimate", "dexOpen", "dexLogin", "dexInit", "dexWallet", "dexBook", "dexServer", "dexBondReview", "dexReview", "dexConfirm", "dexCancel", "dexSeed":
		return s.dexCall(req)
	case "convertMax", "convertPreview", "convertCreate", "exchangeSync", "exchangeRate", "exchangeHistory", "exchangeCreate", "exchangeQuote", "exchangeRefresh":
		return s.exchange(req)
	case "operation", "cancelOperation":
		j := s.operations[p.Operation]
		if j == nil || j.id != p.Operation {
			return nil, errors.New("unknown operation")
		}
		if req.Method == "cancelOperation" {
			j.cancel()
		}
		select {
		case <-j.done:
			delete(s.operations, j.id)
			if s.job == j {
				s.job = nil
			}
			return object{"done": true, "data": j.result}, j.err
		default:
			return object{"done": false}, nil
		}
	case "bitcoinMixer", "bitcoinMixerSetup", "bitcoinMixerStart", "bitcoinMixerStop":
		return s.bitcoinMixerCall(req.Method, p)
	case "walletSettings", "setWalletPreference", "walletStats", "walletLog":
		return s.walletSettings(req.Method, p)
	case "applicationLog":
		return s.logs.app.view(p.Cursor)
	case "settings":
		return s.settings(), nil
	case "setPreference":
		result, err := s.setPreference(p)
		if err == nil && p.Enabled != nil {
			for _, op := range s.operations {
				if op.service != "" && ((p.Name == "privacy" && *p.Enabled) || (!*p.Enabled && p.Name == map[string]string{"governance": "Governance API(s)", "description": "Governance API(s)", "vsp": "VSP API", "fees": "Fee Rates API", "release": "Check for Update API"}[op.service])) {
					op.cancel()
				}
			}
		}
		if err != nil {
			s.logs.app.add(slog.LevelWarn, "CRPW: Preference change rejected")
		} else {
			s.logs.app.add(slog.LevelInfo, "CRPW: Application preferences updated")
		}
		if err == nil && p.Name == "Governance API(s)" {
			s.proposalRevision.Add(1)
		}
		if err == nil && (p.Name == "privacy" || p.Name == "exchange") {
			s.rateRevision.Add(1)
			if !s.manager.ExchangeRateFetchingEnabled() {
				for _, op := range s.operations {
					if op.service == "startup-balances" {
						op.cancel()
					}
				}
			}
		}
		return result, err
	case "feeRates", "checkUpdate":
		return s.publicAPI(req.Method, p)
	case "refreshMissingBalances":
		return s.refreshMissingBalances()
	case "dashboard":
		return s.dashboard(), nil
	case "refreshMarket":
		if !s.manager.ExchangeRateFetchingEnabled() {
			return nil, errors.New("exchange rates disabled")
		}
		return s.launch("market", func(ctx context.Context) (any, error) {
			if err := ctx.Err(); err != nil {
				return nil, err
			}
			before := s.manager.RateSource.LastUpdate()
			s.manager.RateSource.Refresh(true)
			if !s.manager.RateSource.LastUpdate().After(before) {
				return nil, errors.New("no new prices available")
			}
			return object{}, ctx.Err()
		})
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
			// Automatic retries must not start an incomplete restore with locked keys.
			// A delayed lifecycle event must never undo the user's Stop action.
			if wallet.ReadBoolConfigValueForKey(w.AutoSyncConfigKey, false) && !wallet.IsConnectedToNetwork() && !wallet.IsRescanning() && !discoveryPasswordRequired(wallet) {
				if err := wallet.SpvSync(); err != nil {
					return nil, err
				}
			}
			return s.watch(wallet)
		case "startRescan":
			if !wallet.IsSynced() || wallet.IsSyncing() || wallet.IsRescanning() {
				return nil, errors.New("sync the wallet before rescanning")
			}
			if _, err := s.watch(wallet); err != nil {
				return nil, err
			}
			a := s.activity[wallet.GetWalletID()]
			wallet.SetBlocksRescanProgressListener(a.rescanListener())
			a.syncReport.Store(nil)
			if err := wallet.RescanBlocks(); err != nil {
				return nil, err
			}
			a.events.event(slog.LevelInfo, "Requested blockchain rescan")
			s.logs.app.add(slog.LevelInfo, "CRPW: Wallet rescan requested")
			return nil, nil
		case "cancelRescan":
			wallet.CancelRescan()
			if a := s.activity[wallet.GetWalletID()]; a != nil {
				a.events.event(slog.LevelInfo, "Cancellation requested")
			}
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
	case "proposalDescription", "staking", "mixer", "mixerSetup", "mixerStart", "mixerStop", "vspRefresh", "purchase", "autoBuyer", "stopBuyer", "governance", "governanceSync", "agendaVote", "treasuryVote", "proposalVote", "proposalDetails":
		return s.decred(req.Method, p)
	}
	return nil, fmt.Errorf("unknown method %q", req.Method)
}
func outpoint(u *w.UnspentOutput) string { return fmt.Sprintf("%s:%d:%d", u.TxID, u.Vout, u.Tree) }
