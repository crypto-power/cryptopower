package flutterbridge

import (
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
	app, _ := logPage(t, d.app, nil)
	decred, _ := logPage(t, d.wallets[utils.DCRWalletAsset], nil)
	bitcoin, _ := logPage(t, d.wallets[utils.BTCWalletAsset], nil)
	if !strings.Contains(app, "DLWL Database closed") || !strings.Contains(decred, "DCR Fetch headers completed") || !strings.Contains(bitcoin, "BTC Synchronizing wallet with network") {
		t.Fatalf("missing backend events %q %q %q", app, decred, bitcoin)
	}
	if strings.Contains(app+decred+bitcoin, "secret-") || strings.Contains(bitcoin, "Database write failed") || strings.Contains(app, "DCR") || strings.Contains(decred, "DLWL") {
		t.Fatal("private data, suppressed level or wrong subsystem")
	}
	for _, name := range []string{d.app.name, "btc.log", "dcr.log"} {
		data, err := d.root.ReadFile(name)
		if err != nil || strings.Contains(string(data), sensitive) {
			t.Fatal("private log file or redaction error")
		}
	}
	d.setLevel("debug")
	btc.Debugf("DB.Save error: %v", sensitive)
	if text, _ := logPage(t, d.wallets[utils.BTCWalletAsset], nil); !strings.Contains(text, "[DBG] BTC Database write failed") {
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
