//go:build simnet

package flutterbridge

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"sync"
	"testing"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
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
	runFundedDecred(t, false)
}

func TestFundedStakingSimnet(t *testing.T) {
	runFundedDecred(t, true)
}

func runFundedDecred(t *testing.T, stake bool) {
	t.Helper()
	binary := os.Getenv("CP_SIMNET_DCRD")
	if binary == "" {
		t.Skip("set CP_SIMNET_DCRD to a local dcrd executable")
	}
	if _, err := exec.LookPath("csppsolver"); err != nil {
		t.Fatal("csppsolver required on PATH")
	}
	params := chaincfg.SimNetParams()
	dcrdtest.SetPathToDCRD(binary)
	node, err := dcrdtest.New(t, params, nil, []string{"--txindex"})
	if err != nil {
		t.Fatal(err)
	}
	defer node.TearDownInTest(t)
	ctx, cancel := context.WithTimeout(context.Background(), 27*time.Minute)
	defer cancel()
	if err = node.SetUp(ctx, true, 8); err != nil {
		t.Fatal(err)
	}
	generate := node.Node.Generate
	if stake {
		// Use the real stake subsidy to reserve the provider fee. Before
		// stake validation the simulated vote subsidy is zero.
		voter, err := dcrdtest.NewVotingWallet(ctx, node)
		if err != nil {
			t.Fatal(err)
		}
		if err := voter.Start(ctx); err != nil {
			t.Fatal(err)
		}
		voter.SetMiner(dcrdtest.AdjustedSimnetMinerForClient(node.Node))
		generate = voter.GenerateBlocks
		if _, err := generate(ctx, uint32(params.StakeValidationHeight)); err != nil {
			t.Fatal(err)
		}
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
		if stake {
			// Reserve separate confirmed inputs for the ticket and VSP.
			outputs = append(outputs, wire.NewTxOut(600000, script))
		}
	}
	funding, err := node.SendOutputs(ctx, outputs, 10000)
	if err != nil {
		t.Fatal(err)
	}
	if stake {
		mine(5)
	} else {
		mine(3)
	}
	tip, err := node.Node.GetBlockCount(ctx)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range wallets {
		if stake {
			wait("funding confirmation", 30*time.Second, func() bool {
				return request("walletOverview", p)["blockHeight"].(float64) >= float64(tip)
			})
			continue
		}
		wait("mixable output", 30*time.Second, func() bool { return request("mixer", p)["ready"] == true })
		request("mixerStart", object{"walletId": p["walletId"], "passphrase": pass})
		if request("mixer", p)["active"] != true {
			t.Fatal("mixer not active")
		}
	}
	if stake {
		// Exercise the production mixed-split purchase on a private chain.
		// Only the VSP is simulated. It accepts signed fee payments locally.
		feeAddr, err := node.NewAddress(ctx)
		if err != nil {
			t.Fatal(err)
		}
		server, key, paid := simnetVSP(t, feeAddr)
		defer server.Close()
		type result struct {
			hashes []*chainhash.Hash
			err    error
		}
		results := make(chan result, len(wallets))
		for _, p := range wallets {
			a := s.manager.WalletWithID(p["walletId"].(int)).(*dcr.Asset)
			st := request("staking", p)
			if st["price"] == nil {
				t.Fatalf("no ticket price: %v", st)
			}
			go func() {
				hashes, err := a.PurchaseTickets(a.UnmixedAccountNumber(), 1, server.URL, pass, key)
				results <- result{hashes, err}
			}()
		}
		t.Log("started four mixed ticket purchases")
		// Mine the common split before the wallets finish trickling tickets.
		var split chainhash.Hash
		wait("mixed ticket split", 24*time.Minute, func() bool {
			hashes, err := node.Node.GetRawMempool(ctx, "regular")
			if err != nil {
				t.Fatal(err)
			}
			for _, h := range hashes {
				tx, err := node.Node.GetRawTransaction(ctx, h)
				if err != nil {
					t.Fatal(err)
				}
				if len(tx.MsgTx().TxIn) == len(wallets) {
					split = *h
					return true
				}
			}
			return false
		})
		// A freshly generated block can still be using the previous
		// template. Verify inclusion before the ticket broadcasts.
		mine(3)
		splitTx, err := node.Node.GetRawTransactionVerbose(ctx, &split)
		if err != nil || splitTx.Confirmations < 1 {
			t.Fatal("unconfirmed split", err)
		}
		t.Log("mined mixed split", split)
		var fees []*chainhash.Hash
		tickets := map[chainhash.Hash]bool{}
		for len(tickets) < len(wallets) {
			select {
			case r := <-results:
				if r.err != nil || len(r.hashes) != 1 {
					t.Fatal("purchase", r.err)
				}
				h := r.hashes[0]
				payment, ok := paid.Load(h.String())
				if !ok {
					t.Fatal("missing VSP payment")
				}
				fee, err := node.Node.SendRawTransaction(ctx, payment.(*wire.MsgTx), false)
				if err != nil {
					t.Fatal("VSP payment", err)
				}
				fees = append(fees, fee)
				if tickets[*h] {
					t.Fatal("duplicate ticket")
				}
				tickets[*h] = true
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			}
		}
		wait("ticket broadcasts", 20*time.Second, func() bool {
			pending, err := node.Node.GetRawMempool(ctx, "tickets")
			if err != nil {
				t.Fatal(err)
			}
			count := 0
			for _, h := range pending {
				if tickets[*h] {
					count++
				}
			}
			return count == len(tickets)
		})
		// Give the local miner time to include newly arrived tickets in its template.
		time.Sleep(2 * time.Second)
		mine(3)
		for _, fee := range fees {
			tx, err := node.Node.GetRawTransactionVerbose(ctx, fee)
			if err != nil || tx.Confirmations < 1 {
				t.Fatal("unconfirmed fee", err)
			}
		}
		var lastHeight int64
		for h := range tickets {
			ticket, err := node.Node.GetRawTransaction(ctx, &h)
			if err != nil || len(ticket.MsgTx().TxIn) != 1 || ticket.MsgTx().TxIn[0].PreviousOutPoint.Hash != split {
				t.Fatal("ticket is not from mixed split", err)
			}
			tx, err := node.Node.GetRawTransactionVerbose(ctx, &h)
			if err != nil || tx.Confirmations < 1 {
				t.Fatal("ticket unconfirmed", err)
			}
			lastHeight = max(lastHeight, int64(tx.BlockHeight))
			t.Log("ticket height", tx.BlockHeight)
		}
		t.Log("confirmed four tickets")
		for _, p := range wallets {
			wait("immature ticket", 20*time.Second, func() bool { return request("staking", p)["summary"].(map[string]any)["Immature"] == float64(1) })
		}
		tip, err := node.Node.GetBlockCount(ctx)
		if err != nil {
			t.Fatal(err)
		}
		maturity := lastHeight + int64(params.TicketMaturity)
		if tip >= maturity {
			t.Fatal("unexpected ticket maturity")
		}
		mine(uint32(maturity - tip - 1))
		// At maturity our tickets may be selected, so the harness voter
		// can no longer guarantee all five votes for the next block.
		if _, err := node.Node.Generate(ctx, 1); err != nil {
			t.Fatal(err)
		}
		for _, p := range wallets {
			var prev string
			wait("live ticket", 20*time.Second, func() bool {
				summary := request("staking", p)["summary"].(map[string]any)
				status := fmt.Sprint(request("walletOverview", p)["blockHeight"], summary)
				if status != prev {
					t.Log("wallet height and staking summary", status)
					prev = status
				}
				return summary["Live"] == float64(1)
			})
		}
		t.Log("four live tickets")
		return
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

// simnetVSP models just the signed provider API. Save submitted transactions
// so the test can have dcrd validate the signatures and mine the fees.
func simnetVSP(t *testing.T, feeAddr stdaddr.Address) (*httptest.Server, ed25519.PublicKey, *sync.Map) {
	t.Helper()
	key, priv, err := ed25519.GenerateKey(nil)
	if err != nil {
		t.Fatal(err)
	}
	var paid sync.Map
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(r.Body)
		if err != nil {
			http.Error(w, "bad request", 400)
			return
		}
		reply := object{"timestamp": time.Now().Unix(), "request": body}

		switch r.URL.Path {
		case "/api/v3/vspinfo":
			reply["feepercentage"] = 1.0
			reply["network"] = "simnet"
			reply["pubkey"] = key
		case "/api/v3/feeaddress":
			reply["feeaddress"] = feeAddr.String()
			reply["feeamount"] = 10000
			reply["expiration"] = time.Now().Add(time.Hour).Unix()
		case "/api/v3/payfee":
			var payment struct{ TicketHash, FeeTx string }
			if json.Unmarshal(body, &payment) != nil || payment.FeeTx == "" || r.Header.Get("VSP-Client-Signature") == "" {
				http.Error(w, "bad payment", 400)
				return
			}
			raw, err := hex.DecodeString(payment.FeeTx)
			var tx wire.MsgTx
			if err != nil || tx.FromBytes(raw) != nil {
				http.Error(w, "invalid fee transaction", 400)
				return
			}
			_, script := feeAddr.PaymentScript()
			for _, out := range tx.TxOut {
				if out.Value == 10000 && bytes.Equal(out.PkScript, script) {
					paid.Store(payment.TicketHash, &tx)
					break
				}
			}
		case "/api/v3/ticketstatus":
			reply["feetxstatus"] = "confirmed"
		default:
			http.NotFound(w, r)
			return
		}
		b, _ := json.Marshal(reply)
		w.Header().Set("VSP-Server-Signature", base64.StdEncoding.EncodeToString(ed25519.Sign(priv, b)))
		w.Header().Set("Content-Type", "application/json")
		w.Write(b)
	}))

	return server, key, &paid
}
