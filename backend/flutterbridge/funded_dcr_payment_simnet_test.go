//go:build simnet

package flutterbridge

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/decred/dcrd/chaincfg/chainhash"
	"github.com/decred/dcrd/chaincfg/v3"
	"github.com/decred/dcrd/dcrutil/v4"
	"github.com/decred/dcrd/txscript/v4/stdaddr"
	"github.com/decred/dcrd/wire"
	"github.com/decred/dcrtest/dcrdtest"
)

func TestFundedDecredPaymentSimnet(t *testing.T) {
	binary := os.Getenv("CP_SIMNET_DCRD")
	if binary == "" {
		t.Skip("requires CP_SIMNET_DCRD")
	}
	params := chaincfg.SimNetParams()
	dcrdtest.SetPathToDCRD(binary)
	node, err := dcrdtest.New(t, params, nil, []string{"--txindex"})
	if err != nil {
		t.Fatal(err)
	}
	defer node.TearDownInTest(t)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	if err = node.SetUp(ctx, true, 8); err != nil {
		t.Fatal(err)
	}
	generate := node.Node.Generate
	s, err := NewService(t.TempDir(), "simulation")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	request := func(method string, p object) object {
		t.Helper()
		b, err := json.Marshal(p)
		if err != nil {
			t.Fatal(err)
		}
		return callForResult[object](t, s, "sim", method, string(b))
	}
	mine := func(n uint32) {
		t.Helper()
		if _, err := generate(ctx, n); err != nil {
			t.Fatal(err)
		}
	}
	wait := func(desc string, timeout time.Duration, ready func() bool) {
		t.Helper()
		deadline := time.Now().Add(timeout)
		for time.Now().Before(deadline) && ctx.Err() == nil {
			if ready() {
				return
			}
			time.Sleep(250 * time.Millisecond)
		}
		t.Fatal("timed out", desc)
	}
	const pass = "disposable simnet only"
	var wallets []object
	for i := 0; i < 2; i++ {
		created := request("createWallet", object{"name": fmt.Sprintf("sim%d", i), "passphrase": pass, "asset": "DCR", "seedWordCount": 12})
		id := int(created["id"].(float64))
		s.manager.WalletWithID(id).SaveUserConfigValue(w.SpvPersistentPeerAddressesConfigKey, node.P2PAddress())
		wallets = append(wallets, object{"walletId": id})
		request("setWalletAutoSync", object{"walletId": id, "enabled": true})
	}

	for _, p := range wallets {
		wait("wallet sync", 40*time.Second, func() bool { return request("walletActivity", p)["synced"] == true })
		p["accountNumber"] = 0
	}
	p := wallets[0]
	addr, err := stdaddr.DecodeAddress(request("receiveAddress", p)["address"].(string), params)
	if err != nil {
		t.Fatal(err)
	}
	_, fundScript := addr.PaymentScript()
	funding, err := node.SendOutputs(ctx, []*wire.TxOut{wire.NewTxOut(600000, fundScript)}, 10000)
	if err != nil {
		t.Fatal(err)
	}
	mine(4)
	wait("funding", 30*time.Second, func() bool { return request("walletOverview", p)["spendable"] == "0.006 DCR" })
	dest, err := stdaddr.DecodeAddress(request("receiveAddress", wallets[1])["address"].(string), params)
	if err != nil {
		t.Fatal(err)
	}
	plan := object{"walletId": p["walletId"], "accountNumber": 0, "address": dest.String(), "amount": "0.001"}
	review := request("sendPrepare", plan)
	plan["draft"] = review["draft"]
	plan["passphrase"] = pass
	receipt := request("sendBroadcast", plan)
	hash, err := chainhash.NewHashFromStr(receipt["hash"].(string))
	if err != nil {
		t.Fatal(err)
	}
	mine(4)
	tx, err := node.Node.GetRawTransaction(ctx, hash)
	if err != nil {
		t.Fatal(err)
	}
	_, script := dest.PaymentScript()
	var paid, fee int64
	for _, in := range tx.MsgTx().TxIn {
		if in.PreviousOutPoint.Hash != *funding {
			t.Fatal("spend did not use funded output")
		}
		fee += in.ValueIn
	}
	for _, out := range tx.MsgTx().TxOut {
		fee -= out.Value
		if bytes.Equal(script, out.PkScript) {
			paid += out.Value
		}
	}
	if paid != 100000 {
		t.Fatal("incorrect payout", paid)
	}
	mined, err := node.Node.GetRawTransactionVerbose(ctx, hash)
	if err != nil || mined.Confirmations < 1 {
		t.Fatal("missing confirmation", err)
	}
	if fee <= 0 || review["fee"] != dcrutil.Amount(fee).String() {
		t.Fatalf("reviewed %v, paid %v", review["fee"], dcrutil.Amount(fee))
	}
	wait("wallet history", 20*time.Second, func() bool {
		history := request("transactions", object{"walletId": p["walletId"], "limit": 10})
		for _, item := range history["transactions"].([]any) {
			row := item.(map[string]any)
			if row["hash"] == hash.String() && row["blockHeight"].(float64) > 0 {
				return true
			}
		}
		return false
	})
	details := request("transactionDetails", object{"walletId": p["walletId"], "hash": hash.String()})
	if details["fee"] != review["fee"] || len(details["inputs"].([]any)) != len(tx.MsgTx().TxIn) || len(details["outputs"].([]any)) != len(tx.MsgTx().TxOut) {
		t.Fatal("inconsistent transaction details")
	}
	wait("recipient", 20*time.Second, func() bool {
		o := request("walletOverview", wallets[1])
		return o["spendable"] == "0.001 DCR"
	})
	t.Log("confirmed payment", hash, "fee", review["fee"])
}
