package flutterbridge

import (
	"context"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"

	"github.com/btcsuite/btclog"
	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/crypto-power/cryptopower/ui/values"
	"github.com/decred/slog"
)

func testDiagnostics(t *testing.T, base string, network utils.NetworkType) *diagnosticLogs {
	t.Helper()
	logs := newDiagnosticLogs(base, network)
	if logs.root == nil {
		t.Fatal("missing diagnostic directory")
	}
	logs.setLevel("trace")
	t.Cleanup(logs.close)
	return logs
}

func logPage(t *testing.T, file *diagnosticLog, cursor *uint64) (string, *uint64) {
	t.Helper()
	data, err := file.page(cursor)
	if err != nil {
		t.Fatal(err)
	}
	text := data["log"].(string)
	if len(text) > logPageBytes {
		t.Fatal("unbounded log page")
	}
	if n, ok := data["cursor"].(uint64); ok {
		return text, &n
	}
	return text, nil
}

func TestDiagnosticRotationAndPagination(t *testing.T) {
	dir := t.TempDir()
	d := testDiagnostics(t, dir, utils.Testnet)
	file := d.app
	if text, more := logPage(t, file, nil); text != "" || more != nil {
		t.Fatal("expected empty log")
	}
	add := func(i int) { file.add(slog.LevelInfo, fmt.Sprintf("item-%06d %s", i, strings.Repeat("x", 360))) }
	const records = 600
	for i := 0; i < records; i++ {
		add(i)
	}
	current, first := logPage(t, file, nil)
	if first == nil {
		t.Fatal("expected older entries")
	}
	firstSegment := file.segment
	for i := records; i < records+150; i++ {
		add(i)
	}
	if file.segment != firstSegment+1 {
		t.Fatal("test did not rotate file")
	}
	// Follow the original cursor after a concurrent append and rollover.
	all := current
	for cursor := first; cursor != nil; {
		var page string
		page, cursor = logPage(t, file, cursor)
		all = page + "\n" + all
	}
	lines := strings.Split(all, "\n")
	if len(lines) != records {
		t.Fatalf("read %d of %d records", len(lines), records)
	}
	for i, line := range lines {
		if !strings.Contains(line, fmt.Sprintf("item-%06d ", i)) {
			t.Fatalf("partial, missing or repeated item %d", i)
		}
	}
	for i := records + 150; i < 3500; i++ {
		add(i)
	}
	for _, bad := range []uint64{0, *first, math.MaxUint64, file.segment*cursorStride + 1, file.segment*cursorStride + logSegmentBytes + 1} {
		if _, err := file.page(&bad); err == nil {
			t.Fatalf("accepted invalid or expired cursor %d", bad)
		}
	}
	d.close()
	if _, err := file.page(nil); err == nil {
		t.Fatal("read after close")
	}
	root := filepath.Join(dir, "logs", string(utils.Testnet), "flutter")
	files, err := os.ReadDir(root)
	if err != nil || len(files) != 1+logRolls {
		t.Fatalf("rotated files: %d %v", len(files), err)
	}
	for _, f := range files {
		info, err := f.Info()
		if err != nil || info.Size() > logSegmentBytes || runtime.GOOS != "windows" && info.Mode().Perm()&0077 != 0 {
			t.Fatal("unsafe diagnostic file")
		}
	}
	reopened := testDiagnostics(t, dir, utils.Testnet)
	if text, _ := logPage(t, reopened.app, nil); !strings.Contains(text, "item-003499") {
		t.Fatal("latest data not retained")
	}
	main := testDiagnostics(t, dir, utils.Mainnet)
	if text, _ := logPage(t, main.app, nil); text != "" {
		t.Fatal("network logs leaked")
	}
}

type secretLogValue struct{}

func (secretLogValue) String() string { panic("private value was formatted") }

