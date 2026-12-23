package evm

import (
	"bytes"
	"context"
	"errors"
	"math/big"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
)

// Only OP Stack networks have separate data and operator fees here.
// Arbitrum's eth_estimateGas already includes the parent-chain component.
func (n Network) opStack() bool {
	switch n.ID {
	case 8453, 10, 130, 480, 84532, 11155420, 1301, 4801:
		return true
	}
	return false
}

func (n Network) extraFee(ctx context.Context, tx *types.Transaction) (*big.Int, error) {
	total := new(big.Int)
	if !n.opStack() {
		return total, nil
	}
	raw, err := tx.MarshalBinary()
	if err != nil {
		return nil, err
	}
	for _, part := range []struct {
		method string
		arg    uint64
	}{
		{"getL1FeeUpperBound(uint256)", uint64(len(raw))},
		{"getOperatorFee(uint256)", tx.Gas()},
	} {
		data := append(crypto.Keccak256([]byte(part.method))[:4], common.LeftPadBytes(new(big.Int).SetUint64(part.arg).Bytes(), 32)...)
		var result hexutil.Bytes
		call := map[string]string{"to": "0x420000000000000000000000000000000000000F", "data": hexutil.Encode(data)}
		if n.call(ctx, "eth_call", []any{call, "latest"}, &result) != nil || len(result) != 32 {
			return nil, errors.New("rollup fee unavailable. Retry the review later")
		}
		total.Add(total, new(big.Int).SetBytes(result))
	}
	return total, nil
}

func feePrice(price *big.Int, speed string) (*big.Int, error) {
	scale := int64(100)
	switch speed {
	case "", "standard":
	case "fast":
		scale = 120
	case "priority":
		scale = 150
	default:
		return nil, errors.New("unknown gas price option")
	}
	v := new(big.Int).Mul(price, big.NewInt(scale))
	v.Add(v, big.NewInt(99))
	v.Div(v, big.NewInt(100))
	if v.Sign() <= 0 || v.BitLen() > 256 {
		return nil, errRPC
	}
	return v, nil
}

// Require the original signed transaction to match both the requested hash
// and this wallet. Only a same-nonce, identical transfer may be replaced.
func (n Network) pending(ctx context.Context, from common.Address, hash common.Hash) (*types.Transaction, error) {
	var old *types.Transaction
	invalid := errors.New("original transfer is no longer pending or cannot be accelerated")
	if n.call(ctx, "eth_getTransactionByHash", []any{hash}, &old) != nil || old == nil || old.Hash() != hash || old.Type() != types.LegacyTxType || old.ChainId().Cmp(big.NewInt(n.ID)) != 0 || old.To() == nil {
		return nil, invalid
	}
	signer := types.NewEIP155Signer(big.NewInt(n.ID))
	addr, err := types.Sender(signer, old)
	if err != nil || addr != from {
		return nil, invalid
	}
	var latest hexutil.Uint64
	if n.call(ctx, "eth_getTransactionCount", []any{from, "latest"}, &latest) != nil || uint64(latest) > old.Nonce() {
		return nil, invalid
	}
	return old, nil
}

func (n Network) SpeedUp(ctx context.Context, from common.Address, hash common.Hash) (*Review, error) {
	if n.ReadOnly || hash == (common.Hash{}) {
		return nil, errors.New("cannot accelerate this transfer")
	}
	if err := n.check(ctx); err != nil {
		return nil, err
	}
	old, err := n.pending(ctx, from, hash)
	if err != nil {
		return nil, err
	}
	to, asset, value := *old.To(), n.Symbol, old.Value()
	data := old.Data()
	if len(data) > 0 {
		if len(data) != 68 || !bytes.Equal(data[:4], common.FromHex("0xa9059cbb")) || !bytes.Equal(data[4:16], make([]byte, 12)) || value.Sign() != 0 {
			return nil, errors.New("unsupported token transfer")
		}
		asset = to.Hex()
		to = common.BytesToAddress(data[16:36])
		value = new(big.Int).SetBytes(data[36:])
	}
	token, ok := n.token(asset)
	if !ok || value.Sign() <= 0 || to == (common.Address{}) || to == from {
		return nil, errors.New("unsupported transfer")
	}
	var price hexutil.Big
	if n.call(ctx, "eth_gasPrice", []any{}, &price) != nil {
		return nil, errRPC
	}
	bumped, err := feePrice(old.GasPrice(), "fast")
	if err != nil {
		return nil, err
	}
	if bumped.Cmp(price.ToInt()) < 0 {
		bumped = price.ToInt()
	}
	tx := types.NewTx(&types.LegacyTx{Nonce: old.Nonce(), GasPrice: bumped, Gas: old.Gas(), To: old.To(), Value: old.Value(), Data: data})
	var balance hexutil.Big
	if n.call(ctx, "eth_getBalance", []any{from, "latest"}, &balance) != nil {
		return nil, errRPC
	}
	r, err := n.quote(ctx, from, to, token, format(value, token.Decimals), tx, balance.ToInt())
	if err != nil {
		return nil, err
	}
	r.Replaces = hash.Hex()
	return r, nil
}

func (r *Review) validateFee(ctx context.Context) error {
	if !r.Network.opStack() {
		return nil
	}
	extra, err := r.Network.extraFee(ctx, r.tx)
	if err != nil {
		return err
	}
	if extra.Cmp(r.extra) > 0 || time.Now().After(r.expires) {
		return errors.New("rollup fees changed. Review again")
	}
	return nil
}
