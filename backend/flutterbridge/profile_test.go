package flutterbridge

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	"github.com/crypto-power/cryptopower/libwallet/assets/ltc"
)

func TestProfileRecovery(t *testing.T) {
	root := t.TempDir()
	open := func(dir string) *Service {
		s, err := NewService(dir, "simnet")
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	s := open(root)
	call := func(method string, in profileParams, fail bool) walletResult {
		raw, _ := json.Marshal(in)
		w, err := s.profileCall(request{Method: method, Params: raw})
		if (err != nil) != fail {
			t.Fatalf("%s error: %v", method, err)
		}
		return w
	}
	in := profileParams{Name: "one", Asset: "LTC", Passphrase: "test-only-password"}
	first := call("createProfile", in, false)
	w := s.manager.WalletWithID(first.ID)
	if w.(*ltc.Asset).Scope().Coin != 2 || ltc.GetScope().Coin != 0 {
		t.Fatal("wrong LTC scope")
	}
	phrase, err := w.DecryptSeed(in.Passphrase)
	if err != nil || len(strings.Fields(phrase)) != 24 {
		t.Fatal("invalid phrase")
	}
	in.WalletID = &first.ID
	in.Assets = []string{"BTC", "DCR", "EVM"}
	call("addProfileAssets", in, true)
	if ok, err := w.VerifySeedForWallet(phrase, in.Passphrase); !ok || err != nil {
		t.Fatal("verification failed")
	}
	call("addProfileAssets", in, false)
	call("addProfileAssets", in, true)
	keys := map[string]string{}
	check := func() {
		if len(s.manager.AllWallets()) != 3 {
			t.Fatal("wrong wallet count")
		}
		for _, member := range s.manager.AllWallets() {
			symbol := member.GetAssetType().String()
			key, err := member.GetExtendedPubKey(0)
			if err != nil || key == "" || !member.IsWalletBackedUp() {
				t.Fatalf("%s unavailable: %v", symbol, err)
			}
			if keys[symbol] != "" && keys[symbol] != key {
				t.Fatalf("%s identity changed", symbol)
			}
			keys[symbol] = key
			addr, verified, err := s.vault(member.WalletProfile().ID).Account()
			if err != nil || !verified || member.WalletProfile().ID == "" {
				t.Fatal("missing profile vault")
			}
			if keys["EVM"] != "" && keys["EVM"] != addr.Hex() {
				t.Fatal("EVM identity changed")
			}
			keys["EVM"] = addr.Hex()
		}
	}
	check()
	const rotated = "rotated-test-password"
	raw, _ := json.Marshal(object{"walletId": first.ID, "oldPassphrase": in.Passphrase, "newPassphrase": rotated})
	if err := s.changeWalletPassphrase(raw); err != nil {
		t.Fatal(err)
	}
	if _, err := w.DecryptSeed(in.Passphrase); err == nil {
		t.Fatal("previous password still unlocks phrase")
	}
	s.Close()
	s = open(root)
	if err := s.manager.OpenWallets(""); err != nil {
		t.Fatal(err)
	}
	check()
	for _, member := range s.manager.AllWallets() {
		pass := in.Passphrase
		if member.GetWalletID() == first.ID {
			pass = rotated
		}
		if got, err := member.DecryptSeed(pass); err != nil || got != phrase {
			t.Fatal("incorrect phrase after password change and restart")
		}
	}
	s.Close()
	s = open(t.TempDir())
	in.Passphrase = "different-password"
	in.Seed = "invalid"
	call("restoreProfile", in, true)
	if len(s.manager.AllWallets()) != 0 {
		t.Fatal("invalid phrase created wallets")
	}
	in.Seed = phrase
	call("restoreProfile", in, false)
	check()
}

func TestProfileIsolation(t *testing.T) {
	s, err := NewService(t.TempDir(), "mainnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	run := func(method string, p object, fail bool) object {
		t.Helper()
		data, _ := json.Marshal(object{"version": 1, "id": "profile-test", "method": method, "params": p})
		var out struct {
			Result any
			Error  string
		}
		if json.Unmarshal([]byte(s.Call(string(data))), &out) != nil || (out.Error != "") != fail {
			t.Fatalf("%s: %s", method, out.Error)
		}
		if fail {
			return nil
		}
		if method == "getSeed" {
			return object{"value": out.Result}
		}
		return out.Result.(object)
	}
	run("evmStatus", object{"profileId": "../"}, true)
	s.startupLocked = true
	run("profiles", nil, true)
	s.startupLocked = false
	var prev string
	for _, name := range []string{"alpha", "beta"} {
		pass := "test-only-password"
		first := run("createProfile", object{"name": name, "asset": "DCR", "passphrase": pass}, false)
		id := first["id"]
		p := object{"walletId": id, "passphrase": pass}
		phrase := run("getSeed", p, false)["value"]
		p["seed"] = phrase
		run("verifySeed", p, false)
		delete(p, "seed")
		p["assets"] = []string{"EVM"}
		run("addProfileAssets", p, true)
		p["confirmMainnet"] = true
		p["passphrase"] = "invalid-test-password"
		run("addProfileAssets", p, true)
		p["passphrase"] = pass
		run("addProfileAssets", p, false)
		w := s.manager.WalletWithID(int(id.(float64)))
		coin, err := w.Internal().DCR.CoinType(t.Context())
		if err != nil || coin != 42 {
			t.Fatal("unexpected DCR mainnet coin type")
		}
		profile := w.WalletProfile().ID
		status := run("evmStatus", object{"profileId": profile}, false)
		addr, _ := status["address"].(string)
		if addr == "" || addr == prev {
			t.Fatal("EVM accounts not isolated")
		}
		prev = addr
		if name == "alpha" {
			for _, token := range evm.Networks("mainnet")[0].Tokens {
				if token.Symbol == "USDC" {
					s.evmBalances.Store(profile+"/1/"+token.Contract, "20")
				}
			}
			s.evmBalances.Store(profile+"/1/ETH", "0")
			s.evmBalances.Store(profile+"/8453/ETH", "0.125")
			s.evmBalances.Store(profile+"/1/fake", "9000")
			before := s.networkBalances()
			if before["USDC"][0] != "20" || before["ETH"][0] != "0" {
				t.Fatal("incorrect token or native dashboard balance")
			}
			delete(p, "assets")
			p["evmAssets"] = []string{"8453"}
			run("addProfileAssets", p, false)
			after := s.networkBalances()
			if len(after["USDC"]) != 0 || len(after["ETH"]) != 1 || after["ETH"][0] != "0.125" {
				t.Fatal("hidden holdings counted")
			}
			scoped := run("evmWallets", object{"profileId": profile}, false)
			nets := scoped["networks"].([]any)
			if len(nets) != 1 || nets[0].(map[string]any)["chainId"] != float64(8453) || run("evmStatus", object{"profileId": profile}, false)["address"] != addr {
				t.Fatal("profile selection or address changed")
			}
		} else if len(status["networks"].([]any)) < 2 {
			t.Fatal("profile selection leaked")
		}
		if run("evmGetSeed", object{"profileId": profile, "passphrase": pass}, false)["value"] != phrase {
			t.Fatal("wrong vault")
		}
	}
	if len(run("profiles", nil, false)["profiles"].([]any)) != 2 || run("evmStatus", nil, false)["exists"] != false {
		t.Fatal("unexpected profile count or standalone vault")
	}
}
