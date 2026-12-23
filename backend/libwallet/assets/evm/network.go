package evm

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
)

// Network names, IDs and endpoints are bound by Go. No RPC URL or arbitrary
// call data is accepted from a send request.
type Network struct {
	ReadOnly bool    `json:"readOnly"`
	Name     string  `json:"name"`
	Symbol   string  `json:"symbol"`
	ID       int64   `json:"chainId"`
	URL      string  `json:"endpoint"`
	Tokens   []Token `json:"tokens"`
	Explorer string  `json:"explorer,omitempty"`
}

func Networks(profile string) []Network {
	nets := profiles(profile)
	for i, n := range nets {
		for j, t := range n.Tokens {
			nets[i].Tokens[j].Contract = common.HexToAddress(t.Contract).Hex()
		}
	}
	return nets
}
func profiles(profile string) []Network {
	switch profile {
	case "mainnet":
		return []Network{
			{Name: "Ethereum", Symbol: "ETH", ID: 1, URL: "https://ethereum-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"}, {Symbol: "USDT", Decimals: 6, Contract: "0xdac17f958d2ee523a2206206994597c13d831ec7"}}},
			{Name: "BNB Smart Chain", Symbol: "BNB", ID: 56, URL: "https://bsc-rpc.publicnode.com"},
			{Name: "Polygon", Symbol: "POL", ID: 137, URL: "https://polygon-bor-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0x3c499c542cEF5E3811e1192ce70d8cC03d5c3359"}}},
			{Name: "Avalanche C-Chain", Symbol: "AVAX", ID: 43114, URL: "https://api.avax.network/ext/bc/C/rpc", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0xB97EF9Ef8734C71904D8002F8b6Bc66Dd9c48a6E"}, {Symbol: "USDT", Decimals: 6, Contract: "0x9702230a8ea53601f5cd2dc00fdbc13d4df4a8c7"}}},
			{Name: "Base", Symbol: "ETH", ID: 8453, URL: "https://base-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913"}}},
			{Name: "Arbitrum One", Symbol: "ETH", ID: 42161, URL: "https://arbitrum-one-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0xaf88d065e77c8cC2239327C5EDb3A432268e5831"}}},
			{Name: "OP Mainnet", Symbol: "ETH", ID: 10, URL: "https://optimism-rpc.publicnode.com", Explorer: "https://explorer.optimism.io", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0x0b2C639c533813f4Aa9D7837CAf62653d097Ff85"}}},
			{Name: "Unichain", Symbol: "ETH", ID: 130, URL: "https://mainnet.unichain.org", Explorer: "https://unichain.blockscout.com", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0x078D782b760474a361dDA0AF3839290b0EF57AD6"}}},
			{Name: "World Chain", Symbol: "ETH", ID: 480, URL: "https://worldchain-mainnet.g.alchemy.com/public", Explorer: "https://worldchain-mainnet.explorer.alchemy.com", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: "0x79A02482A880bCe3F13E09da970dC34dB4cD24D1"}}},
		}
	case "testnet":
		return []Network{
			{Name: "Ethereum Sepolia", Symbol: "ETH", ID: 11155111, Explorer: "https://eth-sepolia.blockscout.com", URL: "https://ethereum-sepolia-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Contract: "0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238", Decimals: 6}, {Symbol: "USDT", Contract: "0xaA8E23Fb1079EA71e0a56F48a2aA51851D8433D0", Decimals: 6}}},
			{Name: "BNB Smart Chain Testnet", Symbol: "tBNB", ID: 97, URL: "https://bsc-testnet-rpc.publicnode.com"},
			{Name: "Polygon Amoy", Symbol: "POL", ID: 80002, URL: "https://polygon-amoy-bor-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Contract: "0x41E94Eb019C0762f9Bfcf9Fb1E58725BfB0e7582", Decimals: 6}}},
			{Name: "Avalanche Fuji", Symbol: "AVAX", ID: 43113, URL: "https://api.avax-test.network/ext/bc/C/rpc", Tokens: []Token{{Symbol: "USDC", Contract: "0x5425890298aed601595a70AB815c96711a31Bc65", Decimals: 6}}},
			// Rollup test networks use the chain-specific fee review in fees.go.
			{Name: "Unichain Sepolia", Symbol: "ETH", ID: 1301, URL: "https://sepolia.unichain.org", Explorer: "https://unichain-sepolia.blockscout.com", Tokens: []Token{{Symbol: "USDC", Contract: "0x31d0220469e10c4E71834a79b1f276d740d3768F", Decimals: 6}}},
			{Name: "World Chain Sepolia", Symbol: "ETH", ID: 4801, Explorer: "https://worldchain-sepolia.explorer.alchemy.com", URL: "https://worldchain-sepolia.g.alchemy.com/public", Tokens: []Token{{Symbol: "USDC", Contract: "0x66145f38cBAC35Ca6F1Dfb4914dF98F1614aeA88", Decimals: 6}}},
			{Name: "Base Sepolia", Symbol: "ETH", ID: 84532, Explorer: "https://base-sepolia.blockscout.com", URL: "https://base-sepolia-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Contract: "0x036CbD53842c5426634e7929541eC2318f3dCF7e", Decimals: 6}}},
			{Name: "Arbitrum Sepolia", Symbol: "ETH", ID: 421614, URL: "https://arbitrum-sepolia-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Contract: "0x75faf114eafb1BDbe2F0316DF893fd58CE46AA4d", Decimals: 6}}},
			{Name: "OP Sepolia", Symbol: "ETH", ID: 11155420, Explorer: "https://testnet-explorer.optimism.io", URL: "https://optimism-sepolia-rpc.publicnode.com", Tokens: []Token{{Symbol: "USDC", Contract: "0x5fd84259d66Cd46123540766Be93DFE6D43130D7", Decimals: 6}}},
		}
	case "simulation":
		return []Network{
			{Name: "Local Ethereum", Symbol: "ETH", ID: 31337, URL: "http://127.0.0.1:8545"},
			{Name: "Local BNB Smart Chain", Symbol: "tBNB", ID: 31338, URL: "http://127.0.0.1:8546"},
		}
	}
	return nil
}

var rpcHTTP = &http.Client{Timeout: 7 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
var errRPC = errors.New("network request failed. Check the RPC connection and try again")

func (n Network) call(ctx context.Context, method string, params []any, dest any) error {
	body, err := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
	if err != nil {
		return errRPC
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, n.URL, bytes.NewReader(body))
	if err != nil {
		return errRPC
	}
	req.Header.Set("Content-Type", "application/json")
	res, err := rpcHTTP.Do(req)
	if err != nil {
		return errRPC
	}
	defer res.Body.Close()
	var reply struct {
		ID      int
		JSONRPC string
		Result  json.RawMessage
		Error   json.RawMessage
	}
	if res.StatusCode != 200 || json.NewDecoder(io.LimitReader(res.Body, 8<<20)).Decode(&reply) != nil || reply.ID != 1 || reply.JSONRPC != "2.0" || len(reply.Error) > 0 || len(reply.Result) == 0 || (string(reply.Result) == "null" && method != "eth_getTransactionReceipt") || json.Unmarshal(reply.Result, dest) != nil {
		return errRPC
	}
	return nil
}

func (n Network) check(ctx context.Context) error {
	var id hexutil.Uint64
	if err := n.call(ctx, "eth_chainId", []any{}, &id); err != nil {
		return err
	}
	if n.ID <= 0 || uint64(id) != uint64(n.ID) {
		return errors.New("unexpected chain ID. Check the selected network")
	}
	return nil
}

var decimal = regexp.MustCompile(`^[0-9]+(\.[0-9]+)?$`)

func parseAmount(value string, places int) (*big.Int, error) {
	a, b, _ := strings.Cut(value, ".")
	if len(value) > 80 || !decimal.MatchString(value) || len(b) > places {
		return nil, fmt.Errorf("enter a positive amount with at most %d decimal places", places)
	}
	z, ok := new(big.Int).SetString(a+b+strings.Repeat("0", places-len(b)), 10)
	if !ok || z.Sign() <= 0 || z.BitLen() > 256 {
		return nil, errors.New("invalid transfer amount")
	}
	return z, nil
}

func format(z *big.Int, places int) string {
	s := z.String()
	if len(s) <= places {
		s = strings.Repeat("0", places+1-len(s)) + s
	}
	at := len(s) - places
	return strings.TrimRight(strings.TrimRight(s[:at]+"."+s[at:], "0"), ".")
}

func (n Network) funds(ctx context.Context, addr common.Address, asset string) (*big.Int, error) {
	if asset == n.Symbol {
		var b hexutil.Big
		if err := n.call(ctx, "eth_getBalance", []any{addr.Hex(), "pending"}, &b); err != nil {
			return nil, err
		}
		return b.ToInt(), nil
	}
	token, ok := n.token(asset)
	if !ok {
		return nil, errors.New("unsupported token on this network")
	}
	return n.tokenBalanceAt(ctx, addr, token, "latest")
}
func (n Network) tokenBalanceAt(ctx context.Context, addr common.Address, token Token, block string) (*big.Int, error) {
	var data hexutil.Bytes
	msg := map[string]string{"to": token.Contract, "data": "0x70a08231" + hex.EncodeToString(common.LeftPadBytes(addr[:], 32))}
	if err := n.call(ctx, "eth_call", []any{msg, block}, &data); err != nil || len(data) != 32 {
		return nil, errors.New("cannot read token balance")
	}
	return new(big.Int).SetBytes(data), nil
}

func (n Network) Balance(ctx context.Context, from common.Address, asset string) (string, error) {
	if err := n.check(ctx); err != nil {
		return "", err
	}
	b, err := n.funds(ctx, from, asset)
	if err != nil {
		return "", err
	}
	t, _ := n.token(asset)
	return format(b, t.Decimals), nil
}

type Review struct {
	Replaces  string `json:"replaces,omitempty"`
	GasPrice  string `json:"gasPriceGwei"`
	Extra     string `json:"rollupFee,omitempty"`
	extra     *big.Int
	Contract  string         `json:"contract,omitempty"`
	ID        string         `json:"reviewId"`
	From      common.Address `json:"from"`
	Recipient common.Address `json:"recipient"`
	Amount    string         `json:"amount"`
	Fee       string         `json:"maxFee"`
	Asset     string         `json:"asset"`
	Network   Network        `json:"network"`
	tx        *types.Transaction
	expires   time.Time
}

func (n Network) Review(ctx context.Context, from common.Address, recipient, amount, asset string) (*Review, error) {
	return n.ReviewWithSpeed(ctx, from, recipient, amount, asset, "standard")
}

func (n Network) ReviewWithSpeed(ctx context.Context, from common.Address, recipient, amount, asset, speed string) (*Review, error) {
	if n.ReadOnly {
		return nil, errors.New("transfers unavailable on this network")
	}
	if !strings.HasPrefix(recipient, "0x") || !common.IsHexAddress(recipient) {
		return nil, errors.New("enter a 0x address with 40 hex digits")
	}
	to := common.HexToAddress(recipient)
	if to == (common.Address{}) || to == from || (recipient != strings.ToLower(recipient) && recipient != to.Hex()) {
		return nil, errors.New("check the destination and address checksum")
	}
	token, ok := n.token(asset)
	if !ok {
		return nil, errors.New("unsupported asset on this network")
	}
	value, err := parseAmount(amount, token.Decimals)
	if err != nil {
		return nil, err
	}
	if err = n.check(ctx); err != nil {
		return nil, err
	}
	balance, err := n.funds(ctx, from, n.Symbol)
	if err != nil {
		return nil, err
	}
	destination := to
	var input []byte
	if asset != n.Symbol {
		tokens, err := n.funds(ctx, from, asset)
		if err != nil {
			return nil, err
		}
		if tokens.Cmp(value) < 0 {
			return nil, errors.New("insufficient token balance")
		}
		destination = common.HexToAddress(token.Contract)
		if to == destination {
			return nil, errors.New("cannot send to the token contract")
		}
		// ERC-20 transfer(address,uint256). Only the configured contract can be called.
		input = append(common.FromHex("0xa9059cbb"), common.LeftPadBytes(to[:], 32)...)
		input = append(input, common.LeftPadBytes(value.Bytes(), 32)...)
		value = new(big.Int)
	}
	var nonce, gas hexutil.Uint64
	var price hexutil.Big
	if n.call(ctx, "eth_getTransactionCount", []any{from.Hex(), "pending"}, &nonce) != nil || n.call(ctx, "eth_gasPrice", []any{}, &price) != nil || price.ToInt().Sign() <= 0 {
		return nil, errRPC
	}
	message := map[string]string{"from": from.Hex(), "to": destination.Hex(), "value": hexutil.EncodeBig(value), "data": hexutil.Encode(input)}
	if token.Contract != "" {
		var result hexutil.Bytes
		if n.call(ctx, "eth_call", []any{message, "pending"}, &result) != nil || (len(result) != 0 && (len(result) != 32 || new(big.Int).SetBytes(result).Cmp(big.NewInt(1)) != 0)) {
			return nil, errors.New("token transfer simulation failed")
		}
	}
	if n.call(ctx, "eth_estimateGas", []any{message}, &gas) != nil || gas < 21000 || gas > 500000 {
		return nil, errors.New("cannot estimate gas. Check funds and destination")
	}
	gasPrice, err := feePrice(price.ToInt(), speed)
	if err != nil {
		return nil, err
	}
	tx := types.NewTx(&types.LegacyTx{Nonce: uint64(nonce), GasPrice: gasPrice, Gas: uint64(gas), To: &destination, Value: value, Data: input})
	return n.quote(ctx, from, to, token, amount, tx, balance)
}

func (n Network) quote(ctx context.Context, from, to common.Address, token Token, amount string, tx *types.Transaction, balance *big.Int) (*Review, error) {
	extra, err := n.extraFee(ctx, tx)
	if err != nil {
		return nil, err
	}
	fee := new(big.Int).Mul(tx.GasPrice(), new(big.Int).SetUint64(tx.Gas()))
	fee.Add(fee, extra)
	if balance.Cmp(new(big.Int).Add(fee, tx.Value())) < 0 {
		return nil, fmt.Errorf("insufficient %s for amount and gas", n.Symbol)
	}
	r := &Review{Contract: token.Contract, ID: rand.Text(), From: from, Recipient: to, Amount: amount, GasPrice: format(tx.GasPrice(), 9), Fee: format(fee, 18), Asset: token.Symbol, Network: n, tx: tx, extra: extra, expires: time.Now().Add(3 * time.Minute)}
	if n.opStack() {
		r.Extra = format(extra, 18)
	}
	return r, nil
}

func (v Vault) Send(ctx context.Context, r *Review, password string) (common.Hash, error) {
	var empty common.Hash
	if r == nil || r.Network.ReadOnly || r.tx == nil || time.Now().After(r.expires) {
		return empty, errors.New("review the transfer again")
	}
	words, err := v.Seed(password)
	if err != nil {
		return empty, err
	}
	priv, err := derive(words)
	if err != nil {
		return empty, err
	}

	if crypto.PubkeyToAddress(priv.PublicKey) != r.From {
		return empty, errors.New("account changed")
	}
	n := r.Network
	if err = n.check(ctx); err != nil {
		return empty, err
	}
	if r.Replaces != "" {
		old, err := n.pending(ctx, r.From, common.HexToHash(r.Replaces))
		if err != nil || old.Nonce() != r.tx.Nonce() {
			return empty, errors.New("original transaction changed")
		}
	} else {
		var nonce hexutil.Uint64
		if n.call(ctx, "eth_getTransactionCount", []any{r.From.Hex(), "pending"}, &nonce) != nil || uint64(nonce) != r.tx.Nonce() || time.Now().After(r.expires) {
			return empty, errors.New("account state changed. Review again")
		}
	}
	if err = r.validateFee(ctx); err != nil {
		return empty, err
	}
	signed, err := types.SignTx(r.tx, types.NewEIP155Signer(big.NewInt(n.ID)), priv)
	if err != nil {
		return empty, errors.New("could not sign transfer")
	}
	raw, err := signed.MarshalBinary()
	if err != nil {
		return empty, errors.New("could not encode transfer")
	}
	var result common.Hash
	if n.call(ctx, "eth_sendRawTransaction", []any{hexutil.Encode(raw)}, &result) != nil || result != signed.Hash() {
		return signed.Hash(), errors.New("broadcast unconfirmed. Check the transaction hash before retrying")
	}
	return result, nil
}

func (n Network) Receipt(ctx context.Context, hash common.Hash) (string, error) {
	if err := n.check(ctx); err != nil {
		return "", err
	}
	var receipt *struct {
		TransactionHash common.Hash
		Status          *hexutil.Uint64
	}
	if err := n.call(ctx, "eth_getTransactionReceipt", []any{hash.Hex()}, &receipt); err != nil {
		return "", err
	}
	if receipt == nil {
		return "Pending", nil
	}
	if receipt.TransactionHash != hash || receipt.Status == nil || *receipt.Status > 1 {
		return "", errRPC
	}
	if *receipt.Status == 0 {
		return "Failed", nil
	}
	return "Mined", nil
}
