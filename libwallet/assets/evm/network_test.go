package evm

import (
	"bytes"
	"context"
	"encoding/json"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
	"github.com/ethereum/go-ethereum/core/types"
)

// Public Hardhat development mnemonic. Never use on public chains.
const fixture = "test test test test test test test test test test test junk"
const password = "only for local tests"
const recipient = "0x70997970C51812dc3A010C7d01b50e0d17dc79C8"

func TestVault(t *testing.T) {
	v := Vault{filepath.Join(t.TempDir(), "account")}
	if v.Create(password, "", true) == nil || v.Create(password, "wrong words", true) == nil {
		t.Fatal("accepted invalid restore")
	}
	if err := v.Create(password, fixture, true); err != nil {
		t.Fatal(err)
	}
	address, ok, err := v.Account()
	if err != nil || !ok || address.Hex() != "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266" {
		t.Fatal("unexpected BIP44 account")
	}
	if v.Create(password, "", false) == nil {
		t.Fatal("overwrote account")
	}
	if _, err = v.Seed("wrong"); err == nil {
		t.Fatal("wrong password accepted")
	}
	b, err := os.ReadFile(v.File)
	if err != nil || bytes.Contains(b, []byte("test test")) || bytes.Contains(b, []byte(password)) {
		t.Fatal("unexpected data in vault")
	}
	other := Vault{filepath.Join(t.TempDir(), "new")}
	if err = other.Create(password, "", false); err != nil {
		t.Fatal(err)
	}
	if _, verified, err := other.Account(); err != nil || verified {
		t.Fatal("new account was already verified")
	}
	phrase, err := other.Seed(password)
	if err != nil {
		t.Fatal(err)
	}
	if ok, _ := other.Verify(password, fixture); ok {
		t.Fatal("wrong seed verified")
	}
	if ok, err := other.Verify(password, phrase); !ok || err != nil {
		t.Fatal("backup failed")
	}
	if _, ok, err := other.Account(); !ok || err != nil {
		t.Fatal("not persisted")
	}
}

