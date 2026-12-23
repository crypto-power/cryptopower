//go:build simnet

package flutterbridge

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/ltcsuite/ltcd/chaincfg"
	"github.com/ltcsuite/ltcd/chaincfg/chainhash"
	"github.com/ltcsuite/ltcd/integration/rpctest"
	"github.com/ltcsuite/ltcd/ltcutil"
	"github.com/ltcsuite/ltcd/txscript"
	"github.com/ltcsuite/ltcd/wire"
)

// TestFundedLitecoinSimnet spends only newly mined simnet outputs between a
// temporary wallet and the loopback mining harness. No public peer is needed.
func TestFundedLitecoinSimnet(t *testing.T) {
	binary := os.Getenv("CP_SIMNET_LTCD")
	if binary == "" {
		t.Skip("set CP_SIMNET_LTCD to a local ltcd executable")
	}
	params := &chaincfg.SimNetParams
	node, err := rpctest.New(params, nil, []string{"--nodnsseed", "--noonion", "--txindex"}, binary)
	if err != nil {
		t.Fatal(err)
	}
	defer node.TearDown()
	// Mine past simnet SegWit activation before creating the funding output.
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
		return callForResult[object](t, s, "sim", method, string(b))
	}
	const pass = "temporary simnet test"
	created := request("createWallet", object{"name": "simnet", "passphrase": pass, "asset": "LTC", "seedWordCount": 12})
	id := int(created["id"].(float64))
	s.manager.WalletWithID(id).SaveUserConfigValue(w.SpvPersistentPeerAddressesConfigKey, node.P2PAddress())
	s.Close()
	s, err = NewService(root, "simulation")
	if err != nil {
		t.Fatal(err)
	}
	call(t, s, "open", "openWallets", "{}")
	account := object{"walletId": id, "accountNumber": 0}
	var sink testTransactionSink
	s.SetTransactionNotifier(&sink)
	request("setPreference", object{"name": "notifications", "enabled": true})
	request("walletActivity", account)
	request("setWalletAutoSync", object{"walletId": id, "enabled": true})
	mine := func(n uint32) {
		t.Helper()
		if _, err := node.Client.Generate(n); err != nil {
			t.Fatal(err)
		}
	}
	wait := func(desc string, ready func() bool) {
		t.Helper()
		for i := 0; i < 180; i++ {
			if ready() {
				return
			}
			time.Sleep(250 * time.Millisecond)
		}
		t.Fatal("timed out", desc, request("walletOverview", account))
	}
	wait("initial sync", func() bool { return request("walletActivity", account)["synced"] == true })
	address := request("receiveAddress", account)["address"].(string)
	addr, err := ltcutil.DecodeAddress(address, params)
	if err != nil || !addr.IsForNet(params) {
		t.Fatal("invalid simnet address", err)
	}
	script, err := txscript.PayToAddrScript(addr)
	if err != nil {
		t.Fatal(err)
	}
	const funding = 20000000
	if _, err := node.SendOutputs([]*wire.TxOut{wire.NewTxOut(funding/2, script), wire.NewTxOut(funding/2, script)}, 10); err != nil {
		t.Fatal(err)
	}
	mine(7)
	wait("spendable funds", func() bool {
		return s.manager.WalletWithID(id).GetBestBlock().Height >= 327 && request("walletOverview", account)["spendable"] == "0.20000000 LTC"
	})
	wait("incoming alert", func() bool { return sink.n.Load() == 1 })
	dest, err := node.NewAddress()
	if err != nil {
		t.Fatal(err)
	}
	plan := object{"walletId": id, "accountNumber": 0, "amount": "0.15", "address": dest.EncodeAddress(), "feeRate": 3000}
	review := request("sendPrepare", plan)
	t.Log("review", review)
	plan["draft"] = review["draft"]
	plan["passphrase"] = pass
	receipt := request("sendBroadcast", plan)
	hash, err := chainhash.NewHashFromStr(receipt["hash"].(string))
	if err != nil {
		t.Fatal(err)
	}
	tx, err := node.Client.GetRawTransaction(hash)
	if err != nil {
		t.Fatal(err)
	}
	expected, err := txscript.PayToAddrScript(dest)
	if err != nil {
		t.Fatal(err)
	}
	fee := int64(funding)
	paid := int64(0)
	for _, o := range tx.MsgTx().TxOut {
		fee -= o.Value
		if bytes.Equal(o.PkScript, expected) {
			paid += o.Value
		}
	}
	if paid != 15000000 || len(tx.MsgTx().TxIn) != 2 || fee <= 0 {
		t.Fatalf("incorrect output %d, fee %d", paid, fee)
	}
	if review["fee"] != fmt.Sprintf("0.%08d LTC", fee) || review["feeRate"] != float64(3000) {
		t.Fatalf("broadcast fee %d differs from review %v", fee, review)
	}
	mine(2)
	confirm, err := node.Client.GetRawTransactionVerbose(hash)
	if err != nil || confirm.Confirmations < 1 {
		t.Fatal("missing confirmation", err)
	}
	wait("confirmed change", func() bool {
		return request("walletOverview", account)["total"] == fmt.Sprintf("0.%08d LTC", funding-paid-fee)
	})
	wait("outgoing alert", func() bool { return sink.n.Load() == 2 })
	if review["estimatedSizeUnit"] != "vB" || review["estimatedSize"].(float64)*3 != float64(fee) {
		t.Fatal("fee rate does not match reviewed virtual size")
	}
	t.Logf("local node confirmed %d litoshi payment with %d litoshi fee", paid, fee)
}
