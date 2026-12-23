package flutterbridge

import (
	"encoding/json"
	"testing"
)

func TestEVMIsolation(t *testing.T) {
	root := t.TempDir()
	open := func(profile string) *Service {
		s, err := NewService(root, profile)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(s.Close)
		return s
	}
	request := func(s *Service, method string, p object, wantErr bool) object {
		t.Helper()
		data, err := json.Marshal(object{"version": 1, "id": "test", "method": method, "params": p})
		if err != nil {
			t.Fatal(err)
		}
		var out struct {
			Result object
			Error  string
		}
		if json.Unmarshal([]byte(s.Call(string(data))), &out) != nil || (out.Error != "") != wantErr {
			t.Fatalf("unexpected response for %s", method)
		}
		return out.Result
	}
	s := open("testnet")
	pass := object{"passphrase": "test spending password"}
	s.startupLocked = true
	request(s, "evmStatus", nil, true)
	request(s, "evmWallets", nil, true)
	request(s, "evmCreate", pass, true)
	s.startupLocked = false
	status := request(s, "evmCreate", pass, false)
	if status["verified"] != false || status["address"] != nil || status["value"] != nil {
		t.Fatal("backup was skipped")
	}
	request(s, "evmBalance", object{"chainId": 97, "asset": "tBNB"}, true)
	request(s, "evmGetSeed", object{"passphrase": "bad"}, true)
	phrase := request(s, "evmGetSeed", pass, false)["value"]
	pass["seed"] = phrase
	if request(s, "evmVerifySeed", pass, false)["verified"] != true {
		t.Fatal("verification failed")
	}
	addr := request(s, "evmStatus", nil, false)["address"]
	if addr == nil {
		t.Fatal("missing address")
	}
	request(s, "evmReview", object{"chainId": 1}, true)
	s.manager.SetPrivacyMode(true)
	for _, method := range []string{"evmSpeedUp", "evmHistory", "evmInspectToken", "evmImportToken", "evmRemoveToken"} {
		request(s, method, object{"chainId": 97}, true)
	}
	request(s, "evmBalance", object{"chainId": 97, "asset": "tBNB"}, true)
	s.Close()
	s = open("testnet")
	if request(s, "evmStatus", nil, false)["address"] != addr {
		t.Fatal("account was lost on restart")
	}
	s.Close()
	s = open("simulation")
	if request(s, "evmStatus", nil, false)["exists"] != false {
		t.Fatal("network accounts not isolated")
	}
	if request(s, "evmRestore", pass, false)["address"] != addr {
		t.Fatal("recovery mismatch")
	}
	s.Close()
	s = open("mainnet")
	status = request(s, "evmStatus", nil, false)
	if status["exists"] != false || status["mainnet"] != true {
		t.Fatal("mainnet isolation")
	}
	request(s, "evmCreate", pass, true)
	request(s, "evmRestore", pass, true)
	request(s, "evmSend", object{"chainId": 1}, true)
	request(s, "evmWallets", nil, false)
	status = request(s, "evmCreate", object{"passphrase": "local-only test", "confirmMainnet": true}, false)
	if status["verified"] != false || status["address"] != nil {
		t.Fatal("mainnet backup bypassed")
	}
	request(s, "evmReview", object{"chainId": 1}, true)
}
