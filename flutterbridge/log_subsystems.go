package flutterbridge

import (
	"fmt"
	"path/filepath"
	"runtime"
	"sync"
	"sync/atomic"

	"decred.org/dcrwallet/v5/p2p"
	"decred.org/dcrwallet/v5/spv"
	"decred.org/dcrwallet/v5/ticketbuyer"
	dcrwallet "decred.org/dcrwallet/v5/wallet"
	"decred.org/dcrwallet/v5/wallet/udb"
	"github.com/btcsuite/btclog"
	btcchain "github.com/btcsuite/btcwallet/chain"
	btcwallet "github.com/btcsuite/btcwallet/wallet"
	btctx "github.com/btcsuite/btcwallet/wtxmgr"
	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/btc"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	"github.com/crypto-power/cryptopower/libwallet/assets/ltc"
	"github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/ext"
	"github.com/crypto-power/cryptopower/libwallet/instantswap"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	ltcchain "github.com/dcrlabs/ltcwallet/chain"
	ltcwallet "github.com/dcrlabs/ltcwallet/spv"
	ltctx "github.com/dcrlabs/ltcwallet/wtxmgr"
	"github.com/decred/dcrd/addrmgr/v2"
	"github.com/decred/dcrd/connmgr/v3"
	"github.com/decred/slog"
	"github.com/lightninglabs/neutrino"
)

// These upstream logger hooks are process-global. Install them only once,
// before workers start. Discard unattributable messages during overlapping
// service lifetimes rather than mixing independent wallet directories.
var activeDiagnostics atomic.Pointer[diagnosticLogs]
var diagnosticServices = struct {
	sync.Mutex
	open map[*diagnosticLogs]bool
}{open: make(map[*diagnosticLogs]bool)}

func (d *diagnosticLogs) register(open bool) {
	diagnosticServices.Lock()
	defer diagnosticServices.Unlock()
	if open {
		diagnosticServices.open[d] = true
	} else {
		delete(diagnosticServices.open, d)
	}
	var selected *diagnosticLogs
	if len(diagnosticServices.open) == 1 {
		for selected = range diagnosticServices.open {
		}
	}
	activeDiagnostics.Store(selected)
}

// slog and btclog expose the same methods but distinct uint32 level types.
type subsystem[L ~uint32] struct {
	tag     string
	asset   utils.AssetType
	floor   slog.Level
	minimum atomic.Uint32
}

func (l *subsystem[L]) Level() L {
	d := activeDiagnostics.Load()
	if d == nil {
		return L(slog.LevelOff)
	}
	return L(max(d.minimum.Load(), l.minimum.Load(), uint32(l.floor)))
}
func (l *subsystem[L]) SetLevel(level L) { l.minimum.Store(uint32(level)) }

// Never format a caller's arguments. Errors, unformatted messages and even
// format strings may carry a wallet name, a seed, a URL or transaction data.
// Keep a reviewed description for known events, and only the source location
// for other messages so they are still traceable in the corresponding build.
var diagnosticMessages = map[string]string{
	"Shutting down libwallet":                                                   "Shutting down libwallet",
	"db closed successfully":                                                    "Database closed",
	"Shutting down log rotator":                                                 "Shutting down log rotator",
	"Shutdown log rotator successfully":                                         "Log rotator stopped",
	"DB.Save error: %v":                                                         "Database write failed",
	"closing upstream db failed: %v":                                            "Database close failed",
	"Canceling sync. May take a while for sync to fully cancel.":                "Canceling sync",
	"Cancelling sync. May take a while for sync to fully cancel.":               "Canceling sync",
	"Sync fully cancelled.":                                                     "Sync canceled",
	"Stopping (%s) wallet and its neutrino interface":                           "Stopping wallet and Neutrino",
	"Synchronizing wallet (%s) with network...":                                 "Synchronizing wallet with network",
	"(%v) SPV wallet closed":                                                    "SPV wallet closed",
	"Current sync progress update is on block %v, target sync block is %v":      "Sync progress updated",
	"Connected to %d peer on %s.":                                               "Peer connected",
	"Connected to %d peers on %s.":                                              "Peers connected",
	"Step 1 of 3 - fetching fetchCFiltersStarted.":                              "Fetching compact filters",
	"Step 1 of 3 - fetching %d block headers.":                                  "Fetching block headers",
	"Fetch headers completed.":                                                  "Fetch headers completed",
	"Step 2 of 3 - discovering used addresses.":                                 "Discovering used addresses",
	"Address discovery complete.":                                               "Address discovery complete",
	"Step 3 of 3 - Scanning block headers.":                                     "Scanning block headers",
	"Syncing %d%%, %s remaining, discovering used addresses.":                   "Address discovery in progress",
	"Syncing %d%%, %s remaining, scanning %d of %d block headers.":              "Scanning block headers",
	"rescan job failed: %v":                                                     "Rescan failed",
	"Rescan complete":                                                           "Rescan complete",
	"Rescan canceled.":                                                          "Rescan canceled",
	"Rescan canceled through context":                                           "Rescan canceled",
	"[%d] Indexing transactions start height: %d, end height: %d":               "Indexing transactions",
	"[%d] Transaction index finished at %d, %d transaction(s) indexed in total": "Transaction index complete",
	"[%d] New Transaction %s":                                                   "New transaction",
	"Running account mixer":                                                     "Running account mixer",
	"[%d] Stopping cspp mixer":                                                  "Stopping mixer",
	"Consensus agenda sync: stopped":                                            "Agenda sync stopped",
	"Consensus Agenda sync: started":                                            "Agenda sync started",
	"Consensus Agenda sync: update complete":                                    "Agenda sync complete",
	"Returning address (account=%v branch=%v child=%v)":                         "Returning wallet address",
}

