package evm

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"math/big"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
)

type Token struct {
	Symbol   string `json:"symbol"`
	Contract string `json:"contract"`
	Decimals int    `json:"decimals"`
	Custom   bool   `json:"custom"`
}

// A symbol is never enough to resolve a custom contract.
func (n Network) token(id string) (Token, bool) {
	if id == n.Symbol {
		return Token{Symbol: n.Symbol, Decimals: 18}, true
	}
	for _, t := range n.Tokens {
		if strings.EqualFold(id, t.Contract) || (!t.Custom && id == t.Symbol) {
			return t, true
		}
	}
	return Token{}, false
}

var safeSymbol = regexp.MustCompile(`^[a-zA-Z0-9._+-]{1,24}$`)
var errMetadata = errors.New("unsupported token metadata. Check the contract and network")

func decodeSymbol(data []byte) (string, error) {
	if len(data) == 32 {
		data = bytes.TrimRight(data, "\x00")
	} else {
		if len(data) != 96 || new(big.Int).SetBytes(data[:32]).Cmp(big.NewInt(32)) != 0 || !bytes.Equal(data[32:63], make([]byte, 31)) || data[63] > 32 {
			return "", errMetadata
		}
		data = data[64 : 64+int(data[63])]
	}
	if !safeSymbol.Match(data) {
		return "", errMetadata
	}
	return string(data), nil
}

func (n Network) InspectToken(ctx context.Context, contract string) (Token, error) {
	addr := common.HexToAddress(contract)
	if !strings.HasPrefix(contract, "0x") || !common.IsHexAddress(contract) || addr == (common.Address{}) || (contract != strings.ToLower(contract) && contract != addr.Hex()) {
		return Token{}, errors.New("check the contract address and checksum")
	}
	if _, ok := n.token(contract); ok {
		return Token{}, errors.New("token already listed")
	}
	if err := n.check(ctx); err != nil {
		return Token{}, err
	}
	var code hexutil.Bytes
	if err := n.call(ctx, "eth_getCode", []any{addr.Hex(), "latest"}, &code); err != nil {
		return Token{}, err
	}
	if len(code) == 0 {
		return Token{}, errors.New("no contract at this address on the selected network")
	}
	read := func(selector string) (hexutil.Bytes, error) {
		var out hexutil.Bytes
		err := n.call(ctx, "eth_call", []any{map[string]string{"to": addr.Hex(), "data": selector}, "latest"}, &out)
		return out, err
	}
	data, err := read("0x95d89b41")
	if err != nil {
		return Token{}, err
	}
	symbol, err := decodeSymbol(data)
	if err != nil {
		return Token{}, err
	}
	data, err = read("0x313ce567")
	if err != nil || len(data) != 32 || new(big.Int).SetBytes(data).Cmp(big.NewInt(77)) > 0 {
		return Token{}, errMetadata
	}
	t := Token{Contract: addr.Hex(), Symbol: symbol, Decimals: int(data[31]), Custom: true}
	n.Tokens = append(n.Tokens, t)
	if _, err := n.funds(ctx, common.Address{}, t.Contract); err != nil {
		return Token{}, err
	}
	return t, nil
}

func (v Vault) tokenFile() string { return filepath.Join(filepath.Dir(v.File), "tokens.json") }
func (v Vault) customTokens() (map[int64][]Token, error) {
	data, err := os.ReadFile(v.tokenFile())
	tokens := make(map[int64][]Token)
	if errors.Is(err, os.ErrNotExist) {
		return tokens, nil
	}
	if err != nil || json.Unmarshal(data, &tokens) != nil || tokens == nil {
		return nil, errors.New("cannot load saved tokens")
	}
	return tokens, nil
}
func (v Vault) LoadTokens(networks []Network) error {
	tokens, err := v.customTokens()
	if err != nil {
		return err
	}
	for i, n := range networks {
		for _, t := range tokens[n.ID] {
			if !t.Custom || !safeSymbol.MatchString(t.Symbol) || t.Decimals < 0 || t.Decimals > 77 || !common.IsHexAddress(t.Contract) || common.HexToAddress(t.Contract) == (common.Address{}) {
				return errMetadata
			}
			if _, exists := networks[i].token(t.Contract); !exists {
				networks[i].Tokens = append(networks[i].Tokens, t)
			}
		}
	}
	return nil
}

func (v Vault) SetToken(id int64, t Token, add bool) error {
	tokens, err := v.customTokens()
	if err != nil {
		return err
	}
	if !t.Custom {
		return errors.New("select a custom token")
	}
	list := tokens[id]
	for i, item := range list {
		if strings.EqualFold(item.Contract, t.Contract) {
			if add {
				return errors.New("token already listed")
			}
			tokens[id] = append(list[:i], list[i+1:]...)
			return writeJSON(v.tokenFile(), tokens, false)
		}
	}
	if !add {
		return errors.New("token not found")
	}
	tokens[id] = append(list, t)
	return writeJSON(v.tokenFile(), tokens, false)
}
