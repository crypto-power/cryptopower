package flutterbridge

import (
	"encoding/json"
	"os"
	"testing"
)

func TestProfileVaultDamageIsolation(t *testing.T) {
	root := t.TempDir()
	s, err := NewService(root, "simulation")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	callProfile := func(method string, p profileParams) (walletResult, error) {
		raw, _ := json.Marshal(p)
		return s.profileCall(request{Method: method, Params: raw})
	}
	var ids []string
	for _, name := range []string{"one", "two"} {
		p := profileParams{Name: name, Asset: "BTC", Passphrase: "test-only-password-" + name}
		r, err := callProfile("createProfile", p)
		if err != nil {
			t.Fatal(err)
		}
		w := s.manager.WalletWithID(r.ID)
		seed, err := w.DecryptSeed(p.Passphrase)
		if err != nil {
			t.Fatal("unlock failed")
		}
		if ok, err := w.VerifySeedForWallet(seed, p.Passphrase); err != nil || !ok {
			t.Fatal("cannot verify")
		}
		p.WalletID = &r.ID
		p.Assets = []string{"EVM"}
		if _, err := callProfile("addProfileAssets", p); err != nil {
			t.Fatal(err)
		}
		ids = append(ids, w.WalletProfile().ID)
	}
	if ids[0] == ids[1] {
		t.Fatal("reused id")
	}
	if _, err := s.vault(ids[1]).Seed("test-only-password-one"); err == nil {
		t.Fatal("wrong vault opened")
	}
	s.evmBalances.Store(ids[0]+"/31337/ETH", "7")
	s.evmBalances.Store(ids[1]+"/31337/ETH", "9")
	for i, id := range ids {
		raw, _ := json.Marshal(object{"profileId": id})
		resp, err := s.evmCall(request{Method: "evmWallets", Params: raw})
		if err != nil || resp.(object)["balances"].(object)["31337/ETH"] != []string{"7", "9"}[i] {
			t.Fatal("cache mismatch")
		}
	}
	if err := os.WriteFile(s.vault(ids[0]).File, []byte("{"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := s.vault(ids[1]).Seed("test-only-password-two"); err != nil {
		t.Fatal("healthy vault unavailable")
	}
	list, err := s.profiles()
	if err != nil {
		t.Fatal(err)
	}
	rows := list["profiles"].([]*profileInfo)
	if len(rows) != 2 {
		t.Fatal("missing native profile")
	}
	for _, row := range rows {
		if row.EVMUnavailable != (row.ID == ids[0]) || len(row.Assets) != 2 {
			t.Fatal("wrong vault state")
		}
		p := profileParams{WalletID: &row.WalletID, Passphrase: "test-only-password-" + row.Name, Assets: []string{"EVM"}}
		if _, err := callProfile("addProfileAssets", p); err == nil {
			t.Fatal("existing vault replaced")
		}
	}
	for _, brokenStandalone := range []bool{false, true} {
		if brokenStandalone {
			if err := os.WriteFile(s.vault("").File, []byte("{"), 0600); err != nil {
				t.Fatal(err)
			}
		}
		res, err := s.evmCall(request{Method: "evmWallets"})
		if err != nil {
			t.Fatal(err)
		}
		info := res.(object)
		profiles := info["profiles"].([]object)
		if info["unavailable"] != brokenStandalone || len(profiles) != 2 {
			t.Fatal("incorrect aggregate status")
		}
		for _, profile := range profiles {
			broken := profile["id"] == ids[0]
			raw, _ := json.Marshal(object{"profileId": profile["id"]})
			_, err := s.evmCall(request{Method: "evmWallets", Params: raw})
			if profile["unavailable"] != broken || (err != nil) != broken {
				t.Fatal("incorrect profile availability")
			}
		}
	}
}
