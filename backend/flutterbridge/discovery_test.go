package flutterbridge

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/tyler-smith/go-bip39"
)

func recoveryFixture(t *testing.T) string {
	t.Helper()
	entropy, err := bip39.NewEntropy(128)
	if err != nil {
		t.Fatal(err)
	}
	words, err := bip39.NewMnemonic(entropy)
	if err != nil {
		t.Fatal(err)
	}
	return words
}

func TestDiscoveryRequiresManualAuthorization(t *testing.T) {
	root := t.TempDir()
	open := func() *Service {
		s, err := NewService(root, "testnet")
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := open()
	const pass = "fixture-only"
	recovered, err := s.manager.RestoreDCRWallet("restore", recoveryFixture(t), pass, w.WordSeed12, w.PassphraseTypePass)
	if err != nil {
		t.Fatal("failed to restore disposable wallet")
	}
	a := recovered.(*dcr.Asset)
	id := a.GetWalletID()
	if !a.IsLocked() || a.ContainsDiscoveredAccounts() || !discoveryPasswordRequired(a) {
		t.Fatal("restored wallet must start locked and undiscovered")
	}
	// Invalid local configuration makes actual SPV startup fail before any
	// connection, even if a regression lets an automatic request through.
	const invalidPeer = "]"
	if peers, errs := w.ParseWalletPeers(invalidPeer, "19108"); len(peers) != 0 || len(errs) == 0 {
		t.Fatal("expected invalid test peer")
	}
	a.SetStringConfigValueForKey(w.SpvPersistentPeerAddressesConfigKey, invalidPeer)
	activity := func(method string) object {
		return callForResult[object](t, s, "watch", method, fmt.Sprintf("{\"walletId\":%d}", id))
	}
	if state := activity("walletActivity"); state["discoveryPasswordRequired"] != true || state["autoSync"] != false {
		t.Fatal("missing manual authorization state")
	}
	enable := func(password string) string {
		p, _ := json.Marshal(object{"walletId": id, "enabled": true, "passphrase": password})
		response := decodeResponse(t, s.Call(fmt.Sprintf("{\"version\":1,\"id\":\"manual\",\"method\":\"setWalletAutoSync\",\"params\":%s}", p)))
		if !a.IsLocked() || a.IsConnectedToNetwork() {
			t.Fatal("failed sync left the wallet unlocked or running")
		}
		return response.Error
	}
	if msg := enable(""); msg != "account_discovery_password_required" {
		t.Fatalf("wrong authorization signal: %s", msg)
	}
	if msg := enable("wrong-secret"); msg == "" || strings.Contains(msg, "wrong-secret") || strings.Contains(msg, utils.ErrInvalidPeers) {
		t.Fatal("wrong password was not rejected privately")
	}
	if msg := enable(pass); !strings.Contains(msg, utils.ErrInvalidPeers) {
		t.Fatalf("expected local startup error: %s", msg)
	}
	if a.ReadBoolConfigValueForKey(w.AutoSyncConfigKey, false) {
		t.Fatal("auto-sync changed after failure")
	}

	a.SaveUserConfigValue(w.AutoSyncConfigKey, true)
	s.Close()
	s = open()
	call(t, s, "open", "openWallets", "{}")
	a = s.manager.WalletWithID(id).(*dcr.Asset)
	for range 3 {
		state := activity("resumeSync")
		if state["autoSync"] != true || state["discoveryPasswordRequired"] != true || state["syncing"] != false || !a.IsLocked() {
			t.Fatal("background resume changed locked restore state")
		}
	}
	// An existing explicit unlock is not owned by this failed attempt.
	if err := a.UnlockWallet(pass); err != nil {
		t.Fatal(err)
	}
	if discoveryPasswordRequired(a) {
		t.Fatal("unexpected second authorization")
	}
	if err := startManualWalletSync(a, ""); err == nil || a.IsLocked() {
		t.Fatal("failed start disturbed existing unlock")
	}
	a.LockWallet()
	if err := a.MarkWalletAsDiscoveredAccounts(); err != nil {
		t.Fatal(err)
	}
	if activity("walletActivity")["discoveryPasswordRequired"] != false {
		t.Fatal("completed discovery still gated")
	}
	if msg := enable(""); !strings.Contains(msg, utils.ErrInvalidPeers) {
		t.Fatal("ordinary locked resume stopped before SPV startup")
	}
}

func TestDiscoveryExemptsNormalPublicAndWatchOnlyWallets(t *testing.T) {
	s, err := NewService(t.TempDir(), "testnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	const pass = "fixture-only"
	ordinary, err := s.manager.CreateNewDCRWallet("ordinary", pass, w.PassphraseTypePass, w.WordSeed12)
	if err != nil {
		t.Fatal(err)
	}
	if discoveryPasswordRequired(ordinary) {
		t.Fatal("new DCR wallet prompted")
	}
	pub, err := ordinary.GetExtendedPubKey(0)
	if err != nil {
		t.Fatal("test public account missing")
	}
	watch, err := s.manager.CreateNewDCRWatchOnlyWallet("watch", pub)
	if err != nil {
		t.Fatal("test watch-only wallet unavailable")
	}
	if !watch.IsWatchingOnlyWallet() || discoveryPasswordRequired(watch) {
		t.Fatal("watch-only wallet prompted")
	}
	for _, asset := range []string{"BTC", "LTC"} {
		raw, _ := json.Marshal(walletParams{Name: asset, Asset: asset, Seed: recoveryFixture(t), SeedWordCount: 12, Passphrase: pass})
		got, err := s.restoreWallet(raw)
		if err != nil {
			t.Fatalf("failed to restore test %s wallet", asset)
		}
		wallet := s.manager.WalletWithID(got.ID)
		if wallet.ContainsDiscoveredAccounts() || !wallet.IsLocked() || discoveryPasswordRequired(wallet) {
			t.Fatalf("locked %s recovery unexpectedly gated", asset)
		}
	}
}
