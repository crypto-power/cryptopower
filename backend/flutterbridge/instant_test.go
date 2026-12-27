package flutterbridge

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/btcsuite/btcd/wire"
	dw "github.com/decred/dcrd/wire"
)

func TestInstantWallet(t *testing.T) {
	for _, symbol := range []string{"BTC", "LTC", "DCR"} {
		t.Run(symbol, func(t *testing.T) {
			ctx := context.Background()
			dir := t.TempDir()
			s, err := NewService(dir, "mainnet")
			if err != nil {
				t.Fatal(err)
			}
			defer s.Close()
			const pass = "disposable-test-password"
			data, _ := json.Marshal(walletParams{Name: "local", Asset: symbol, Passphrase: pass, SeedWordCount: 24, Instant: true})
			made, err := s.createWallet(data)
			if err != nil {
				t.Fatal(err)
			}
			a := s.manager.WalletWithID(made.ID)
			if !isInstant(a) || a.IsConnectedToNetwork() {
				t.Fatal("instant wallet mode missing")
			}
			addr, err := instantAddress(ctx, a, 0, 0)
			if err != nil {
				t.Fatal(err)
			}
			if !a.IsAddressValid(addr) {
				t.Fatal("invalid receive address")
			}
			if symbol == "DCR" {
				standard, err := a.CurrentAddress(0)
				if err != nil || addr != standard {
					t.Fatal("address mismatch")
				}
			}
			receive, err := instantAddress(ctx, a, 0, 1)
			if err != nil {
				t.Fatal(err)
			}
			script, err := paymentScript(a, addr)
			if err != nil {
				t.Fatal(err)
			}
			const amount = 1_000_000
			var raw []byte
			var hash string
			if symbol == "DCR" {
				tx := dw.NewMsgTx()
				tx.AddTxIn(dw.NewTxIn(&dw.OutPoint{}, amount, nil))
				tx.AddTxOut(dw.NewTxOut(amount, script))
				raw, _ = tx.Bytes()
				hash = tx.TxHash().String()
			} else {
				tx := wire.NewMsgTx(2)
				tx.AddTxIn(wire.NewTxIn(&wire.OutPoint{}, nil, nil))
				tx.AddTxOut(wire.NewTxOut(amount, script))
				var buf bytes.Buffer
				tx.Serialize(&buf)
				raw = buf.Bytes()
				hash = tx.TxHash().String()
			}
			server := httptest.NewServer(http.HandlerFunc(func(rw http.ResponseWriter, r *http.Request) {
				path := r.URL.Path
				switch {
				case r.Method == "POST":
					payload, _ := io.ReadAll(r.Body)
					if path == "/tx/send" {
						var body struct{ RawTx string }
						if json.Unmarshal(payload, &body) != nil || body.RawTx == "" {
							t.Error("missing signed DCR transaction")
						}
						json.NewEncoder(rw).Encode(object{"txid": hash})
					} else if path == "/tx" && len(payload) > 0 {
						fmt.Fprint(rw, hash)
					}
				case strings.Contains(path, "/rawtx/"):
					fmt.Fprintf(rw, `{"rawtx":"%x"}`, raw)
				case strings.HasSuffix(path, "/hex"):
					fmt.Fprintf(rw, "%x", raw)
				case strings.HasSuffix(path, "/utxo"):
					fmt.Fprintf(rw, `[{"txid":"%s","vout":0,"value":%d,"atoms":%d,"status":{"confirmed":true},"confirmations":5}]`, hash, amount, amount)
				case strings.HasPrefix(path, "/addr/"):
					id := strings.TrimPrefix(path, "/addr/")
					history := []string{}
					if id == addr {
						history = append(history, hash)
					}
					json.NewEncoder(rw).Encode(object{"addrStr": id, "transactions": history})
				case path == "/address/"+addr+"/txs":
					fmt.Fprintf(rw, `[{"txid":"%s"}]`, hash)
				default:
					fmt.Fprint(rw, "[]")
				}
			}))
			defer server.Close()
			e := explorer{server.URL, symbol == "DCR"}
			snap, err := e.scan(ctx, a)
			if err != nil || snap.confirmed != amount || snap.receive != receive || len(snap.history) != 1 {
				t.Fatalf("scan failed %v", err)
			}
			d := &instantDraft{wallet: a}
			dest, err := paymentScript(a, receive)
			if err != nil {
				t.Fatal(err)
			}
			review, err := d.prepare(ctx, e, snap, receive, 100000, dest, 10)
			if err != nil || review["change"] == nil {
				t.Fatalf("review failed %v", err)
			}
			if _, _, err := d.sign(ctx, "wrong"); err == nil {
				t.Fatal("accepted wrong password")
			}
			signed, id, err := d.sign(ctx, pass)
			if err != nil || len(signed) == 0 || !validTxID(id) {
				t.Fatalf("sign failed %v", err)
			}
			if err := e.publish(ctx, signed, id); err == nil {
				t.Fatal("accepted incorrect broadcast hash")
			}
			if !a.IsLocked() {
				t.Fatal("left wallet unlocked")
			}
			fake := snap.coins[0]
			fake.value++
			if verifyInstantCoin(fake, raw, script, e.decred) == nil {
				t.Fatal("accepted spoofed input value")
			}
			if verifyInstantCoin(snap.coins[0], raw, []byte{}, e.decred) == nil {
				t.Fatal("accepted unrelated script")
			}
			seed, err := a.DecryptSeed(pass)
			if err != nil {
				t.Fatal("cannot read test seed")
			}
			s.Close()
			reopened, err := NewService(dir, "mainnet")
			if err != nil {
				t.Fatal(err)
			}
			defer reopened.Close()
			overview, err := reopened.walletOverviewFor(made.ID)
			if err != nil || !overview.Instant || overview.AutoSync {
				t.Fatal("mode not persisted")
			}
			restored, err := NewService(t.TempDir(), "mainnet")
			if err != nil {
				t.Fatal(err)
			}
			defer restored.Close()
			rawRestore, _ := json.Marshal(walletParams{Name: "copy", Asset: symbol, Passphrase: pass, SeedWordCount: 24, Instant: true, Seed: seed})
			result, err := restored.restoreWallet(rawRestore)
			if err != nil {
				t.Fatal("restore failed")
			}
			recovered := restored.manager.WalletWithID(result.ID)
			first, err := instantAddress(ctx, recovered, 0, 0)
			if err != nil || first != addr || !isInstant(recovered) {
				t.Fatal("restored address mismatch")
			}
			restored.manager.SetPrivacyMode(true)
			params, _ := json.Marshal(object{"walletId": result.ID})
			if _, err := restored.instantCall(request{Method: "instantRefresh", Params: params}); err == nil || !strings.Contains(err.Error(), "privacy") {
				t.Fatalf("privacy mode ignored: %v", err)
			}
			syncRequest, _ := json.Marshal(object{"walletId": result.ID, "enabled": true})
			if _, err := restored.setWalletAutoSync(syncRequest); err == nil {
				t.Fatal("accepted SPV start")
			}

		})
	}
}
