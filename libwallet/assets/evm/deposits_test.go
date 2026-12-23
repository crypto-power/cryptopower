package evm

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
)

func TestDepositBackfill(t *testing.T) {
	addr := common.HexToAddress(recipient)
	contract := common.HexToAddress("0xabcd")
	const height = 98500
	event := types.Log{Address: contract, BlockNumber: height, BlockHash: common.HexToHash("0x123"), TxHash: common.HexToHash("0x456"), Index: 2,
		Topics: []common.Hash{crypto.Keccak256Hash([]byte("Transfer(address,address,uint256)")), common.HexToHash("0x42"), common.BytesToHash(addr.Bytes())},
		Data:   common.LeftPadBytes([]byte{1, 49, 45, 0}, 32)}
	for _, id := range []int64{43113, 80002, 421614, 11155420} {
		t.Run(hexutil.EncodeUint64(uint64(id)), func(t *testing.T) {
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				var q struct {
					Method string
					Params []json.RawMessage
				}
				if json.NewDecoder(r.Body).Decode(&q) != nil {
					t.Error("bad request")
					return
				}
				var result any
				switch q.Method {
				case "eth_chainId":
					result = hexutil.EncodeUint64(uint64(id))
				case "eth_blockNumber":
					result = "0x186a0"
				case "eth_getBlockByNumber":
					var h hexutil.Uint64
					json.Unmarshal(q.Params[0], &h)
					result = map[string]any{"number": h, "hash": event.BlockHash, "timestamp": "0x123", "transactions": []any{}}
				case "eth_call":
					var h hexutil.Uint64
					if id != 43113 || json.Unmarshal(q.Params[1], &h) != nil {
						t.Error("unexpected balance request")
						return
					}
					result = common.Hash{}
					if h >= height {
						result = common.BytesToHash(event.Data)
					}
				case "eth_getLogs":
					var recent struct{ FromBlock hexutil.Uint64 }
					json.Unmarshal(q.Params[0], &recent)
					if recent.FromBlock >= 99969 {
						result = []types.Log{}
						break
					}
					var f struct {
						FromBlock, ToBlock hexutil.Uint64
						Topics             []*common.Hash
						Address            []common.Address
					}
					if json.Unmarshal(q.Params[0], &f) != nil || len(f.Topics) != 3 || f.Topics[1] != nil || *f.Topics[2] != event.Topics[2] || len(f.Address) != 1 || f.Address[0] != contract || (id == 43113 && f.ToBlock-f.FromBlock >= 100) {
						t.Error("invalid filter")
						return
					}
					result = []types.Log{}
					if f.FromBlock <= height && f.ToBlock >= height {
						removed, foreign, orphan := event, event, event
						removed.Removed = true
						removed.Index = 3
						foreign.Address = addr
						foreign.Index = 4
						orphan.BlockHash = common.HexToHash("0x789")
						orphan.Index = 5
						result = []types.Log{event, event, removed, foreign, orphan}
					}
				default:
					t.Error("unexpected method", q.Method)
					return
				}
				json.NewEncoder(w).Encode(map[string]any{"id": 1, "jsonrpc": "2.0", "result": result})
			}))
			defer srv.Close()
			n := Network{ID: id, URL: srv.URL, Symbol: "ETH", Tokens: []Token{{Symbol: "USDC", Decimals: 6, Contract: contract.Hex()}}}
			page, err := n.Activity(t.Context(), addr, nil)
			if err != nil || len(page.Rows) != 1 || page.Next == nil || *page.Next.Before != 99985 {
				t.Fatalf("page %+v %v", page, err)
			}
			row := page.Rows[0]
			if row.Direction != "Received" || row.Label != "20 USDC" || row.Event != "log-2" || row.Time != 0x123 || row.Hash != event.TxHash {
				t.Fatalf("bad deposit %+v", row)
			}
			more, err := n.Activity(t.Context(), addr, page.Next)
			if err != nil || len(more.Rows) != 0 || *more.Oldest != 99969 {
				t.Fatalf("pagination %+v %v", more, err)
			}
		})
	}
}
