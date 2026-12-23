package evm

import (
	"context"
	"math/big"
	"sort"
	"sync"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
)

// Supplement the first page without moving its native block cursor. A failed
// optional log query must never discard a successful block or explorer page.
func (n Network) addDeposits(parent context.Context, addr common.Address, page *HistoryPage) {
	ctx, cancel := context.WithTimeout(parent, 12*time.Second)
	defer cancel()
	var end uint64
	if page.Oldest != nil {
		if *page.Oldest == 0 {
			return
		}
		end = *page.Oldest - 1
	} else {
		// An indexer can return an empty token page while catching up.
		for _, row := range page.Rows {
			if row.Contract != "" {
				return
			}
		}
		var tip hexutil.Uint64
		if n.call(ctx, "eth_blockNumber", []any{}, &tip) != nil {
			return
		}
		end = uint64(tip)
	}
	contracts := make([]string, 0, len(n.Tokens))
	for _, token := range n.Tokens {
		contracts = append(contracts, token.Contract)
	}
	sig := crypto.Keccak256Hash([]byte("Transfer(address,address,uint256)"))
	account := common.BytesToHash(addr.Bytes())
	// Respect the configured providers' eth_getLogs range limits.
	width := uint64(10000)
	switch n.ID {
	case 421614, 42161, 11155420, 10:
		width = 50000
	case 43113, 43114:
		width = 100
	case 1301, 130:
		width = 1000
	}
	var logs []types.Log
	query := func(lo, hi uint64) {
		filter := map[string]any{"address": contracts, "topics": []any{sig, nil, account}, "fromBlock": hexutil.EncodeUint64(lo), "toBlock": hexutil.EncodeUint64(hi)}
		var rows []types.Log
		if n.call(ctx, "eth_getLogs", []any{filter}, &rows) != nil {
			return
		}
		for _, l := range rows {
			if l.Removed || l.BlockNumber < lo || l.BlockNumber > hi || l.TxHash == (common.Hash{}) || l.BlockHash == (common.Hash{}) || len(l.Data) != 32 || len(l.Topics) != 3 || l.Topics[0] != sig || l.Topics[2] != account || l.Topics[1] == account {
				continue
			}
			if _, ok := n.token(l.Address.Hex()); ok {
				logs = append(logs, l)
			}
		}
	}
	start := end - min(end, width-1)
	query(start, end)
	if n.ID == 43113 && start > 0 && len(logs) == 0 {
		// Fuji limits queries to 100 blocks. Use the built-in USDC balance
		// to locate a candidate window instead of walking thousands of blocks.
		for _, token := range n.Tokens {
			if token.Custom || token.Symbol != "USDC" {
				continue
			}
			if lo, hi, ok := n.depositWindow(ctx, addr, token, start-1); ok {
				query(lo, hi)
			}
			break
		}
	}
	type header struct {
		Number    *hexutil.Uint64
		Timestamp hexutil.Uint64
		Hash      common.Hash
	}
	// Bound header lookups on busy accounts. Normal pagination still covers
	// all blocks, including unlisted tokens and self transfers.
	headers := make(map[uint64]*header)
	sort.Slice(logs, func(i, j int) bool { return logs[i].BlockNumber > logs[j].BlockNumber })
	var group sync.WaitGroup
	limit := make(chan struct{}, 4)
	for _, l := range logs {
		height := l.BlockNumber
		if len(headers) >= 16 || ctx.Err() != nil {
			break
		}
		if headers[height] != nil {
			continue
		}
		block := new(header)
		headers[height] = block
		limit <- struct{}{}
		group.Go(func() {
			defer func() { <-limit }()
			if n.call(ctx, "eth_getBlockByNumber", []any{hexutil.EncodeUint64(height), false}, block) != nil {
				block.Number = nil
			}
		})
	}
	group.Wait()
	type key struct {
		hash  common.Hash
		index uint
	}
	seen := map[key]bool{}
	for _, l := range logs {
		h := headers[l.BlockNumber]
		k := key{l.TxHash, l.Index}
		if h == nil || h.Number == nil || uint64(*h.Number) != l.BlockNumber || h.Hash != l.BlockHash || h.Timestamp == 0 || seen[k] {
			continue
		}
		seen[k] = true
		from := common.BytesToAddress(l.Topics[1][:])
		page.Rows = append(page.Rows, n.transfer(addr, from, addr, l.TxHash, l.BlockNumber, int64(h.Timestamp), new(big.Int).SetBytes(l.Data), l.Address.Hex(), logID(uint64(l.Index))))
	}
}

// Locate one net increase, even if intermediate balances fall. A balance
// change alone never creates a history entry. Only Transfer logs do.
func (n Network) depositWindow(ctx context.Context, addr common.Address, token Token, end uint64) (uint64, uint64, bool) {
	balance := func(h uint64) (*big.Int, error) { return n.tokenBalanceAt(ctx, addr, token, hexutil.EncodeUint64(h)) }
	target, err := balance(end)
	if err != nil || target.Sign() == 0 {
		return 0, 0, false
	}
	lo := end - min(end, uint64(50000))
	initial, err := balance(lo)
	if err != nil || initial.Cmp(target) >= 0 {
		return 0, 0, false
	}
	for end-lo > 100 {
		mid := lo + (end-lo)/2
		b, err := balance(mid)
		if err != nil {
			return 0, 0, false
		}
		if b.Cmp(target) < 0 {
			lo = mid
		} else {
			end = mid
		}
	}
	return lo + 1, end, true
}
