package evm

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
)

// The same self-transfer matches both topic filters. Return it only once,
// even if the provider rejects unrestricted eth_getLogs requests.
func TestTopicHistory(t *testing.T) {
	addr := common.HexToAddress(recipient)
	topic := common.BytesToHash(addr.Bytes())
	contract := common.HexToAddress("0xabcd")
	hash := common.HexToHash("0x1234")
	event := types.Log{
		TxHash: hash, Address: contract,
		Topics: []common.Hash{crypto.Keccak256Hash([]byte("Transfer(address,address,uint256)")), topic, topic},
		Data:   common.LeftPadBytes([]byte{1}, 32),
	}
	for _, restricted := range []bool{false, true} {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			var q struct {
				Method string
				Params []json.RawMessage
			}
			if json.NewDecoder(r.Body).Decode(&q) != nil {
				http.Error(w, "invalid request", 400)
				return
			}
			var result any
			switch q.Method {
			case "eth_blockNumber":
				result = "0x0"
			case "eth_getBlockByNumber":
				result = map[string]any{"number": "0x0", "transactions": []any{map[string]any{"hash": hash}}}
			case "eth_getLogs":
				var f struct{ Address []common.Address }
				if json.Unmarshal(q.Params[0], &f) != nil || (restricted && (len(f.Address) != 1 || f.Address[0] != contract)) {
					http.Error(w, "requires contract filter", 400)
					return
				}
				result = []types.Log{event}
			default:
				http.Error(w, "unsupported", 400)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{"id": 1, "jsonrpc": "2.0", "result": result})
		}))
		n := Network{ID: 1, Symbol: "ETH", URL: srv.URL}
		if restricted {
			n.Tokens = []Token{{Symbol: "TEST", Contract: contract.Hex()}}
		}
		page, err := n.blocks(t.Context(), addr, nil)
		srv.Close()
		if err != nil || page.ListedOnly != restricted || len(page.Rows) != 1 || page.Rows[0].Direction != "Self" || page.Rows[0].Contract != contract.Hex() {
			t.Fatalf("restricted=%t: page=%+v err=%v", restricted, page, err)
		}
	}
}
