package evm

import (
	"bytes"
	"context"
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
