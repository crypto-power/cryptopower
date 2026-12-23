package evm

import (
	"context"
	"math/big"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/common/hexutil"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
	"golang.org/x/sync/errgroup"
)

type rpcBlock struct {
	Number       *hexutil.Uint64
	Timestamp    hexutil.Uint64
	Transactions []struct {
		Hash  common.Hash
		From  common.Address
		To    *common.Address
		Value hexutil.Big
	}
}

func (n Network) nativeRows(ctx context.Context, addr common.Address, height uint64) ([]Transfer, int64, []common.Hash, error) {
	var block rpcBlock
	if n.call(ctx, "eth_getBlockByNumber", []any{hexutil.EncodeUint64(height), true}, &block) != nil || block.Number == nil || uint64(*block.Number) != height || block.Transactions == nil {
		return nil, 0, nil, errRPC
	}
	var rows []Transfer
	when := int64(block.Timestamp)
	hashes := make([]common.Hash, 0, len(block.Transactions))
	for _, tx := range block.Transactions {
		hashes = append(hashes, tx.Hash)
		var to common.Address
		if tx.To != nil {
			to = *tx.To
		}
		if tx.From != addr && to != addr {
			continue
		}
		row := n.transfer(addr, tx.From, to, tx.Hash, height, when, tx.Value.ToInt(), "", "")
		if tx.To == nil {
			row.To = "Contract creation"
		}
		var receipt *struct {
			TransactionHash   common.Hash
			Status            *hexutil.Uint64
			GasUsed           hexutil.Uint64
			EffectiveGasPrice *hexutil.Big
		}
		if n.call(ctx, "eth_getTransactionReceipt", []any{tx.Hash.Hex()}, &receipt) != nil || receipt == nil || receipt.TransactionHash != tx.Hash || receipt.Status == nil || *receipt.Status > 1 {
			return nil, 0, nil, errRPC
		}
		if *receipt.Status == 0 {
			row.State = "Failed"
		}
		if receipt.EffectiveGasPrice != nil {
			fee := new(big.Int).Mul(receipt.EffectiveGasPrice.ToInt(), new(big.Int).SetUint64(uint64(receipt.GasUsed)))
			row.Fee = format(fee, 18) + " " + n.Symbol
		}
		rows = append(rows, row)
	}
	return rows, when, hashes, nil
}

// Plain RPC nodes have no by-address native transaction index. Bound each
// page and advance only when every block and both log filters succeeded.
func (n Network) blocks(ctx context.Context, addr common.Address, cursor *Cursor) (HistoryPage, error) {
	var latest hexutil.Uint64
	if err := n.call(ctx, "eth_blockNumber", []any{}, &latest); err != nil {
		return HistoryPage{}, err
	}
	end := uint64(latest)
	if cursor != nil && cursor.Before != nil {
		if *cursor.Before == 0 || *cursor.Before-1 > end {
			return HistoryPage{}, errRPC
		}
		end = *cursor.Before - 1
	}
	if end == ^uint64(0) {
		return HistoryPage{}, errRPC
	}
	count := min(uint64(16), end+1)
	start := end - count + 1
	page := HistoryPage{Oldest: &start, Newest: &end}
	if start > 0 {
		page.Next = &Cursor{Before: &start}
	}
	direct := make([][]Transfer, count)
	native := make([][]common.Hash, count)
	times := make([]int64, count)
	group, worker := errgroup.WithContext(ctx)
	group.SetLimit(4)
	for i := range count {
		group.Go(func() error {
			var err error
			direct[i], times[i], native[i], err = n.nativeRows(worker, addr, start+i)
			return err
		})
	}
	if err := group.Wait(); err != nil {
		return HistoryPage{}, err
	}
	for _, rows := range direct {
		page.Rows = append(page.Rows, rows...)
	}
	sig := crypto.Keccak256Hash([]byte("Transfer(address,address,uint256)"))
	// Where supported, read all block receipts to discover incoming tokens
	// even before import, without sending an address filter to the node.
	logs := make([][]types.Log, count)
	fetch := func(ctx context.Context, i uint64) error {
		if len(native[i]) == 0 {
			return nil
		}
		var receipts []struct {
			BlockNumber     *hexutil.Uint64
			TransactionHash common.Hash
			Logs            []types.Log
		}
		if err := n.call(ctx, "eth_getBlockReceipts", []any{hexutil.EncodeUint64(start + i)}, &receipts); err != nil {
			return err
		}
		if len(receipts) != len(native[i]) {
			return errRPC
		}
		for j, r := range receipts {
			if r.BlockNumber == nil || uint64(*r.BlockNumber) != start+i || r.TransactionHash != native[i][j] || r.Logs == nil {
				return errRPC
			}
			logs[i] = append(logs[i], r.Logs...)
		}
		return nil
	}
	// Fuji rate-limits bursts of per-block receipts. Use the two bounded
	// Transfer filters directly on that network.
	byTopic := n.ID == 43113
	if !byTopic {
		group, worker = errgroup.WithContext(ctx)
		group.SetLimit(3)
		for i := range count {
			group.Go(func() error { return fetch(worker, i) })
		}
		byTopic = group.Wait() != nil
	}
	if byTopic {
		// Some nodes lack block receipts but allow Transfer queries across
		// all contracts. Restrict by contract only if the provider requires it.
		account := common.BytesToHash(addr.Bytes())
		query := func(contracts []string) error {
			logs = make([][]types.Log, 2)
			for i, topics := range [][]any{{sig, account}, {sig, nil, account}} {
				filter := map[string]any{"topics": topics, "fromBlock": hexutil.EncodeUint64(start), "toBlock": hexutil.EncodeUint64(end)}
				if len(contracts) > 0 {
					filter["address"] = contracts
				}
				if err := n.call(ctx, "eth_getLogs", []any{filter}, &logs[i]); err != nil {
					return err
				}
			}
			return nil
		}
		if err := query(nil); err != nil {
			if ctx.Err() != nil {
				return HistoryPage{}, ctx.Err()
			}
			page.ListedOnly = true
			if len(n.Tokens) == 0 {
				return page, nil
			}
			contracts := make([]string, 0, len(n.Tokens))
			for _, t := range n.Tokens {
				contracts = append(contracts, t.Contract)
			}
			if err := query(contracts); err != nil {
				return HistoryPage{}, err
			}
		}
	}
	for i, list := range logs {
		for _, log := range list {
			if log.Removed || len(log.Topics) != 3 || log.Topics[0] != sig || len(log.Data) != 32 || log.BlockNumber < start || log.BlockNumber > end {
				continue
			}
			from, to := common.BytesToAddress(log.Topics[1][:]), common.BytesToAddress(log.Topics[2][:])
			if (from != addr && to != addr) || (byTopic && i == 1 && from == addr) {
				continue
			}
			page.Rows = append(page.Rows, n.transfer(addr, from, to, log.TxHash, log.BlockNumber, times[log.BlockNumber-start], new(big.Int).SetBytes(log.Data), log.Address.Hex(), logID(uint64(log.Index))))
		}
	}
	return page, nil
}
