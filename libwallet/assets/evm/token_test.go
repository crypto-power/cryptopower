package evm

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ethereum/go-ethereum/common"
)

func checkTokenActivity(ctx context.Context, t *testing.T, n Network, v Vault, from, to common.Address, mined func(common.Hash)) {
	t.Helper()
	incoming, err := n.Activity(ctx, to, nil)
	if err != nil || len(incoming.Rows) != 1 || incoming.Rows[0].Direction != "Received" || incoming.Rows[0].Label != "0.123456789012345678 "+n.Symbol {
		t.Fatalf("native receipt: %v %v", incoming, err)
	}
	bin := os.Getenv("CP_SOLCJS")
	if bin == "" {
		return
	}
	dir := t.TempDir()
	if out, err := exec.CommandContext(ctx, bin, "--bin", "TestToken.sol", "-o", dir).CombinedOutput(); err != nil {
		t.Fatalf("compile: %s %v", out, err)
	}
	code, err := os.ReadFile(filepath.Join(dir, "TestToken_sol_TestToken.bin"))
	if err != nil {
		t.Fatal(err)
	}
	var hash common.Hash
	if err = n.call(ctx, "eth_sendTransaction", []any{map[string]string{"from": from.Hex(), "data": "0x" + strings.TrimSpace(string(code)), "gas": "0x200000"}}, &hash); err != nil {
		t.Fatal(err)
	}
	mined(hash)
	var receipt struct{ ContractAddress common.Address }
	if err = n.call(ctx, "eth_getTransactionReceipt", []any{hash}, &receipt); err != nil {
		t.Fatal(err)
	}
	id := receipt.ContractAddress.Hex()
	token, err := n.InspectToken(ctx, id)
	if err != nil || token.Symbol != "USDT" || token.Decimals != 6 || !token.Custom {
		t.Fatal(token, err)
	}
	if err = v.SetToken(n.ID, token, true); err != nil {
		t.Fatal(err)
	}
	if v.SetToken(n.ID, token, true) == nil {
		t.Fatal("duplicate token")
	}
	networks := []Network{n, {ID: 100}}
	if err = v.LoadTokens(networks); err != nil || len(networks[1].Tokens) != 0 {
		t.Fatal("network isolation")
	}
	n = networks[0]
	if _, ok := n.token("USDT"); ok {
		t.Fatal("custom symbol trusted")
	}
	if _, err = n.Review(ctx, from, to.Hex(), "0.0000001", id); err == nil {
		t.Fatal("excess precision")
	}
	r, err := n.Review(ctx, from, to.Hex(), "0.123456", id)
	if err != nil || r.Contract != id || r.Asset != "USDT" {
		t.Fatal("review", err)
	}
	hash, err = v.Send(ctx, r, password)
	if err != nil {
		t.Fatal(err)
	}
	mined(hash)
	if balance, err := n.Balance(ctx, to, id); err != nil || balance != "0.123456" {
		t.Fatal(balance, err)
	}
	unknown := n
	unknown.Tokens = nil
	discover, err := unknown.Activity(ctx, to, nil)
	if err != nil || discover.ListedOnly || len(discover.Rows) != 2 {
		t.Fatal("expected native and unlisted token history", err, discover)
	}
	for _, account := range []common.Address{from, to} {
		page, err := n.Activity(ctx, account, nil)
		if err != nil {
			t.Fatal(err)
		}
		found := false
		for _, row := range page.Rows {
			if row.Hash == hash && row.Contract == id && row.Label == "0.123456 USDT (custom)" && (row.Direction == "Received") == (account == to) {
				found = true
			}
		}
		if !found {
			t.Fatal("missing transfer event", page.Rows)
		}
	}
	if err = v.SetToken(n.ID, token, false); err != nil {
		t.Fatal(err)
	}
}

func TestTokenMetadata(t *testing.T) {
	word := make([]byte, 32)
	copy(word, "WETH")
	if s, err := decodeSymbol(word); s != "WETH" || err != nil {
		t.Fatal(s, err)
	}
	for _, data := range [][]byte{nil, make([]byte, 96), append([]byte{10}, word[1:]...)} {
		if _, err := decodeSymbol(data); !errors.Is(err, errMetadata) {
			t.Fatal("invalid symbol accepted")
		}
	}
}

func TestHistoryMerge(t *testing.T) {
	v := Vault{filepath.Join(t.TempDir(), "account")}
	for i := range 55 {
		if err := v.Remember(Transfer{ChainID: 1, Hash: common.BytesToHash([]byte{byte(i + 1)}), Label: "1 ETH", State: "Pending"}); err != nil {
			t.Fatal(err)
		}
	}
	hash := common.BytesToHash([]byte{1})
	page := []Transfer{{ChainID: 1, Hash: hash, Event: "log-1", State: "Mined"}, {ChainID: 1, Hash: hash, Event: "log-2", State: "Mined"}, {ChainID: 2, Hash: hash, Label: "1 BNB"}}
	for range 2 {
		rows, err := v.MergeHistory(page)
		if err != nil || len(rows) != 57 {
			t.Fatal("history lost or duplicated", len(rows), err)
		}
	}
}
