//go:build simnet

package flutterbridge

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/integration/rpctest"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/btcsuite/btcwallet/walletdb"
	"github.com/crypto-power/cryptopower/libwallet/assets/btc"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

// TestFundedBitcoinSimnet spends only newly mined simnet outputs between a
// temporary wallet and the loopback mining harness. No public peer is needed.
func TestFundedBitcoinSimnet(t *testing.T) {
	binary := os.Getenv("CP_SIMNET_BTCD")
	if binary == "" {
		t.Skip("set CP_SIMNET_BTCD to a local btcd executable")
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
	created := request("createWallet", object{"name": "simnet", "passphrase": pass, "asset": "BTC", "seedWordCount": 12})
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
	addr, err := btcutil.DecodeAddress(address, params)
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
		return s.manager.WalletWithID(id).GetBestBlock().Height >= 327 && request("walletOverview", account)["spendable"] == "0.20000000 BTC"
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
	if review["fee"] != fmt.Sprintf("0.%08d BTC", fee) || review["feeRate"] != float64(3000) {
		t.Fatalf("broadcast fee %d differs from review %v", fee, review)
	}
	mine(2)
	confirm, err := node.Client.GetRawTransactionVerbose(hash)
	if err != nil || confirm.Confirmations < 1 {
		t.Fatal("missing confirmation", err)
	}
	wait("confirmed change", func() bool {
		return request("walletOverview", account)["total"] == fmt.Sprintf("0.%08d BTC", funding-paid-fee)
	})
	wait("outgoing alert", func() bool { return sink.n.Load() == 2 })
	if review["estimatedSizeUnit"] != "vB" || review["estimatedSize"].(float64)*3 != float64(fee) {
		t.Fatal("fee rate does not match reviewed virtual size")
	}
	// Derive an owned address without notifying the current filter. This
	// models a deposit missed while the chain tip keeps advancing.
	wallet := s.manager.WalletWithID(id).(*btc.Asset).Internal().BTC
	scope, err := wallet.Manager.FetchScopedKeyManager(btc.GetScope())
	if err != nil {
		t.Fatal(err)
	}
	var missed btcutil.Address
	err = walletdb.Update(wallet.Database(), func(tx walletdb.ReadWriteTx) error {
		addrs, err := scope.NextExternalAddresses(tx.ReadWriteBucket([]byte("waddrmgr")), 0, 1)
		if err != nil {
			return err
		}
		missed = addrs[0].Address()
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	missedScript, err := txscript.PayToAddrScript(missed)
	if err != nil {
		t.Fatal(err)
	}
	before := wallet.Manager.SyncedTo().Height
	if _, err = node.SendOutputs([]*wire.TxOut{wire.NewTxOut(227752, missedScript)}, 10); err != nil {
		t.Fatal(err)
	}
	mine(7)
	wait("missed block processed", func() bool { return wallet.Manager.SyncedTo().Height >= before+7 })
	if request("walletOverview", account)["total"] != fmt.Sprintf("0.%08d BTC", funding-paid-fee) {
		t.Fatal("deposit was not missed")
	}
	call(t, s, "scan", "startRescan", fmt.Sprintf(`{"walletId":%d}`, id))
	wait("recovered deposit", func() bool {
		return request("walletActivity", account)["rescanning"] == false && request("walletOverview", account)["total"] == fmt.Sprintf("0.%08d BTC", funding-paid-fee+227752)
	})
	t.Logf("local node confirmed %d sat payment with %d sat fee", paid, fee)
}