func TestDiagnosticSubsystemRouting(t *testing.T) {
	dir := t.TempDir()
	d := testDiagnostics(t, dir, utils.Testnet)
	d.register(true)
	defer d.register(false)
	d.setLevel("info")
	libwallet.SetLogLevels("info")
	defer libwallet.SetLogLevels("info")
	libwallet.Log("db closed successfully")
	dcr.Log("Fetch headers completed.")
	const sensitive = "secret-passphrase test-only seed xpub987654 btc-address"
	dcr.Log(sensitive)
	libwallet.LogT(sensitive, sensitive)
	btc := &subsystem[btclog.Level]{asset: utils.BTCWalletAsset, tag: "BTC"}
	btc.Infof("Synchronizing wallet (%s) with network...", sensitive)
	btc.Warnf("Unknown: %v", secretLogValue{})
	btc.Error(fmt.Errorf("untrusted input: %s", sensitive))
	btc.Debugf("DB.Save error: %v", sensitive)
	shared := &subsystem[slog.Level]{tag: "SHWL"}
	shared.Info("Creating Wallet")
	shared.Info("Created Wallet")
	shared.Infof("(%s) full network shutdown protocols completed.", sensitive)
	manager := &subsystem[slog.Level]{tag: "DLWL"}
	manager.Infof("Loaded %d wallets", int32(3))
	manager.Infof("loading properties of wallet=%v at location=%v", sensitive, "/private/home/wallet.db")
	rates := &subsystem[slog.Level]{tag: "EXT"}
	rates.Infof("fetching %s rate from %v", values.DCRUSDTMarket, values.BinanceExchange)
	rates.Infof("fetching %s rate from %v", values.LTCBTCMarket, values.KucoinExchange)
	rates.Infof("fetching %s rate from %v", values.Market(sensitive), values.Coinpaprika)
	rates.Infof("fetching %s rate from %v", values.BTCUSDTMarket, "https://private.example/secret")
	rates.Infof("fetching %s rate from %v", secretLogValue{}, secretLogValue{})
	rates.Infof("%s is chosen", secretLogValue{})
	rates.Errorf("%s: %s: %v", values.BinanceExchange, "Error fetching ticker", secretLogValue{})
	coin := &subsystem[slog.Level]{asset: utils.DCRWalletAsset, tag: "DCR"}
	coin.Info("The wallet has been temporarily unlocked")
	coin.Info("The wallet has been locked due to timeout.")
	coin.Info("Step 2 of 3 - discovering used addresses.")
	coin.Infof("Connected to %d peers on %s.", int32(2), "testnet3")
	coin.Infof("Connected to %d peers on %s.", int32(4), sensitive)
	coin.Infof("Discovering used addresses for %d account(s)", 3)
	coin.Infof("Account %d next child indexes: external:%d internal:%d", 843217, 843218, 843219)
	coin.Infof("Step 1 of 3 - fetching %d block headers.", int32(475))
	coin.Infof("Rescanning block range [%v, %v]...", int32(155000), uint32(155300))
	coin.Infof("Syncing %d%%, %s remaining, scanning %d of %d block headers.", int32(71), sensitive, int32(70), int32(90))
	coin.Infof("[%d] Indexing transactions start height: %d, end height: %d", 843217, int32(155000), int32(155300))
	coin.Infof("[%d] Transaction index finished at %d, %d transaction(s) indexed in total", 843217, int32(155300), 172)
	coin.Infof("[%d] New Transaction %s", 843217, sensitive)
	coin.Infof("Returning address (account=%v branch=%v child=%v)", secretLogValue{}, sensitive, 843217)
	coin.Infof("Step 1 of 3 - fetching %d block headers.", secretLogValue{})
	coin.Infof("Step 1 of 3 - fetching %d block headers.", uint32(math.MaxUint32))
	coin.Infof("Step 1 of 3 - fetching %d block headers.", -843217)
	coin.Infof("Step 1 of 3 - fetching %d block headers.", sensitive)
	coin.Infof("Step 1 of 3 - fetching %d block headers.", 843217, sensitive)
	coin.Infof("Step 1 of 3 - fetching %d block headers. "+sensitive, 843217)
	coin.Infof("Step 1 of 3 - fetching %d block headers.", utils.NetworkType(sensitive))
	coin.Info(secretLogValue{})
	btc.Infof("Current sync progress update is on block %v, target sync block is %v", int32(224000), int32(224520))
	btc.Infof("Rescanned through block %v (height %d)", secretLogValue{}, int32(224010))
	btc.Infof("Step 1 of 3 - fetching %d block headers.", 843217)
	app, _ := logPage(t, d.app, nil)
	decred, _ := logPage(t, d.wallets[utils.DCRWalletAsset], nil)
	bitcoin, _ := logPage(t, d.wallets[utils.BTCWalletAsset], nil)
	check := func(text string, messages ...string) {
		t.Helper()
		for _, message := range messages {
			if !strings.Contains(text, message) {
				t.Errorf("missing diagnostic message %q", message)
			}
		}
	}
	check(app, "[INF] DLWL: Database closed", "SHWL: Creating Wallet", "SHWL: Created Wallet",
		"DLWL: Loaded 3 wallets", "DLWL: Loading wallet properties",
		"EXT: fetching DCR-USDT rate from binance", "EXT: fetching LTC-BTC rate from kucoin",
		"[ERR] EXT: binance: Error fetching ticker")
	check(decred, "DCR: Fetch headers completed.", "DCR: The wallet has been temporarily unlocked", "DCR: The wallet has been locked due to timeout.",
		"DCR: Step 2 of 3 - discovering used addresses.", "DCR: Connected to 2 peers on testnet3.",
		"DCR: Discovering used addresses for 3 account(s)", "DCR: Step 1 of 3 - fetching 475 block headers.",
		"DCR: Rescanning block range [155000, 155300]...", "DCR: Syncing 71%, scanning 70 of 90 block headers.",
		"DCR: Indexing transactions start height: 155000, end height: 155300",
		"DCR: Transaction index finished at 155300, 172 transaction(s) indexed in total")
	check(bitcoin, "BTC: Synchronizing wallet with network", "BTC: Current sync progress update is on block 224000, target sync block is 224520",
		"BTC: Rescanned through block height 224010")
	if strings.Contains(bitcoin, "Database write failed") || strings.Contains(app, "DCR:") || strings.Contains(decred, "DLWL:") {
		t.Fatal("suppressed level or wrong subsystem")
	}
	for _, name := range []string{d.app.name, "btc.log", "dcr.log"} {
		data, err := d.root.ReadFile(name)
		if err != nil {
			t.Fatal("cannot read diagnostic log")
		}
		for _, withheld := range []string{"secret-", "xpub", "btc-address", "/private/", "private.example", "84321", "4294967295", "%!", "Unknown:", "details withheld", ".go:"} {
			if strings.Contains(string(data), withheld) {
				t.Fatal("unexpected private or unreviewed data in diagnostic file")
			}
		}
	}
	d.setLevel("debug")
	btc.Debugf("DB.Save error: %v", sensitive)
	if text, _ := logPage(t, d.wallets[utils.BTCWalletAsset], nil); !strings.Contains(text, "[DBG] BTC: Database write failed") {
		t.Fatal("new level not applied")
	}
	noisy := &subsystem[slog.Level]{tag: "DCR-S", floor: slog.LevelError}
	noisy.Warn("Rescan complete")
	if noisy.Level() != slog.LevelError {
		t.Fatal("expected capped level")
	}
	if text, _ := logPage(t, d.app, nil); text != app {
		t.Fatal("noisy source uncapped")
	}
	other := testDiagnostics(t, t.TempDir(), utils.Testnet)
	other.register(true)
	dcr.Log("Fetch headers completed.")
	other.register(false)
	if text, _ := logPage(t, d.wallets[utils.DCRWalletAsset], nil); text != decred {
		t.Fatal("captured ambiguous source")
	}
	if text, _ := logPage(t, other.wallets[utils.DCRWalletAsset], nil); text != "" {
		t.Fatal("leaked log between services")
	}
}

