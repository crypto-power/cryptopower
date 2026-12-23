//go:build btcmixing && simnet

package flutterbridge

import (
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/integration/rpctest"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

func TestBitcoinMixSimnet(t *testing.T) {
	testBitcoinMix(t, false)
}

func TestBitcoinMixCancelSimnet(t *testing.T) {
	testBitcoinMix(t, true)
}

func testBitcoinMix(t *testing.T, stopWhileWaiting bool) {
	binary := os.Getenv("CP_MIX_BTCD")
	if binary == "" {
		t.Skip("requires a local mixing-enabled btcd and csppsolver")
	}
	params := &chaincfg.SimNetParams
	node, err := rpctest.New(params, nil, []string{"--nodnsseed", "--noonion", "--txindex"}, binary)
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if err := node.TearDown(); err != nil {
			t.Errorf("stop local btcd: %v", err)
		}
	}()
	if err = node.SetUp(true, 220); err != nil {
		t.Fatal(err)
	}
	root := t.TempDir()
	s, err := NewService(root, "simulation")
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if s != nil {
			s.Close()
		}
	}()
	request := func(method string, p object) object {
		t.Helper()
		b, err := json.Marshal(p)
		if err != nil {
			t.Fatal(err)
		}
		return callForResult[object](t, s, "test", method, string(b))
	}
	const pass = "local disposable test"
	var ids []int
	participants := 2
	if stopWhileWaiting {
		participants = 1
	}
	for i := range participants {
		created := request("createWallet", object{"name": fmt.Sprintf("participant%d", i), "passphrase": pass, "asset": "BTC", "seedWordCount": 12})
		id := int(created["id"].(float64))
		ids = append(ids, id)
		s.manager.WalletWithID(id).SaveUserConfigValue(w.SpvPersistentPeerAddressesConfigKey, node.P2PAddress())
	}
	s.Close()
	s, err = NewService(root, "simulation")
	if err != nil {
		t.Fatal(err)
	}
	call(t, s, "open", "openWallets", "{}")
	wait := func(id int, cond func(object) bool) {
		t.Helper()
		var r object
		for range 240 {
			r = request("bitcoinMixer", object{"walletId": id})
			if cond(r) {
				return
			}
			time.Sleep(250 * time.Millisecond)
		}
		t.Fatalf("timeout waiting for wallet %d: %v", id, r)
	}
	var outputs []*wire.TxOut
	for _, id := range ids {
		t.Logf("syncing wallet %d", id)
		request("setWalletAutoSync", object{"walletId": id, "enabled": true})
		wait(id, func(r object) bool { return r["synced"] == true })
		addr := request("bitcoinMixerSetup", object{"walletId": id, "passphrase": pass})["address"].(string)
		a, err := btcutil.DecodeAddress(addr, params)
		if err != nil || !a.IsForNet(params) {
			t.Fatal("wrong network", err)
		}
		if _, ok := a.(*btcutil.AddressPubKeyHash); !ok {
			t.Fatal("not a legacy input")
		}
		script, err := txscript.PayToAddrScript(a)
		if err != nil {
			t.Fatal(err)
		}
		outputs = append(outputs, wire.NewTxOut(1100000, script))
	}
	mine := func(count uint32) {
		if _, err := node.Client.Generate(count); err != nil {
			t.Fatal(err)
		}
	}
	funding, err := node.SendOutputs(outputs, 10)
	if err != nil {
		t.Fatal(err)
	}
	mine(7)
	t.Log("funded mixer accounts")
	for _, id := range ids {
		wait(id, func(r object) bool { return r["unmixedBalance"] == "0.01100000 BTC" })
		rejected(t, s, "bitcoinMixerStart", fmt.Sprintf(`{"walletId":%d,"passphrase":%q}`, id, pass))
		rejected(t, s, "bitcoinMixerStart", fmt.Sprintf(`{"walletId":%d,"enabled":true,"passphrase":"secret-value"}`, id))
		p := object{"walletId": id, "passphrase": pass, "enabled": true}
		request("bitcoinMixerStart", p)
		summary, ok := request("walletOverview", object{"walletId": id})["mixer"].(map[string]any)
		if !ok || summary["phase"] != "Waiting for a block" {
			t.Fatal("missing mixer on overview")
		}
		request("bitcoinMixerStop", object{"walletId": id})
		if !s.manager.WalletWithID(id).IsLocked() {
			t.Fatal("wallet stayed unlocked")
		}
		request("bitcoinMixerStart", p)
	}
	mine(1)
	defer func() {
		for _, id := range ids {
			request("bitcoinMixerStop", object{"walletId": id})
		}
	}()
	if stopWhileWaiting {
		id := ids[0]
		wait(id, func(r object) bool { return r["phase"] == "Mixing · waiting for peers" })
		p := object{"walletId": id}
		request("bitcoinMixerStop", p)
		if !s.manager.WalletWithID(id).IsLocked() || request("walletActivity", p)["mixerActive"] != false || request("walletOverview", p)["mixer"] != nil {
			t.Fatal("stop did not clear active mixer and relock the wallet")
		}
		mine(1)
		if state := request("bitcoinMixer", p); state["active"] != false || state["unmixedBalance"] != "0.01100000 BTC" {
			t.Fatal("unexpected state after cancelling a pending round", state)
		}
		return
	}
	t.Log("waiting for a joint transaction")
	deadline := time.Now().Add(22 * time.Minute)
	var lastPhase any
	for time.Now().Before(deadline) {
		hashes, err := node.Client.GetRawMempool()
		if err != nil {
			t.Fatal(err)
		}
		for _, hash := range hashes {
			tx, err := node.Client.GetRawTransaction(hash)
			if err != nil {
				t.Fatal(err)
			}
			ins := tx.MsgTx().TxIn
			if len(ins) != 2 || ins[0].PreviousOutPoint.Hash != *funding || ins[1].PreviousOutPoint.Hash != *funding {
				continue
			}
			mine(2)
			for _, id := range ids {
				wait(id, func(r object) bool { return r["mixedBalance"] == "0.01048576 BTC" })
			}
			t.Log("both wallets received the mixed denomination")
			return
		}
		state := request("bitcoinMixer", object{"walletId": ids[0]})
		if state["phase"] != lastPhase {
			lastPhase = state["phase"]
			t.Logf("participant 1: %v", lastPhase)
		}
		if state["phase"] == "Round failed · retrying on the next block" {
			t.Fatal(state)
		}
		time.Sleep(time.Second)
	}
	t.Fatal("no joint spend")
}