func (l *subsystem[L]) emit(level slog.Level, template string) {
	d := activeDiagnostics.Load()
	if d == nil || level < l.floor || uint32(level) < l.minimum.Load() || uint32(level) < d.minimum.Load() {
		return
	}
	dest := d.app
	if l.asset != "" {
		dest = d.wallets[l.asset]
	}
	message := diagnosticMessages[template]
	if message == "" {
		_, file, line, _ := runtime.Caller(2)
		message = fmt.Sprintf("%s:%d (details withheld)", filepath.Base(file), line)
	}
	dest.add(level, l.tag+" "+message)
}

func firstString(args []any) string {
	if len(args) == 0 {
		return ""
	}
	s, _ := args[0].(string)
	return s
}
func (l *subsystem[L]) Tracef(s string, _ ...any)    { l.emit(slog.LevelTrace, s) }
func (l *subsystem[L]) Debugf(s string, _ ...any)    { l.emit(slog.LevelDebug, s) }
func (l *subsystem[L]) Infof(s string, _ ...any)     { l.emit(slog.LevelInfo, s) }
func (l *subsystem[L]) Warnf(s string, _ ...any)     { l.emit(slog.LevelWarn, s) }
func (l *subsystem[L]) Errorf(s string, _ ...any)    { l.emit(slog.LevelError, s) }
func (l *subsystem[L]) Criticalf(s string, _ ...any) { l.emit(slog.LevelCritical, s) }
func (l *subsystem[L]) Trace(v ...any)               { l.emit(slog.LevelTrace, firstString(v)) }
func (l *subsystem[L]) Debug(v ...any)               { l.emit(slog.LevelDebug, firstString(v)) }
func (l *subsystem[L]) Info(v ...any)                { l.emit(slog.LevelInfo, firstString(v)) }
func (l *subsystem[L]) Warn(v ...any)                { l.emit(slog.LevelWarn, firstString(v)) }
func (l *subsystem[L]) Error(v ...any)               { l.emit(slog.LevelError, firstString(v)) }
func (l *subsystem[L]) Critical(v ...any)            { l.emit(slog.LevelCritical, firstString(v)) }

func init() {
	app := func(tag string) slog.Logger { return &subsystem[slog.Level]{tag: tag} }
	dcrLog := func(tag string) slog.Logger { return &subsystem[slog.Level]{tag: tag, asset: utils.DCRWalletAsset} }
	btcLog := &subsystem[btclog.Level]{tag: "BTC", asset: utils.BTCWalletAsset}
	ltcLog := &subsystem[btclog.Level]{tag: "LTC", asset: utils.LTCWalletAsset}
	wallet.UseLogger(app("SHWL"))
	libwallet.UseSubsystemLoggers(app("DLWL"), app("VSPC"), app("POLT"))
	ext.UseLogger(app("EXT"))
	instantswap.UseLogger(app("SWAP"))
	dcr.UseLogger(dcrLog("DCR"))
	dcrwallet.UseLogger(dcrLog("DCR"))
	addrmgr.UseLogger(dcrLog("AMGR"))
	connmgr.UseLogger(dcrLog("CMGR"))
	p2p.UseLogger(dcrLog("SYNC"))
	ticketbuyer.UseLogger(dcrLog("TKBY"))
	udb.UseLogger(dcrLog("WLLT"))
	btc.UseLogger(btcLog)
	btcchain.UseLogger(btcLog)
	btcwallet.UseLogger(btcLog)
	btctx.UseLogger(btcLog)
	ltc.UseLogger(ltcLog)
	ltcchain.UseLogger(ltcLog)
	ltcwallet.UseLogger(ltcLog)
	ltctx.UseLogger(ltcLog)
	// The same high-volume subsystems are capped at error in Gio.
	spv.UseLogger(&subsystem[slog.Level]{tag: "DCR-S", asset: utils.DCRWalletAsset, floor: slog.LevelError})
	neutrino.UseLogger(&subsystem[btclog.Level]{tag: "B-NTR", asset: utils.BTCWalletAsset, floor: slog.LevelError})
}
