package flutterbridge

import (
	"errors"
	"fmt"
	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/decred/slog"
	"math"
	"net"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// Match the preference stored by Gio's address discovery dialog.
const gapLimitKey = "gap_limit_key"

var bridgeStarted = time.Now()

func (s *Service) walletSettings(method string, p featureParams) (any, error) {
	wallet, err := s.getLoadedWallet(p.WalletID)
	if err != nil {
		return nil, err
	}
	switch method {
	case "walletStats":
		return s.walletStats(wallet), nil
	case "walletLog":
		if _, err := s.watch(wallet); err != nil {
			return nil, err
		}
		return object{"log": s.activity[wallet.GetWalletID()].events.text()}, nil
	case "setWalletPreference":
		if err := s.changeWalletPreference(wallet, p); err != nil {
			return nil, err
		}
	}
	privacy := s.manager.IsPrivacyModeOn()
	peer := ""
	if !privacy {
		peer = wallet.ReadStringConfigValueForKey(w.SpvPersistentPeerAddressesConfigKey, "")
	}
	return object{
		"database":         s.manager.DBDriver(),
		"privacy":          privacy,
		"peer":             peer,
		"spendUnconfirmed": wallet.ReadBoolConfigValueForKey(w.SpendUnconfirmedConfigKey, false),
		"spendUnmixed":     wallet.ReadBoolConfigValueForKey(w.SpendUnmixedFundsKey, false),
		"gapLimit":         wallet.ReadStringConfigValueForKey(gapLimitKey, "20"),
		"canExportSeed":    !wallet.IsWatchingOnlyWallet() && wallet.IsWalletBackedUp() && wallet.HasWalletSeed(),
		"rescanning":       wallet.IsRescanning(),
	}, nil
}

func (s *Service) changeWalletPreference(wallet w.Asset, p featureParams) error {
	if p.Name == "peer" {
		if s.manager.IsPrivacyModeOn() {
			return errors.New("specific peers are disabled in privacy mode")
		}
		if p.Enabled == nil || wallet.IsRescanning() {
			return errors.New("cannot change network peers now")
		}
		peers := ""
		if *p.Enabled {
			var err error
			peers, err = validatePeers(p.Value)
			if err != nil {
				return err
			}
		}
		// SetSpecificPeer restarts DCR networking even if the user stopped sync.
		// Save only while offline. BTC/LTC must reload their chain service.
		if wallet.GetAssetType() == utils.DCRWalletAsset && !wallet.IsConnectedToNetwork() {
			wallet.SetStringConfigValueForKey(w.SpvPersistentPeerAddressesConfigKey, peers)
		} else if peers == "" {
			wallet.RemovePeers()
		} else {
			wallet.SetSpecificPeer(peers)
		}
		if wallet.ReadStringConfigValueForKey(w.SpvPersistentPeerAddressesConfigKey, "") != peers {
			return errors.New("could not save peers")
		}
		return nil
	}
	asset, ok := wallet.(*dcr.Asset)
	if !ok {
		return errors.New("this setting requires a Decred wallet")
	}
	if p.Name == "gapLimit" {
		if p.Count < 1 || p.Count > 1000 {
			return errors.New("enter a gap limit from 1 to 1000")
		}
		if wallet.IsRescanning() || !wallet.IsSynced() {
			return errors.New("wait for the wallet to sync before discovering addresses")
		}
		if err := asset.DiscoverUsage(uint32(p.Count)); err != nil {
			return err
		}
		wallet.SetStringConfigValueForKey(gapLimitKey, strconv.Itoa(int(p.Count)))
		return nil
	}
	if wallet.IsWatchingOnlyWallet() || p.Enabled == nil {
		return errors.New("spending preference unavailable")
	}
	var key string
	switch p.Name {
	case "spendUnconfirmed":
		key = w.SpendUnconfirmedConfigKey
	case "spendUnmixed":
		if *p.Enabled && p.Value != "I am aware of the risks" {
			return errors.New("confirm the risks of unmixed spending")
		}
		if !*p.Enabled && !asset.AccountMixerConfigIsSet() {
			return errors.New("set up account mixing before disabling unmixed spending")
		}
		key = w.SpendUnmixedFundsKey
	default:
		return errors.New("unknown wallet setting")
	}
	wallet.SetBoolConfigValueForKey(key, *p.Enabled)
	if wallet.ReadBoolConfigValueForKey(key, !*p.Enabled) != *p.Enabled {
		return errors.New("could not save spending preference")
	}
	if s.draft != nil && s.draft.plan.WalletID != nil && *s.draft.plan.WalletID == wallet.GetWalletID() {
		s.draft = nil
	}
	return nil
}

// Receiving and spending have different rules for a configured mixer.
func accountCanSpend(wallet w.Asset, account int32) bool {
	if account < 0 || account == math.MaxInt32 || wallet.IsWatchingOnlyWallet() {
		return false
	}
	return !wallet.ReadBoolConfigValueForKey(w.AccountMixerConfigSet, false) ||
		wallet.ReadBoolConfigValueForKey(w.SpendUnmixedFundsKey, false) ||
		account == wallet.ReadInt32ConfigValueForKey(w.AccountMixerMixedAccount, -1)
}

var hostLabel = regexp.MustCompile("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$")

// Validate locally. A settings dialog must not resolve unconfirmed hostnames.
func validatePeers(input string) (string, error) {
	invalid := errors.New("enter valid peer IP addresses or hostnames with optional ports, separated by semicolons")
	var peers []string
	seen := make(map[string]bool)
	for _, raw := range strings.Split(input, ";") {
		addr := strings.TrimSpace(raw)
		if addr == "" || seen[addr] {
			continue
		}
		host := addr
		if net.ParseIP(addr) == nil && strings.Contains(addr, ":") {
			h, port, err := net.SplitHostPort(addr)
			n, portErr := strconv.ParseUint(port, 10, 16)
			if err != nil || portErr != nil || n == 0 {
				return "", invalid
			}
			host = h
		}
		if net.ParseIP(host) == nil {
			if len(host) > 253 || strings.Trim(host, "0123456789.") == "" {
				return "", invalid
			}
			for _, label := range strings.Split(host, ".") {
				if !hostLabel.MatchString(label) {
					return "", invalid
				}
			}
		}
		seen[addr] = true
		peers = append(peers, addr)
	}
	if len(peers) == 0 {
		return "", invalid
	}
	return strings.Join(peers, ";"), nil
}

func (s *Service) walletStats(wallet w.Asset) object {
	stats := object{
		"network": s.manager.NetType().Display(), "peers": wallet.ConnectedPeers(),
		"uptime": int64(time.Since(bridgeStarted).Seconds()), "directory": wallet.DataDir(),
	}
	if block := wallet.GetBestBlock(); block != nil && block.Height >= 0 {
		stats["height"], stats["timestamp"] = block.Height, block.Timestamp
	}
	if n, err := s.manager.RootDirFileSizeInBytes(wallet.DataDir()); err == nil {
		stats["bytes"] = n
	}
	if n, err := wallet.CountTransactions(utils.TxFilterAll); err == nil {
		stats["transactions"] = n
	}
	if accounts, err := wallet.GetAccountsRaw(); err == nil {
		count := 0
		for _, a := range accounts.Accounts {
			if a.Number != math.MaxInt32 {
				count++
			}
		}
		stats["accounts"] = count
	}
	return stats
}

// The standalone Flutter bridge doesn't install Gio's global asset loggers.
// Keep a bounded per-wallet event log without transaction data or credentials.
type walletEvents struct {
	mu    sync.Mutex
	lines []string
}

func (l *walletEvents) add(message string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if len(l.lines) >= 200 {
		l.lines = l.lines[1:]
	}
	l.lines = append(l.lines, time.Now().Format("2006-01-02 15:04:05")+" "+message)
}

func (l *walletEvents) text() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return strings.Join(l.lines, "\n")
}

