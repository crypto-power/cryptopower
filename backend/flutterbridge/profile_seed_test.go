package flutterbridge

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestIndependentProfile(t *testing.T) {
	root := t.TempDir()
	open := func(dir string) *Service {
		s, err := NewService(dir, "testnet")
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := open(root)
	call := func(method string, p object, fail bool) object {
		t.Helper()
		raw, _ := json.Marshal(object{"version": 1, "id": "profile", "method": method, "params": p})
		var reply struct {
			Result object
			Error  string
		}
		if json.Unmarshal([]byte(s.Call(string(raw))), &reply) != nil || (reply.Error != "") != fail {
			t.Fatalf("%s: %s", method, reply.Error)
		}
		return reply.Result
	}
	pass := "test-only-credential"
	old := call("createWallet", object{"name": "existing", "asset": "BTC", "passphrase": pass, "seedWordCount": 24}, false)
	id := call("createProfile", object{"name": "extra", "seedOnly": true, "passphrase": pass}, false)["id"]
	if id.(float64) >= 0 {
		t.Fatal("expected independent profile")
	}
	auth := object{"walletId": id, "passphrase": pass}
	rawAuth, _ := json.Marshal(auth)
	seed := callForResult[string](t, s, "read", "getSeed", string(rawAuth))
	if len(strings.Fields(seed)) != 24 {
		t.Fatal("wrong backup length")
	}
	enable := object{"walletId": id, "assets": []string{"TRX"}, "usdt": map[string]bool{"TRX": false}, "passphrase": pass}
	call("addProfileAssets", enable, true)
	call("verifySeed", object{"walletId": id, "seed": "wrong", "passphrase": pass}, true)
	call("verifySeed", object{"walletId": id, "seed": seed, "passphrase": pass}, false)
	call("addProfileAssets", enable, false)
	chain := object{"walletId": id, "chain": "TRX", "passphrase": pass}
	addr := call("chainAddress", chain, false)["address"]
	if addr == nil || addr == "" {
		t.Fatal("no receive address")
	}
	s.Close()
	s = open(root)
	status := call("status", object{}, false)
	wallets := status["wallets"].([]any)
	if len(wallets) != 1 || wallets[0].(map[string]any)["id"] != old["id"] {
		t.Fatal("standalone wallets changed")
	}
	networks := status["profileNetworks"].([]any)
	if len(networks) != 1 || networks[0].(map[string]any)["chain"] != "TRX" || networks[0].(map[string]any)["usdtEnabled"] != false {
		t.Fatal("wrong network selection")
	}
	profiles := call("profiles", object{}, false)["profiles"].([]any)
	row := profiles[0].(map[string]any)
	if len(profiles) != 1 || row["name"] != "extra" || len(row["assets"].([]any)) != 1 {
		t.Fatal("unexpected assets")
	}
	if call("chainAddress", chain, false)["address"] != addr {
		t.Fatal("address changed")
	}
	call("chainAddress", object{"walletId": id, "chain": "SOL"}, true)
	call("addProfileAssets", object{"walletId": id, "hideChains": []string{"BTC"}, "passphrase": pass}, true)
	call("addProfileAssets", object{"walletId": id, "hideChains": []string{"TRX"}, "passphrase": pass}, false)
	call("chainAddress", chain, true)
	call("addProfileAssets", enable, false)
	if call("chainAddress", chain, false)["address"] != addr {
		t.Fatal("address changed after enabling again")
	}
	call("chainAddress", object{"walletId": id, "chain": "TRX", "passphrase": "wrong password"}, true)
	call("addProfileAssets", object{"walletId": id, "assets": []string{"LTC", "EVM"}, "passphrase": pass}, false)
	if len(s.manager.AllWallets()) != 2 || len(call("profiles", object{}, false)["profiles"].([]any)) != 1 {
		t.Fatal("profile split")
	}
	s = open(t.TempDir())
	restored := call("restoreProfile", object{"name": "restored", "seedOnly": true, "passphrase": pass, "seed": seed}, false)["id"]
	enable["walletId"] = restored
	chain["walletId"] = restored
	call("addProfileAssets", enable, false)
	if len(s.manager.AllWallets()) != 0 || call("chainAddress", chain, false)["address"] != addr {
		t.Fatal("selective restore failed")
	}
}