func TestAmountsAndNetwork(t *testing.T) {
	for _, s := range []string{"0", "0.0", "-1", "+1", "1e2", "1.0000001", " 1", "1."} {
		if _, err := parseAmount(s, 6); err == nil {
			t.Fatal(s)
		}
	}
	a, err := parseAmount("0.000000000000000001", 18)
	if err != nil || a.Cmp(big.NewInt(1)) != 0 || format(a, 18) != "0.000000000000000001" {
		t.Fatal("lost wei precision")
	}
	n := Networks("testnet")[0]
	if len(Networks("mainnet")) != 9 || len(Networks("unknown")) != 0 {
		t.Fatal("invalid network registry")
	}
	for _, bad := range []string{"0x1", "0x0000000000000000000000000000000000000000", "0x70997970c51812dc3A010C7d01b50e0d17dc79C8"} {
		if _, err = n.Review(t.Context(), common.Address{}, bad, "1", "ETH"); err == nil {
			t.Fatal("invalid address")
		}
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"id":1,"jsonrpc":"2.0","result":"0x1"}`))
	}))
	defer srv.Close()
	n.URL = srv.URL
	if n.check(t.Context()) == nil {
		t.Fatal("accepted wrong chain")
	}
}

func TestLocalTransfers(t *testing.T) {
	binary := os.Getenv("CP_ANVIL")
	if binary == "" {
		t.Skip("set CP_ANVIL to test mined transfers")
	}
	v := Vault{filepath.Join(t.TempDir(), "account")}
	if err := v.Create(password, fixture, true); err != nil {
		t.Fatal(err)
	}
	from, _, err := v.Account()
	if err != nil {
		t.Fatal(err)
	}
	for _, n := range Networks("simulation") {
		t.Run(n.Symbol, func(t *testing.T) {
			l, err := net.Listen("tcp", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			port := strconv.Itoa(l.Addr().(*net.TCPAddr).Port)
			l.Close()
			n.URL = "http://127.0.0.1:" + port
			ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
			defer cancel()
			cmd := exec.CommandContext(ctx, binary, "--host", "127.0.0.1", "--port", port, "--chain-id", strconv.FormatInt(n.ID, 10), "--silent")
			if err = cmd.Start(); err != nil {
				t.Fatal(err)
			}
			defer func() { cancel(); _ = cmd.Wait() }()
			for i := 0; i < 100 && n.check(ctx) != nil; i++ {
				time.Sleep(50 * time.Millisecond)
			}
			to := common.HexToAddress(recipient)
			initial, err := n.funds(ctx, to, n.Symbol)
			if err != nil {
				t.Fatal(err)
			}
			r, err := n.Review(ctx, from, recipient, "0.123456789012345678", n.Symbol)
			if err != nil {
				t.Fatal(err)
			}
			if _, err = v.Send(ctx, r, "wrong"); err == nil {
				t.Fatal("wrong password accepted")
			}
			hash, err := v.Send(ctx, r, password)
			if err != nil {
				t.Fatal(err)
			}
			waitMined := func(hash common.Hash) {
				t.Helper()
				for {
					status, err := n.Receipt(ctx, hash)
					if err != nil || status == "Failed" {
						t.Fatal(status, err)
					}
					if status == "Mined" {
						return
					}
					time.Sleep(50 * time.Millisecond)
				}
			}
			waitMined(hash)
			final, err := n.funds(ctx, to, n.Symbol)
			if err != nil || new(big.Int).Sub(final, initial).String() != "123456789012345678" {
				t.Fatal("recipient amount")
			}
			if _, err = v.Send(ctx, r, password); err == nil {
				t.Fatal("stale nonce accepted")
			}
			// Install a mock ERC-20 contract returning a 1-token balance, then check
			// the exact calldata in the signed, mined transaction.
			n.Tokens = []Token{{Symbol: "USDC", Contract: "0x1111111111111111111111111111111111111111", Decimals: 6}}
			resp, err := http.Post(n.URL, "application/json", strings.NewReader(`{"jsonrpc":"2.0","id":1,"method":"anvil_setCode","params":["0x1111111111111111111111111111111111111111","0x60003560e01c63a9059cbb14601b57620f424060005260206000f35b600160005260206000f3"]}`))
			if err != nil {
				t.Fatal(err)
			}
			resp.Body.Close()
			if b, err := n.Balance(ctx, from, "USDC"); b != "1" || err != nil {
				t.Fatal(b, err)
			}
			token, err := n.Review(ctx, from, recipient, "0.123456", "USDC")
			if err != nil {
				t.Fatal(err)
			}
			hash, err = v.Send(ctx, token, password)
			if err != nil {
				t.Fatal(err)
			}
			waitMined(hash)
			var tx struct {
				Input hexutil.Bytes
				To    common.Address
			}
			if err = n.call(ctx, "eth_getTransactionByHash", []any{hash.Hex()}, &tx); err != nil || tx.To != common.HexToAddress(n.Tokens[0].Contract) || len(tx.Input) != 68 || !bytes.Equal(tx.Input[:4], common.FromHex("0xa9059cbb")) || common.BytesToAddress(tx.Input[4:36]) != to || new(big.Int).SetBytes(tx.Input[36:]).Int64() != 123456 {
				t.Fatal("unexpected transfer calldata")
			}
			checkTokenActivity(ctx, t, n, v, from, to, waitMined)
			checkSpeedUp(ctx, t, n, v, from, to, waitMined)
		})
	}
}

// Only query the zero address. Never send a real account to a provider in tests.
func TestPublicNetworks(t *testing.T) {
	if os.Getenv("CP_EVM_READS") != "1" {
		t.Skip("opt in to public testnet and mainnet RPC checks")
	}
	for _, profile := range []string{"testnet", "mainnet"} {
		for _, n := range Networks(profile) {
			t.Run(n.Name, func(t *testing.T) {
				t.Parallel()
				if _, err := n.Balance(t.Context(), common.Address{}, n.Symbol); err != nil {
					t.Fatal(err)
				}
				for _, token := range n.Tokens {
					if profile == "mainnet" {
						probe := n
						probe.Tokens = nil
						meta, err := probe.InspectToken(t.Context(), strings.ToLower(token.Contract))
						if err != nil || meta.Decimals != token.Decimals || !strings.EqualFold(meta.Symbol, token.Symbol) {
							t.Fatalf("contract mismatch: %s %v %v", token.Symbol, meta, err)
						}
					}
					if !common.IsHexAddress(token.Contract) {
						t.Fatal("invalid token contract")
					}
					if _, err := n.Balance(t.Context(), common.Address{}, token.Contract); err != nil {
						t.Fatal(err)
					}
				}
			})
		}
	}

}

// Exercise every mainnet signing domain against a loopback mock. No public
// endpoint receives a transaction or any account information.
func TestOfflineMainnetReviewAndSend(t *testing.T) {
	vault := Vault{filepath.Join(t.TempDir(), "account")}
	if err := vault.Create(password, "", false); err != nil {
		t.Fatal(err)
	}
	words, err := vault.Seed(password)
	if err != nil {
		t.Fatal(err)
	}
	if ok, err := vault.Verify(password, words); !ok || err != nil {
		t.Fatal("verify", err)
	}
	from, _, err := vault.Account()
	if err != nil {
		t.Fatal(err)
	}
	for _, n := range Networks("mainnet") {
		t.Run(n.Name, func(t *testing.T) {
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				var q struct {
					Method string
					Params []json.RawMessage
				}
				if json.NewDecoder(r.Body).Decode(&q) != nil {
					http.Error(w, "bad request", 400)
					return
				}
				var result any
				switch q.Method {
				case "eth_chainId":
					result = hexutil.EncodeUint64(uint64(n.ID))
				case "eth_getBalance":
					result = "0xde0b6b3a7640000"
				case "eth_getTransactionCount":
					result = "0x7"
				case "eth_estimateGas":
					result = "0x5208"
				case "eth_gasPrice":
					result = "0x3b9aca00"
				case "eth_call":
					result = "0x" + strings.Repeat("0", 63) + "1"
				case "eth_sendRawTransaction":
					var raw hexutil.Bytes
					var tx types.Transaction
					if len(q.Params) != 1 || json.Unmarshal(q.Params[0], &raw) != nil || tx.UnmarshalBinary(raw) != nil {
						http.Error(w, "invalid transaction", 400)
						return
					}
					sender, err := types.Sender(types.NewEIP155Signer(big.NewInt(n.ID)), &tx)
					if err != nil || sender != from || tx.To() == nil || *tx.To() != common.HexToAddress(recipient) || tx.Nonce() != 7 || tx.Value().Cmp(big.NewInt(1e16)) != 0 || tx.Gas() != 21000 || tx.GasPrice().Cmp(big.NewInt(1e9)) != 0 {
						t.Error("transaction did not match review or signing domain")
					}
					result = tx.Hash()
				default:
					http.Error(w, "unknown method", 400)
					return
				}
				_ = json.NewEncoder(w).Encode(map[string]any{"id": 1, "jsonrpc": "2.0", "result": result})
			}))
			defer srv.Close()
			n.URL = srv.URL
			review, err := n.Review(t.Context(), from, recipient, "0.01", n.Symbol)
			if err != nil {
				t.Fatal(err)
			}
			if n.opStack() && review.Extra != "0.000000000000000002" {
				t.Fatal("rollup fee not included")
			}
			if _, err := vault.Send(t.Context(), review, password); err != nil {
				t.Fatal(err)
			}
		})
	}
}
