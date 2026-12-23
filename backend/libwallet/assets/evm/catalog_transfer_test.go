package evm

import (
	"bytes"
	"context"
	"encoding/json"
	"math/big"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/crypto"
)

// All nodes are disposable, including those with production chain IDs.
func TestLocalCatalogTransfers(t *testing.T) {
	bin, sol := os.Getenv("CP_ANVIL"), os.Getenv("CP_SOLCJS")
	if bin == "" || sol == "" {
		t.Skip("requires CP_ANVIL and CP_SOLCJS")
	}
	dir := t.TempDir()
	if out, err := exec.CommandContext(t.Context(), sol, "--bin", "TestToken.sol", "-o", dir).CombinedOutput(); err != nil {
		t.Fatal(string(out), err)
	}
	code, err := os.ReadFile(filepath.Join(dir, "TestToken_sol_TestToken.bin"))
	if err != nil {
		t.Fatal(err)
	}
	a := Vault{filepath.Join(dir, "a")}
	b := Vault{filepath.Join(dir, "b")}
	if err := a.Create(password, fixture, true); err != nil {
		t.Fatal(err)
	}
	if err := b.Create(password, "", false); err != nil {
		t.Fatal(err)
	}
	words, err := b.Seed(password)
	if err != nil {
		t.Fatal(err)
	}
	if ok, err := b.Verify(password, words); err != nil || !ok {
		t.Fatal(err)
	}
	from, _, err := a.Account()
	if err != nil {
		t.Fatal(err)
	}
	to, _, err := b.Account()
	if err != nil {
		t.Fatal(err)
	}
	for _, profile := range []string{"testnet", "mainnet"} {
		for _, n := range Networks(profile) {
			t.Run(profile+"/"+n.Name, func(t *testing.T) {
				l, err := net.Listen("tcp", "127.0.0.1:0")
				if err != nil {
					t.Fatal(err)
				}
				port := strconv.Itoa(l.Addr().(*net.TCPAddr).Port)
				l.Close()
				n.URL = "http://127.0.0.1:" + port
				n.Explorer = ""
				ctx, cancel := context.WithTimeout(t.Context(), 20*time.Second)
				defer cancel()
				cmd := exec.CommandContext(ctx, bin, "--host", "127.0.0.1", "--port", port, "--chain-id", strconv.FormatInt(n.ID, 10), "--silent")
				if err := cmd.Start(); err != nil {
					t.Fatal(err)
				}
				defer func() { cancel(); _ = cmd.Wait() }()
				for i := 0; i < 100 && n.check(ctx) != nil; i++ {
					time.Sleep(50 * time.Millisecond)
				}
				if err := n.check(ctx); err != nil {
					t.Fatal(err)
				}
				rpc := func(method string, args []any, out any) {
					t.Helper()
					if strings.HasPrefix(method, "anvil_") {
						// Fixture methods may return null, which the wallet RPC client rejects.
						body, err := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": 1, "method": method, "params": args})
						if err != nil {
							t.Fatal(err)
						}
						req, err := http.NewRequestWithContext(ctx, http.MethodPost, n.URL, bytes.NewReader(body))
						if err != nil {
							t.Fatal(err)
						}
						req.Header.Set("Content-Type", "application/json")
						resp, err := http.DefaultClient.Do(req)
						if err != nil {
							t.Fatal(err)
						}
						defer resp.Body.Close()
						var res map[string]any
						if resp.StatusCode != 200 || json.NewDecoder(resp.Body).Decode(&res) != nil || res["error"] != nil || res["result"] == false {
							t.Fatal(method, res)
						}
						return
					}
					if err := n.call(ctx, method, args, out); err != nil {
						t.Fatal(method, err)
					}
				}
				waitMined := func(hash common.Hash) {
					t.Helper()
					for {
						state, err := n.Receipt(ctx, hash)
						if state == "Mined" {
							return
						}
						if state != "Pending" || err != nil || ctx.Err() != nil {
							t.Fatal(state, err)
						}
						time.Sleep(50 * time.Millisecond)
					}
				}

				// Anvil does not implement the OP Stack fee oracle. Return a fixed word.
				if n.opStack() {
					rpc("anvil_setCode", []any{"0x420000000000000000000000000000000000000F", "0x600160005260206000f3"}, nil)
				}
				assets := []string{n.Symbol}
				if len(n.Tokens) > 0 {
					var hash common.Hash
					rpc("eth_sendTransaction", []any{map[string]string{"from": from.Hex(), "data": "0x" + strings.TrimSpace(string(code)), "gas": "0x200000"}}, &hash)
					waitMined(hash)
					var receipt struct{ ContractAddress common.Address }
					rpc("eth_getTransactionReceipt", []any{hash}, &receipt)
					var runtime string
					rpc("eth_getCode", []any{receipt.ContractAddress, "latest"}, &runtime)
					if len(runtime) < 10 {
						t.Fatal("fixture missing")
					}
					slot := crypto.Keccak256Hash(common.LeftPadBytes(from.Bytes(), 32), make([]byte, 32))
					for _, tok := range n.Tokens {
						rpc("anvil_setCode", []any{tok.Contract, runtime}, nil)
						rpc("anvil_setStorageAt", []any{tok.Contract, slot.Hex(), common.BigToHash(new(big.Int).Exp(big.NewInt(10), big.NewInt(int64(tok.Decimals)), nil)).Hex()}, nil)
						assets = append(assets, tok.Contract)
					}
				}
				for _, asset := range assets {
					tok, ok := n.token(asset)
					if !ok {
						t.Fatal("unknown asset", asset)
					}
					t.Run(tok.Symbol, func(t *testing.T) {
						for i, v := range []Vault{a, b} {
							sender, receiver, amount := from, to, "0.12"
							if i == 1 {
								sender, receiver, amount = to, from, "0.01"
							}
							before, err := n.funds(ctx, receiver, asset)
							if err != nil {
								t.Fatal(err)
							}
							r, err := n.Review(ctx, sender, receiver.Hex(), amount, asset)
							if err != nil {
								t.Fatal("review", err)
							}
							hash, err := v.Send(ctx, r, password)
							if err != nil {
								t.Fatal("send", err)
							}
							waitMined(hash)
							after, err := n.funds(ctx, receiver, asset)
							if err != nil {
								t.Fatal(err)
							}
							want, err := parseAmount(amount, tok.Decimals)
							if err != nil {
								t.Fatal(err)
							}
							if new(big.Int).Sub(after, before).Cmp(want) != 0 {
								t.Fatal("wrong recipient delta")
							}
							for _, side := range []struct {
								addr common.Address
								dir  string
							}{{sender, "Sent"}, {receiver, "Received"}} {
								page, err := n.Activity(ctx, side.addr, nil)
								if err != nil {
									t.Fatal(err)
								}
								found := false
								for _, tx := range page.Rows {
									if tx.Hash == hash && tx.Direction == side.dir && tx.Label == amount+" "+tok.Symbol {
										found = true
									}
								}
								if !found {
									t.Fatalf("missing %s history for %s", side.dir, hash)
								}
							}
						}
					})
				}
			})
		}
	}
}