func (a *activity) rescanListener() *w.BlocksRescanProgressListener {
	return &w.BlocksRescanProgressListener{
		OnBlocksRescanStarted: func(int) {
			a.events.add("Rescan started")
			a.revision.Add(1)
		},
		OnBlocksRescanProgress: func(r *w.HeadersRescanProgressReport) {
			if r != nil {
				a.stageReport(r.GeneralSyncProgress, nil, "rescan", r.CurrentRescanHeight, r.TotalHeadersToScan)
			}
		},
		OnBlocksRescanEnded: func(_ int, err error) {
			if err != nil {
				a.events.add("Rescan failed")
			} else {
				a.events.add("Rescan ended")
			}
			a.syncReport.Store(nil)
			a.revision.Add(1)
		},
	}
}

func (a *activity) recordPeerCount(n int32) {
	a.events.add(fmt.Sprintf("Connected peers: %d", n))
	a.revision.Add(1)
}

// Keep the Flutter session log isolated per service. Only fixed event labels
// go here, never requests, wallet names, addresses or errors with user data.
type sessionLog struct {
	events   walletEvents
	minLevel atomic.Uint32
}

func (l *sessionLog) setLevel(level string) {
	v, ok := slog.LevelFromString(level)
	if !ok {
		v = slog.LevelInfo
	}
	l.minLevel.Store(uint32(v))
}

func (l *sessionLog) add(level slog.Level, event string) {
	if uint32(level) >= l.minLevel.Load() {
		l.events.add("[" + level.String() + "] " + event)
	}
}

func (s *Service) startSessionLog() {
	level := s.manager.GetLogLevels()
	libwallet.SetLogLevels(level)
	s.appLog.setLevel(level)
	s.appLog.add(slog.LevelInfo, "Wallet service started on "+s.manager.NetType().Display())
}

func (s *Service) rateUpdated() {
	s.appLog.add(slog.LevelTrace, "Exchange rates updated")
}
