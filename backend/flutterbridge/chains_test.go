package flutterbridge

import (
	"encoding/json"
	"testing"
)

func TestProfileChains(t *testing.T) {
	for _, network := range []string{"mainnet", "testnet"} {
		t.Run(network, func(t *testing.T) { testProfileChains(t, network) })
	}
}
func testProfileChains(t *testing.T, network string) {
	root := t.TempDir()
	open := func(dir string) *Service {
		s, err := NewService(dir, network)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := open(root)
	call := func(method string, p object, fail bool) object {
		t.Helper()
		raw, _ := json.Marshal(object{"version": 1, "id": "networks", "method": method, "params": p})
		var reply struct {
			Result object
			Error  string
		}
		if json.Unmarshal([]byte(s.Call(string(raw))), &reply) != nil || (reply.Error != "") != fail {
			t.Fatalf("%s: %s", method, reply.Error)
		}
		return reply.Result
	}
	pass := "local-test-pass"
	id := call("createProfile", object{"name": "wallet", "asset": "BTC", "passphrase": pass}, false)["id"]
	w := s.manager.WalletWithID(int(id.(float64)))
	words, err := w.DecryptSeed(pass)
	if err != nil {
		t.Fatal(err)
	}
	p := object{"walletId": id, "assets": []string{"SOL", "TRX"}, "passphrase": pass, "confirmMainnet": network == "mainnet"}
	call("addProfileAssets", p, true)
	if ok, err := w.VerifySeedForWallet(words, pass); !ok || err != nil {
		t.Fatal("verification")
	}
	if network == "mainnet" {
		p["confirmMainnet"] = false
		call("addProfileAssets", p, true)
	}
	p["confirmMainnet"] = network == "mainnet"
	call("addProfileAssets", p, false)
	call("addProfileAssets", p, true)
	// A profile may enable native TRX without TRC-20 USDT. Updating only
	// the token from Wallets must leave SPL and both addresses unchanged.
	for _, on := range []bool{false, true} {
		call("addProfileAssets", object{
			"walletId": id, "usdt": object{"TRX": on},
			"passphrase": pass, "confirmMainnet": network == "mainnet",
		}, false)
		for _, item := range call("status", object{}, false)["profileNetworks"].([]any) {
			row := item.(object)
			if row["usdtEnabled"] != (row["chain"] == "SOL" || on) {
				t.Fatal("incorrect USDT visibility", row["chain"])
			}
		}
	}
	saved := map[string]string{}
	check := func() {
		t.Helper()
		rows := call("status", object{}, false)["profileNetworks"].([]any)
		if len(rows) != 2 {
			t.Fatal("missing networks")
		}
		for _, v := range rows {
			row := v.(object)
			if row["usdtEnabled"] != true {
				t.Fatal("lost USDT selection")
			}
			if row["network"] != network {
				t.Fatal("wrong network")
			}
			chain := row["chain"].(string)
			req := object{"chain": chain, "walletId": row["walletId"], "passphrase": "wrong"}
			cached := call("chainAddress", object{"chain": chain, "walletId": row["walletId"]}, false)["address"]
			call("chainAddress", req, true)
			req["passphrase"] = pass
			address := call("chainAddress", req, false)["address"].(string)
			if cached != address || address == "" || saved[chain] != "" && saved[chain] != address {
				t.Fatal("changed address", chain)
			}
			saved[chain] = address
		}
	}
	check()
	for chain := range saved {
		key := "profile/" + w.WalletProfile().ID + "/" + chain
		s.manager.SaveAppConfigValue(key+"/address", "")
		s.chainAddresses.Delete(key)
	}
	req := object{"chain": "TRX", "walletId": id}
	if call("chainAddress", req, false)["needsUnlock"] != true {
		t.Fatal("missing migration prompt")
	}
	req["passphrase"] = pass
	call("chainAddress", req, false)
	check()
	s.Close()
	s = open(root)
	if err := s.manager.OpenWallets(""); err != nil {
		t.Fatal(err)
	}
	check()
	s.Close()
	s = open(t.TempDir())
	pass = "different-spending-password"
	call("restoreProfile", object{"name": "restored", "seed": words, "passphrase": pass, "confirmMainnet": network == "mainnet"}, false)
	check()
}
