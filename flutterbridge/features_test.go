package flutterbridge

import (
	"context"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/instantswap"
)

func rejected(t *testing.T, s *Service, method, params string) {
	t.Helper()
	res := decodeResponse(t, s.Call(`{"version":1,"id":"fail","method":"`+method+`","params":`+params+`}`))
	if res.Error == "" || len(res.Result) > 0 || strings.Contains(res.Error, "secret-value") {
		t.Fatalf("%s must fail without exposing data", method)
	}
}
func TestBitcoinMixerUnavailableOnPublicNetworks(t *testing.T) {
	for _, network := range []string{"mainnet", "testnet"} {
		t.Run(network, func(t *testing.T) {
			s, err := NewService(t.TempDir(), network)
			if err != nil {
				t.Fatal(err)
			}
			defer s.Close()
			created := callForResult[walletResult](t, s, "1", "createWallet", `{"asset":"BTC","name":"local","passphrase":"secret-value","seedWordCount":12}`)
			id := jsonNumber(created.ID)
			view := callForResult[object](t, s, "2", "walletOverview", `{"walletId":`+id+`}`)
			if view["bitcoinMixer"] == true || view["mixer"] != nil {
				t.Fatal("Bitcoin mixing exposed on a public network")
			}
			for _, method := range []string{"bitcoinMixer", "bitcoinMixerSetup", "bitcoinMixerStart", "bitcoinMixerStop"} {
				rejected(t, s, method, `{"walletId":`+id+`,"passphrase":"secret-value","enabled":true}`)
			}
		})
	}
}

func TestProtectedSession(t *testing.T) {
	root := t.TempDir()
	start := func() *Service {
		s, e := NewService(root, "testnet")
		if e != nil {
			t.Fatal(e)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := start()
	created := callForResult[walletResult](t, s, "1", "createWallet", `{"asset":"DCR","name":"disposable","passphrase":"test-only","seedWordCount":12}`)
	id := jsonNumber(created.ID)
	args := `{"walletId":` + id + `}`
	call(t, s, "2", "setPreference", `{"name":"dark","enabled":true}`)
	call(t, s, "3", "setPreference", `{"name":"privacy","enabled":true}`)
	rejected(t, s, "setPreference", `{"name":"Exchange API","enabled":true}`)
	rejected(t, s, "vspRefresh", args)
	rejected(t, s, "governanceSync", args)
	rejected(t, s, "dexOpen", "{}")
	rejected(t, s, "exchangeQuote", "{}")
	call(t, s, "4", "setPreference", `{"name":"startup","newPassphrase":"secret-value"}`)
	s.Close()
	s = start()
	locked := callForResult[object](t, s, "5", "status", "{}")
	if locked["startupLocked"] != true || len(locked["wallets"].([]any)) != 0 || locked["settings"] != nil {
		t.Fatal("protected status exposed data")
	}
	for _, method := range []string{"accounts", "openWallet", "unlockWallet", "getSeed", "settings", "walletOverview", "walletActivity", "dashboard", "refreshMarket", "setPreference", "createWallet", "openWallets"} {
		rejected(t, s, method, args)
	}
	call(t, s, "6", "openWallets", `{"passphrase":"secret-value"}`)
	prefs := callForResult[object](t, s, "7", "settings", "{}")
	if prefs["dark"] != true || prefs["privacy"] != true {
		t.Fatal("preferences not restored")
	}
	for _, method := range []string{"walletActivity", "walletActivity", "staking", "mixer", "governance", "accounts", "exchangeHistory", "rates", "dashboard"} {
		call(t, s, "read", method, args)
	}
	rejected(t, s, "mixerSetup", `{"walletId":`+id+`,"account":0,"other":0,"passphrase":"test-only"}`)
	rejected(t, s, "sendBroadcast", `{"walletId":`+id+`,"passphrase":"test-only"}`)
	rejected(t, s, "sendPrepare", `{"walletId":`+id+`,"accountNumber":0,"sendMax":true,"recipients":[{"amount":"1"}]}`)
	rejected(t, s, "sendPrepare", `{"walletId":`+id+`,"accountNumber":0,"inputs":["unavailable"]}`)
	rejected(t, s, "setPreference", `{"name":"startup","passphrase":"bad","newPassphrase":""}`)
	call(t, s, "8", "setPreference", `{"name":"startup","passphrase":"secret-value","newPassphrase":""}`)
	s.Close()
	if start().startupLocked {
		t.Fatal("startup password was not removed")
	}
}
func TestOperationCancellation(t *testing.T) {
	s := new(Service)
	_, _ = s.start(func(ctx context.Context) (any, error) { <-ctx.Done(); return nil, ctx.Err() })
	rejected(t, s, "deleteWallet", "{}")
	rejected(t, s, "operation", `{"operation":2}`)
	s.job.cancel()
	select {
	case <-s.job.done:
	case <-time.After(time.Second):
		t.Fatal("did not stop")
	}
	rejected(t, s, "operation", `{"operation":1}`)
	if s.job != nil {
		t.Fatal("worker not released")
	}
}
func TestOrderViewRedactsProviderSecrets(t *testing.T) {
	b, e := json.Marshal(orderView(&instantswap.Order{ExchangeServer: instantswap.ExchangeServer{Config: instantswap.ExchangeConfig{APIKey: "private-key", APISecret: "secret-value"}}}))
	if e != nil || strings.Contains(string(b), "private-key") || strings.Contains(string(b), "secret-value") {
		t.Fatal("provider credentials exposed")
	}
}

// Rejected confirmations must be consumed before any wallet is accessed.
func TestRejectChangedOrExpiredDraft(t *testing.T) {
	id, account := 1, int32(0)
	original := plan{WalletID: &id, AccountNumber: &account, Address: "original", Amount: "1", Inputs: []string{"coin"}, Recipients: []recipient{{Address: "second", Amount: "2"}}}
	for _, change := range []string{"recipient", "input", "account", "amount", "expired", "stale"} {
		t.Run(change, func(t *testing.T) {
			s := &Service{draft: &sendDraft{plan: original, id: 3, expires: time.Now().Add(time.Minute)}}
			p := struct {
				plan
				Draft      int
				Passphrase string
			}{original, 3, "test-only"}
			switch change {
			case "recipient":
				p.Recipients = []recipient{{Address: "other", Amount: "2"}}
			case "input":
				p.Inputs = []string{"different"}
			case "account":
				other := int32(1)
				p.AccountNumber = &other
			case "amount":
				p.Amount = "10"
			case "expired":
				s.draft.expires = time.Now().Add(-time.Minute)
			case "stale":
				p.Draft = 2
			}
			b, err := json.Marshal(p)
			if err != nil {
				t.Fatal(err)
			}
			if _, err := s.sendBroadcast(b); err == nil || s.draft != nil {
				t.Fatal("expected single-use review to be rejected")
			}
		})
	}
}
