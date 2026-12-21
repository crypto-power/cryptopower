//go:build simnet

package flutterbridge

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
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

// TestFundedDecredSimnet uses only fresh wallets and a private mining node.
// The wallet mix client waits for real ten-minute epoch boundaries.
func TestFundedDecredSimnet(t *testing.T) {
	binary := os.Getenv("CP_SIMNET_DCRD")
	if binary == "" {
		t.Skip("set CP_SIMNET_DCRD to a local dcrd executable")
	}
	if _, err := exec.LookPath("csppsolver"); err != nil {
		t.Fatal("csppsolver required on PATH")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 27*time.Minute)
	defer cancel()
	params := chaincfg.SimNetParams()
	dcrdtest.SetPathToDCRD(binary)
	node, err := dcrdtest.New(t, params, nil, []string{"--txindex"})
	if err != nil {
		t.Fatal(err)
	}
	defer node.TearDownInTest(t)
	if err = node.SetUp(ctx, true, 8); err != nil {
		t.Fatal(err)
	}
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
		if method == "mixerStart" || method == "mixerStop" {
			call(t, s, "sim", method, string(b))
			return nil
		}
		return callForResult[object](t, s, "sim", method, string(b))
	}
	mine := func(n uint32) {
		t.Helper()
		if _, err := node.Node.Generate(ctx, n); err != nil {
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
	for i := 0; i < 4; i++ {
		created := request("createWallet", object{"name": fmt.Sprintf("sim%d", i), "passphrase": pass, "asset": "DCR", "seedWordCount": 12})
		id := int(created["id"].(float64))
		s.manager.WalletWithID(id).SaveUserConfigValue(w.SpvPersistentPeerAddressesConfigKey, node.P2PAddress())
		wallets = append(wallets, object{"walletId": id})
		request("setWalletAutoSync", object{"walletId": id, "enabled": true})
	}
	var outputs []*wire.TxOut
	for _, p := range wallets {
		wait("SPV sync", 40*time.Second, func() bool { return request("walletActivity", p)["synced"] == true })
		id := p["walletId"]
		request("mixerSetup", object{"walletId": id, "name": "automatic", "passphrase": pass})
		unmixed := request("mixer", p)["unmixed"]
		address := request("receiveAddress", object{"walletId": id, "accountNumber": unmixed})["address"].(string)
		addr, err := stdaddr.DecodeAddress(address, params)
		if err != nil {
			t.Fatal(err)
		}
		_, script := addr.PaymentScript()
		outputs = append(outputs, wire.NewTxOut(600000, script))
	}
	funding, err := node.SendOutputs(ctx, outputs, 10000)
	if err != nil {
		t.Fatal(err)
	}
	mine(3)
	for _, p := range wallets {
		wait("mixable output", 30*time.Second, func() bool { return request("mixer", p)["ready"] == true })
		request("mixerStart", object{"walletId": p["walletId"], "passphrase": pass})
		if request("mixer", p)["active"] != true {
			t.Fatal("mixer not active")
		}
	}
	for _, p := range wallets {
		overview := request("walletOverview", p)
		if overview["mixer"] == nil {
			t.Fatal("active mixer missing from overview")
		}
	}
	t.Log("started four mixers")
	// The account mixer processes eligible outputs on a new tip. Allow the
	// workers to register and send another tip if one missed the first.
	time.Sleep(time.Second)
	mine(1)
	var mixed *wire.MsgTx
	retryTip := time.Now().Add(5 * time.Second)
	wait("signed mix", 25*time.Minute, func() bool {
		if !retryTip.IsZero() && time.Now().After(retryTip) {
			mine(1)
			retryTip = time.Time{}
		}
		hashes, err := node.Node.GetRawMempool(ctx, "regular")
		if err != nil {
			t.Fatal(err)
		}
		for _, h := range hashes {
			tx, err := node.Node.GetRawTransaction(ctx, h)
			if err != nil {
				t.Fatal(err)
			}
			mixed = tx.MsgTx()
			if len(mixed.TxIn) != len(wallets) {
				t.Fatal("unexpected mix inputs")
			}
			for _, input := range mixed.TxIn {
				if input.PreviousOutPoint.Hash != *funding {
					t.Fatal("unexpected funding source")
				}
			}
			return true
		}
		return false
	})
	mine(3)
	mixHash := mixed.TxHash()
	confirmed, err := node.Node.GetRawTransactionVerbose(ctx, &mixHash)
	if err != nil || confirmed.Confirmations < 1 {
		t.Fatal("unconfirmed mix", err)
	}
	t.Log("mined mix", mixed.TxHash(), len(mixed.TxOut), "outputs")
	for _, p := range wallets {
		wait("mixed balance", 20*time.Second, func() bool { return request("mixer", p)["progress"].(float64) > 0 })
		// The final output is too small to mix again. A block notification stops the worker.
		wait("automatic mixer stop", 20*time.Second, func() bool { return request("mixer", p)["active"] == false })
		// A stop sent by a stale screen must succeed after auto-stop.
		request("mixerStop", p)
		if request("walletOverview", p)["mixer"] != nil {
			t.Fatal("finished mixer still visible on overview")
		}
	}
	p := wallets[0]
	dest, err := node.NewAddress(ctx)
	if err != nil {
		t.Fatal(err)
	}
	plan := object{"walletId": p["walletId"], "accountNumber": request("mixer", p)["mixed"], "address": dest.String(), "amount": "0.001"}
	review := request("sendPrepare", plan)
	plan["draft"] = review["draft"]
	plan["passphrase"] = pass
	receipt := request("sendBroadcast", plan)
	hash, err := chainhash.NewHashFromStr(receipt["hash"].(string))
	if err != nil {
		t.Fatal(err)
	}
	mine(2)
	tx, err := node.Node.GetRawTransaction(ctx, hash)
	if err != nil {
		t.Fatal(err)
	}
	_, script := dest.PaymentScript()
	var paid, fee int64
	for _, in := range tx.MsgTx().TxIn {
		if in.PreviousOutPoint.Hash != mixHash {
			t.Fatal("spend did not use mixed outputs")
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
	t.Log("confirmed spend", hash, "fee", review["fee"])
}
