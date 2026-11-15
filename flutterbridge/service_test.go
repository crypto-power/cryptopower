package flutterbridge

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestNewServiceRejectsRelativeDataDirectory(t *testing.T) {
	_, err := NewService("relative/path", "mainnet")
	if err == nil {
		t.Fatal("expected relative data directory to be rejected")
	}
}

func TestNewServiceRejectsUnknownNetwork(t *testing.T) {
	_, err := NewService(filepath.Join(t.TempDir(), "wallets"), "unknown")
	if err == nil {
		t.Fatal("expected unsupported network to be rejected")
	}
}

func TestWalletLifecycleProtocol(t *testing.T) {
	dataDir := filepath.Join(t.TempDir(), "wallets")
	if err := os.MkdirAll(dataDir, 0o700); err != nil {
		t.Fatal(err)
	}
	service, err := NewService(dataDir, "mainnet")
	if err != nil {
		t.Fatalf("create service: %v", err)
	}
	t.Cleanup(service.Close)

	status := callForResult[struct {
		Network            string       `json:"network"`
		StartupSecuritySet bool         `json:"startupSecuritySet"`
		Wallets            []walletInfo `json:"wallets"`
	}](t, service, "1", "status", `{}`)
	if status.Network != "mainnet" || len(status.Wallets) != 0 {
		t.Fatalf("unexpected initial status: %+v", status)
	}

	const passphrase = "test-only wallet passphrase"
	created := callForResult[walletResult](t, service, "2", "createWallet", `{
		"asset":"DCR",
		"name":"bridge-test-wallet",
		"passphrase":"test-only wallet passphrase",
		"seedWordCount":12
	}`)
	if created.ID < 0 || created.Name != "bridge-test-wallet" || created.Asset != "DCR" {
		t.Fatalf("unexpected wallet result: %+v", created)
	}

	createdResponse := decodeResponse(t, service.Call(`{"version":1,"id":"3","method":"createWallet","params":{
		"asset":"BTC",
		"name":"bridge-test-wallet",
		"passphrase":"test-only wallet passphrase",
		"seedWordCount":12
	}}`))
	if createdResponse.Error == "" {
		t.Fatal("expected duplicate wallet name to be rejected")
	}
	if strings.Contains(createdResponse.Error, passphrase) {
		t.Fatal("wallet error leaked the passphrase")
	}

	seed := callForResult[string](t, service, "4", "getSeed", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"passphrase":"test-only wallet passphrase"
	}`)
	if count := len(strings.Fields(seed)); count != 12 {
		t.Fatalf("expected 12 seed words, got %d", count)
	}

	status = callForResult[struct {
		Network            string       `json:"network"`
		StartupSecuritySet bool         `json:"startupSecuritySet"`
		Wallets            []walletInfo `json:"wallets"`
	}](t, service, "5", "status", `{}`)
	if len(status.Wallets) != 1 || status.Wallets[0].Name != created.Name {
		t.Fatalf("created wallet missing from status: %+v", status)
	}

	wallet := service.manager.WalletWithID(created.ID)
	if wallet == nil {
		t.Fatal("created wallet is not available")
	}
	xpub, err := wallet.GetExtendedPubKey(0)
	if err != nil {
		t.Fatalf("get account extended public key: %v", err)
	}
	watchOnly := callForResult[walletResult](t, service, "6", "importWatchOnly", `{
		"asset":"DCR",
		"name":"bridge-test-watch-only",
		"extendedPublicKey":"`+xpub+`"
	}`)
	if watchOnly.ID < 0 || watchOnly.Name != "bridge-test-watch-only" {
		t.Fatalf("unexpected watch-only wallet result: %+v", watchOnly)
	}
	if imported := service.manager.WalletWithID(watchOnly.ID); imported == nil || !imported.IsWatchingOnlyWallet() {
		t.Fatal("imported wallet is not watch-only")
	}

	closeResponse := callForResult[map[string]bool](t, service, "7", "close", `{}`)
	if !closeResponse["closed"] {
		t.Fatal("expected service to report closed")
	}
	if response := decodeResponse(t, service.Call(`{"version":1,"id":"8","method":"status","params":{}}`)); response.Error == "" {
		t.Fatal("expected closed service to reject further requests")
	}

	reopened, err := NewService(dataDir, "mainnet")
	if err != nil {
		t.Fatalf("reopen existing wallet data: %v", err)
	}
	defer reopened.Close()
	reopenedStatus := callForResult[struct {
		Wallets []walletInfo `json:"wallets"`
	}](t, reopened, "9", "status", `{}`)
	if len(reopenedStatus.Wallets) != 2 {
		t.Fatalf("wallet data did not survive service restart: %+v", reopenedStatus)
	}
}

type callResponse struct {
	ID     string          `json:"id"`
	Result json.RawMessage `json:"result"`
	Error  string          `json:"error"`
}

func call(t *testing.T, service *Service, id, method, params string) callResponse {
	t.Helper()
	payload := `{"version":1,"id":"` + id + `","method":"` + method + `","params":` + params + `}`
	response := decodeResponse(t, service.Call(payload))
	if response.Error != "" {
		t.Fatalf("%s failed: %s", method, response.Error)
	}
	return response
}

func callForResult[T any](t *testing.T, service *Service, id, method, params string) T {
	t.Helper()
	response := call(t, service, id, method, params)
	var result T
	if err := json.Unmarshal(response.Result, &result); err != nil {
		t.Fatalf("decode %s result: %v", method, err)
	}
	return result
}

func decodeResponse(t *testing.T, payload string) callResponse {
	t.Helper()
	var response callResponse
	if err := json.Unmarshal([]byte(payload), &response); err != nil {
		t.Fatalf("decode bridge response: %v", err)
	}
	return response
}

func jsonNumber(value int) string {
	return strconv.Itoa(value)
}