func TestDiagnosticRejectsUnsafeFiles(t *testing.T) {
	dir := t.TempDir()
	d := testDiagnostics(t, dir, utils.Testnet)
	target := filepath.Join(dir, "wallet.db")
	if err := os.WriteFile(target, []byte("private\n"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := d.root.Symlink(target, d.app.name); err != nil {
		t.Skip("symlink unavailable", err)
	}
	d.app.add(slog.LevelInfo, "Should not redirect")
	if _, err := d.app.page(nil); err == nil {
		t.Fatal("opened symlink for writing")
	}
	data, err := os.ReadFile(target)
	if err != nil || string(data) != "private\n" {
		t.Fatal("changed target")
	}
	file := d.wallets[utils.LTCWalletAsset]
	if err := d.root.Symlink(target, file.name); err != nil {
		t.Fatal(err)
	}
	if _, err := file.page(nil); err == nil {
		t.Fatal("read a symlink")
	}
	large := d.wallets[utils.DCRWalletAsset]
	if err := d.root.WriteFile(large.name, make([]byte, logSegmentBytes+1), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := large.page(nil); err == nil {
		t.Fatal("opened oversized file")
	}
	if err := os.Symlink(dir, filepath.Join(dir, "logs", string(utils.Mainnet))); err != nil {
		t.Fatal(err)
	}
	if root := diagnosticRoot(dir, utils.Mainnet); root != nil {
		root.Close()
		t.Fatal("followed symlinked log directory")
	}
}

func TestDiagnosticConcurrentClose(t *testing.T) {
	d := testDiagnostics(t, t.TempDir(), utils.Testnet)
	var wg sync.WaitGroup
	for range 8 {
		wg.Go(func() {
			for range 100 {
				d.app.add(slog.LevelInfo, "Concurrent diagnostic")
				_, _ = d.app.page(nil)
			}
		})
	}
	d.close()
	wg.Wait()
}

func TestLogReadsDuringOperation(t *testing.T) {
	s, err := NewService(t.TempDir(), "testnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	made := callForResult[walletResult](t, s, "1", "createWallet", `{"asset":"DCR","name":"test","passphrase":"test-only","seedWordCount":12}`)
	id := `{"walletId":` + jsonNumber(made.ID) + "}"
	s.logs.wallets[utils.DCRWalletAsset].event(slog.LevelInfo, "Sync started")
	_, _ = s.start(func(ctx context.Context) (any, error) { <-ctx.Done(); return nil, ctx.Err() })
	app := callForResult[object](t, s, "2", "applicationLog", "{}")
	wallet := callForResult[object](t, s, "3", "walletLog", id)
	if !strings.Contains(app["log"].(string), "[INF] CRPW: Wallet service started") ||
		!strings.Contains(wallet["log"].(string), "[INF] DCR: Sync started") || len(s.activity) != 0 {
		t.Fatal("logs should work without creating activity listeners during a job")
	}
	rejected(t, s, "walletLog", `{"walletId":-1}`)
	rejected(t, s, "deleteWallet", id)
	s.startupLocked = true
	rejected(t, s, "applicationLog", "{}")
	rejected(t, s, "walletLog", id)
}

func TestLogReadRecovery(t *testing.T) {
	d := testDiagnostics(t, t.TempDir(), utils.Testnet)
	f := d.app
	if err := d.root.WriteFile(f.name, []byte("Complete record\npartial"), 0600); err != nil {
		t.Fatal(err)
	}
	if got, _ := logPage(t, f, nil); got != "Complete record" {
		t.Fatalf("incomplete line exposed: %q", got)
	}
	f.add(slog.LevelInfo, "New record")
	if latest, cursor := logPage(t, f, nil); !strings.Contains(latest, "New record") || cursor == nil {
		t.Fatal("interrupted write hid old or new log")
	} else if earlier, _ := logPage(t, f, cursor); earlier != "Complete record" {
		t.Fatal("old entries not preserved")
	}
	if err := f.active.Close(); err != nil {
		t.Fatal(err)
	}
	f.add(slog.LevelInfo, "During write error")
	view, err := f.view(nil)
	if err != nil || view["sessionOnly"] != true || !strings.Contains(view["log"].(string), "During write error") {
		t.Fatal("no session fallback")
	}
	f.add(slog.LevelInfo, "Recovered")
	if got, _ := logPage(t, f, nil); !strings.Contains(got, "Recovered") {
		t.Fatal("single write failure disabled further reads")
	}
	if err := d.root.WriteFile(f.filename(1), make([]byte, logSegmentBytes+1), 0600); err != nil {
		t.Fatal(err)
	}
	if view, err := f.view(nil); err != nil || view["historyUnavailable"] != true || !strings.Contains(view["log"].(string), "Recovered") {
		t.Fatal("bad archive blocked latest page")
	}
}

func TestLogBetweenRotations(t *testing.T) {
	d := testDiagnostics(t, t.TempDir(), utils.Testnet)
	if err := d.root.WriteFile(d.app.filename(1), []byte("Previous\n"), 0600); err != nil {
		t.Fatal(err)
	}
	if got, _ := logPage(t, d.app, nil); got != "Previous" {
		t.Fatal("missing retained segment")
	}
}
