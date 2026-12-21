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
	overview := callForResult[walletOverview](t, service, "6", "walletOverview", `{
		"walletId":`+jsonNumber(created.ID)+`
	}`)
	if overview.ID != created.ID || overview.Name != created.Name || overview.Asset != "DCR" {
		t.Fatalf("unexpected wallet overview: %+v", overview)
	}
	if !overview.Opened || overview.Total == "" || overview.Spendable == "" {
		t.Fatalf("wallet overview is missing balance data: %+v", overview)
	}
	if !overview.BackupNeeded {
		t.Fatalf("new wallet should require a recovery phrase backup: %+v", overview)
	}
	invalid := decodeResponse(t, service.Call(`{"version":1,"id":"bad","method":"verifySeed","params":{"walletId":`+jsonNumber(created.ID)+`,"passphrase":"test-only wallet passphrase","seed":"wrong words"}}`))
	if invalid.Error == "" || strings.Contains(invalid.Error, passphrase) || strings.Contains(invalid.Error, "wrong words") {
		t.Fatal("invalid backup must fail without returning secrets")
	}
	verified := callForResult[map[string]bool](t, service, "verify", "verifySeed", `{"walletId":`+jsonNumber(created.ID)+`,"passphrase":"test-only wallet passphrase","seed":"`+seed+`"}`)
	if !verified["verified"] || callForResult[walletOverview](t, service, "after", "walletOverview", `{"walletId":`+jsonNumber(created.ID)+`}`).BackupNeeded {
		t.Fatal("verified backup still required")
	}
	autoSyncOff := callForResult[walletOverview](t, service, "19", "setWalletAutoSync", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"enabled":false
	}`)
	if autoSyncOff.AutoSync {
		t.Fatalf("auto-sync setting did not update: %+v", autoSyncOff)
	}
	wallet := service.manager.WalletWithID(created.ID)
	wallet.LockWallet()
	lockedOverview := callForResult[walletOverview](t, service, "13", "walletOverview", `{
		"walletId":`+jsonNumber(created.ID)+`
	}`)
	if !lockedOverview.Locked || lockedOverview.Total == "" {
		t.Fatalf("locked wallet overview is missing public balance data: %+v", lockedOverview)
	}
	unlocked := callForResult[walletOverview](t, service, "14", "unlockWallet", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"passphrase":"test-only wallet passphrase"
	}`)
	if !unlocked.Opened || unlocked.Locked || unlocked.Total == "" {
		t.Fatalf("wallet did not unlock correctly: %+v", unlocked)
	}
	accounts := callForResult[struct {
		Accounts []accountInfo `json:"accounts"`
	}](t, service, "15", "accounts", `{
		"walletId":`+jsonNumber(created.ID)+`
	}`)
	if len(accounts.Accounts) == 0 || accounts.Accounts[0].Name == "" {
		t.Fatalf("wallet accounts are missing: %+v", accounts)
	}
	accountDetails := callForResult[accountDetailsResult](t, service, "21", "accountDetails", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"accountNumber":0
	}`)
	if accountDetails.Name == "" || accountDetails.HDPath == "" || accountDetails.ExtendedPublicKey == "" {
		t.Fatalf("account details are incomplete: %+v", accountDetails)
	}
	address := callForResult[map[string]string](t, service, "16", "receiveAddress", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"accountNumber":0
	}`)
	if address["address"] == "" {
		t.Fatal("wallet receive address is empty")
	}
	// The offline test wallet has not run network address discovery.
	if err := service.manager.WalletWithID(created.ID).Internal().DCR.SyncLastReturnedAddress(t.Context(), 0, 0, 2); err != nil {
		t.Fatal(err)
	}
	msg := map[string]any{"walletId": created.ID, "address": address["address"], "message": "CryptoPower test message"}
	params := func() string {
		b, err := json.Marshal(msg)
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	if !callForResult[map[string]bool](t, service, "validate", "validateAddress", params())["owned"] {
		t.Fatal("wallet does not recognize its address")
	}
	msg["passphrase"] = passphrase
	signed := callForResult[map[string]string](t, service, "sign", "signMessage", params())
	delete(msg, "passphrase")
	msg["signature"] = signed["signature"]
	if !callForResult[map[string]bool](t, service, "check", "verifyMessage", params())["valid"] {
		t.Fatal("failed to verify signed message")
	}
	newAccount := callForResult[accountInfo](t, service, "17", "createAccount", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"name":"savings",
		"passphrase":"test-only wallet passphrase"
	}`)
	if newAccount.Name != "savings" || newAccount.Number == 0 {
		t.Fatalf("wallet account creation failed: %+v", newAccount)
	}
	renamed := callForResult[walletResult](t, service, "19", "renameWallet", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"name":"renamed-bridge-test-wallet"
	}`)
	if renamed.Name != "renamed-bridge-test-wallet" {
		t.Fatalf("wallet rename failed: %+v", renamed)
	}
	lockedOverview = callForResult[walletOverview](t, service, "18", "lockWallet", `{
		"walletId":`+jsonNumber(created.ID)+`
	}`)
	if !lockedOverview.Locked {
		t.Fatalf("wallet did not lock: %+v", lockedOverview)
	}

	transactions := callForResult[struct {
		Transactions []transactionInfo `json:"transactions"`
		HasMore      bool              `json:"hasMore"`
	}](t, service, "11", "transactions", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"offset":0,
		"limit":50
	}`)
	if transactions.Transactions == nil || transactions.HasMore {
		t.Fatalf("unexpected transaction page: %+v", transactions)
	}
	invalidPage := decodeResponse(t, service.Call(`{"version":1,"id":"12","method":"transactions","params":{
		"walletId":`+jsonNumber(created.ID)+`,
		"offset":0,
		"limit":101
	}}`))
	if invalidPage.Error == "" {
		t.Fatal("expected invalid transaction page size to be rejected")
	}

	if wallet == nil {
		t.Fatal("created wallet is not available")
	}
	xpub, err := wallet.GetExtendedPubKey(0)
	if err != nil {
		t.Fatalf("get account extended public key: %v", err)
	}
	watchOnly := callForResult[walletResult](t, service, "7", "importWatchOnly", `{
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

	closeResponse := callForResult[map[string]bool](t, service, "8", "close", `{}`)
	if !closeResponse["closed"] {
		t.Fatal("expected service to report closed")
	}
	if response := decodeResponse(t, service.Call(`{"version":1,"id":"9","method":"status","params":{}}`)); response.Error == "" {
		t.Fatal("expected closed service to reject further requests")
	}

	reopened, err := NewService(dataDir, "mainnet")
	if err != nil {
		t.Fatalf("reopen existing wallet data: %v", err)
	}
	defer reopened.Close()
	reopenedStatus := callForResult[struct {
		Wallets []walletInfo `json:"wallets"`
	}](t, reopened, "10", "status", `{}`)
	if len(reopenedStatus.Wallets) != 2 {
		t.Fatalf("wallet data did not survive service restart: %+v", reopenedStatus)
	}
	for range 2 {
		opened := callForResult[walletOverview](t, reopened, "browse", "openWallet", `{"walletId":`+jsonNumber(created.ID)+`}`)
		if !opened.Opened || !opened.Locked || opened.Total == "" || opened.Mixer != nil {
			t.Fatal("opening for browsing must leave the spending keys locked and no mixer active")
		}
	}
	reopenedWallet := callForResult[walletOverview](t, reopened, "20", "unlockWallet", `{
		"walletId":`+jsonNumber(created.ID)+`,
		"passphrase":"test-only wallet passphrase"
	}`)
	if !reopenedWallet.Opened || reopenedWallet.Locked || reopenedWallet.Name != renamed.Name {
		t.Fatalf("reopened wallet did not unlock correctly: %+v", reopenedWallet)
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
