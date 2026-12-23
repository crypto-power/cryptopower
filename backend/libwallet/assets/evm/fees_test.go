package evm

import (
	"context"
	"encoding/json"
	"math/big"
	"net/http"
	"strings"
	"testing"

	"github.com/ethereum/go-ethereum/common"
)

func TestGasPrices(t *testing.T) {
	for speed, want := range map[string]int64{"standard": 10, "fast": 12, "priority": 15} {
		p, err := feePrice(big.NewInt(10), speed)
		if err != nil || p.Int64() != want {
			t.Fatal(speed, p, err)
		}
	}
	if _, err := feePrice(big.NewInt(10), "arbitrary"); err == nil {
		t.Fatal("accepted unknown price")
	}
}

func checkSpeedUp(ctx context.Context, t *testing.T, n Network, v Vault, from, to common.Address, mined func(common.Hash)) {

	// Anvil returns JSON null for evm_setAutomine. Keep the production
	// RPC client strict about missing results.
	res, err := http.Post(n.URL, "application/json", strings.NewReader(`{"id":1,"jsonrpc":"2.0","method":"evm_setAutomine","params":[false]}`))
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	var reply struct {
		Error  json.RawMessage
		Result json.RawMessage
	}
	if json.NewDecoder(res.Body).Decode(&reply) != nil || len(reply.Error) > 0 || len(reply.Result) == 0 {
		t.Fatal("automine configuration failed")
	}
	var out any
	before, err := n.funds(ctx, to, n.Symbol)
	if err != nil {
		t.Fatal(err)
	}
	original, err := n.Review(ctx, from, to.Hex(), "0.01", n.Symbol)
	if err != nil {
		t.Fatal(err)
	}
	hash, err := v.Send(ctx, original, password)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = n.SpeedUp(ctx, to, hash); err == nil {
		t.Fatal("wrong sender")
	}
	replacement, err := n.SpeedUp(ctx, from, hash)
	if err != nil {
		t.Fatal(err)
	}
	if replacement.Recipient != to || replacement.Amount != "0.01" || replacement.tx.Nonce() != original.tx.Nonce() || replacement.tx.GasPrice().Cmp(original.tx.GasPrice()) <= 0 {
		t.Fatal("bad replacement")
	}
	newHash, err := v.Send(ctx, replacement, password)
	if err != nil {
		t.Fatal(err)
	}
	if err = n.call(ctx, "evm_mine", []any{}, &out); err != nil {
		t.Fatal(err)
	}
	mined(newHash)
	if _, err = n.SpeedUp(ctx, from, newHash); err == nil {
		t.Fatal("cannot replace mined transaction")
	}
	after, err := n.funds(ctx, to, n.Symbol)
	if err != nil || new(big.Int).Sub(after, before).Cmp(original.tx.Value()) != 0 {
		t.Fatal("expected one payment", err)
	}
}
