package flutterbridge

import (
	"strings"
	"testing"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

func TestWalletPreferences(t *testing.T) {
	dir := t.TempDir()
	start := func() *Service {
		s, err := NewService(dir, "testnet")
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := start()
	made := callForResult[walletResult](t, s, "1", "createWallet", `{"asset":"DCR","name":"check","passphrase":"test-only","seedWordCount":12}`)
	id := jsonNumber(made.ID)
	args := `{"walletId":` + id + `}`
	set := func(param string) string { return `{"walletId":` + id + "," + param + "}" }
	read := func() object { return callForResult[object](t, s, "read", "walletSettings", args) }
	if data := read(); data["spendUnconfirmed"] != false || data["database"] == "" || data["peer"] != "" {
		t.Fatalf("unexpected preferences: %v", data)
	}
	for _, param := range []string{`"name":"peer","value":"bad peer","enabled":true`, `"name":"peer","value":"","enabled":true`, `"name":"gapLimit","count":1001`, `"name":"gapLimit","count":0`, `"name":"gapLimit","count":20`, `"name":"spendUnconfirmed"`, `"name":"spendUnmixed","enabled":true`, `"name":"spendUnmixed","enabled":false`, `"name":"unknown","enabled":true`} {
		rejected(t, s, "setWalletPreference", set(param))
	}
	rejected(t, s, "startRescan", args)
	rejected(t, s, "walletSettings", "{}")
	rejected(t, s, "walletLog", `{"walletId":-1}`)
	call(t, s, "on", "setWalletPreference", set(`"name":"spendUnconfirmed","enabled":true`))
	asset := s.manager.WalletWithID(made.ID)
	if asset.RequiredConfirmations() != 0 {
		t.Fatal("unconfirmed preference was not applied")
	}
	call(t, s, "on", "setWalletPreference", set(`"name":"spendUnmixed","enabled":true,"value":"I am aware of the risks"`))
	peers := set(`"name":"peer","enabled":true,"value":"127.0.0.1:19108; 127.0.0.1:19108"`)
	call(t, s, "peer", "setWalletPreference", peers)
	if asset.IsConnectedToNetwork() {
		t.Fatal("peer change reconnected offline wallet")
	}
	if data := callForResult[object](t, s, "stats", "walletStats", args); data["accounts"] != float64(1) || data["transactions"] != float64(0) || data["bytes"] == nil {
		t.Fatalf("unexpected stats: %v", data)
	}
	call(t, s, "watch", "walletActivity", args)
	log := callForResult[object](t, s, "log", "walletLog", args)["log"].(string)
	if strings.Contains(log, "test-only") || !strings.Contains(log, "Connected peers") {
		t.Fatal("missing or unsafe log")
	}
	s.Close()
	s = start()
	call(t, s, "open", "openWallets", `{}`)
	if data := read(); data["peer"] != "127.0.0.1:19108" || data["spendUnconfirmed"] != true {
		t.Fatalf("not persisted: %v", data)
	}
	call(t, s, "privacy", "setPreference", `{"name":"privacy","enabled":true}`)
	rejected(t, s, "setWalletPreference", peers)
	if read()["peer"] != "" {
		t.Fatal("peer exposed in privacy mode")
	}
	call(t, s, "privacy", "setPreference", `{"name":"privacy","enabled":false}`)
	call(t, s, "remove", "setWalletPreference", set(`"name":"peer","enabled":false`))
	if read()["peer"] != "" {
		t.Fatal("peer not removed")
	}
	asset = s.manager.WalletWithID(made.ID)
	asset.SetBoolConfigValueForKey(w.AccountMixerConfigSet, true)
	asset.SetInt32ConfigValueForKey(w.AccountMixerMixedAccount, 2)
	call(t, s, "off", "setWalletPreference", set(`"name":"spendUnmixed","enabled":false`))
	if accountCanSpend(asset, 0) || !accountCanSpend(asset, 2) {
		t.Fatal("mixed-only spending not enforced")
	}
}

func TestValidatePeers(t *testing.T) {
	for _, input := range []string{"", "foo:-1", "a:65536", "127.0.0.999", "https://example.org", "bad host", "user@host", "host:0", "::invalid", "a..b", "[::1]:"} {
		if _, err := validatePeers(input); err == nil {
			t.Errorf("invalid peer %q accepted", input)
		}
	}
	if got, err := validatePeers("localhost; 127.0.0.1; localhost;[::1]:19108 ; node.example.org; ::1"); err != nil || got != "localhost;127.0.0.1;[::1]:19108;node.example.org;::1" {
		t.Fatalf("got %q, %v", got, err)
	}
}

func TestManualRescanReport(t *testing.T) {
	var a activity
	listener := a.rescanListener()
	listener.OnBlocksRescanStarted(1)
	listener.OnBlocksRescanProgress(&w.HeadersRescanProgressReport{CurrentRescanHeight: 100, TotalHeadersToScan: 500, GeneralSyncProgress: &w.GeneralSyncProgress{TotalSyncProgress: 20}})
	if data := a.syncStatus(false, 1); data.units != 20000 || data.stage != "rescan" || data.current != 100 || data.target != 500 {
		t.Fatalf("incorrect rescan progress %+v", data)
	}
	listener.OnBlocksRescanEnded(1, nil)
	if a.syncReport.Load() != nil || a.revision.Load() != 2 {
		t.Fatal("stale rescan report")
	}
	for i := 0; i < 205; i++ {
		a.recordPeerCount(int32(i))
	}
	if a.revision.Load() != 207 {
		t.Fatal("missed peer change")
	}
}

func TestApplicationPreferencesAndLogs(t *testing.T) {
	dir := t.TempDir()
	open := func() *Service {
		s, err := NewService(dir, "testnet")
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := open()
	read := func() object { return callForResult[object](t, s, "prefs", "settings", "{}") }
	log := func() string { return callForResult[object](t, s, "events", "applicationLog", "{}")["log"].(string) }
	if read()["logLevel"] != "info" || !strings.Contains(log(), "Wallet service started") {
		t.Fatal("missing default log")
	}
	call(t, s, "notice", "setPreference", `{"name":"notifications","enabled":true}`)
	if read()["notifications"] != true {
		t.Fatal("notification setting not saved")
	}
	call(t, s, "privacy", "setPreference", `{"name":"privacy","enabled":true}`)
	if read()["notifications"] != true {
		t.Fatal("privacy override changed local preference")
	}
	rejected(t, s, "refreshMarket", "{}")
	rejected(t, s, "dexOpen", "{}")
	rejected(t, s, "setPreference", `{"name":"logLevel","value":"secret-value"}`)
	if strings.Contains(log(), "secret-value") || !strings.Contains(log(), "Preference change rejected") {
		t.Fatal("unsafe event log")
	}
	call(t, s, "level", "setPreference", `{"name":"logLevel","value":"error"}`)
	before := log()
	call(t, s, "privacy", "setPreference", `{"name":"privacy","enabled":false}`)
	if log() != before || read()["notifications"] != true {
		t.Fatal("log level or local settings ignored")
	}
	s.Close()
	s = open()
	if read()["logLevel"] != "error" || read()["notifications"] != true || !strings.Contains(log(), before) {
		t.Fatal("persisted log or preferences incorrect after restart")
	}
	call(t, s, "level", "setPreference", `{"name":"logLevel","value":"debug"}`)
	if !strings.Contains(log(), "Application preferences updated") {
		t.Fatal("log level not updated")
	}
	call(t, s, "startup", "setPreference", `{"name":"startup","newPassphrase":"secret-value"}`)
	if strings.Contains(log(), "secret-value") {
		t.Fatal("sensitive configuration leaked")
	}
	s.Close()
	s = open()
	rejected(t, s, "applicationLog", "{}")
}
