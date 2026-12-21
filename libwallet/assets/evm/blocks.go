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

func (n Network) nativeRows(ctx context.Context, addr common.Address, height uint64) ([]Transfer, int64, error) {
	var block rpcBlock
	if n.call(ctx, "eth_getBlockByNumber", []any{hexutil.EncodeUint64(height), true}, &block) != nil || block.Number == nil || uint64(*block.Number) != height || block.Transactions == nil {
		return nil, 0, errRPC
	}
	var rows []Transfer
	when := int64(block.Timestamp)
	for _, tx := range block.Transactions {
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
			return nil, 0, errRPC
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
	return rows, when, nil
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
	count := min(uint64(16), end+1)
	start := end - count + 1
	page := HistoryPage{Oldest: &start}
	if start > 0 {
		page.Next = &Cursor{Before: &start}
	}
	native := make([][]Transfer, count)
	times := make([]int64, count)
	group, ctx := errgroup.WithContext(ctx)
	group.SetLimit(4)
	for i := range count {
		group.Go(func() error {
			var err error
			native[i], times[i], err = n.nativeRows(ctx, addr, start+i)
			return err
		})
	}
	var logs [2][]types.Log
	sig := crypto.Keccak256Hash([]byte("Transfer(address,address,uint256)"))
	account := common.BytesToHash(addr.Bytes())
	contracts := make([]string, 0, len(n.Tokens))
	for _, t := range n.Tokens {
		contracts = append(contracts, t.Contract)
	}
	for i, topics := range [][]any{{sig, account}, {sig, nil, account}} {
		group.Go(func() error {
			if len(contracts) == 0 {
				return nil
			}
			filter := map[string]any{"address": contracts, "topics": topics, "fromBlock": hexutil.EncodeUint64(start), "toBlock": hexutil.EncodeUint64(end)}
			return n.call(ctx, "eth_getLogs", []any{filter}, &logs[i])
		})
	}
	if err := group.Wait(); err != nil {
		return HistoryPage{}, err
	}
	for _, rows := range native {
		page.Rows = append(page.Rows, rows...)
	}
	for i, list := range logs {
		for _, log := range list {
			if log.Removed || len(log.Topics) != 3 || log.Topics[0] != sig || len(log.Data) != 32 || log.BlockNumber < start || log.BlockNumber > end {
				continue
			}
			from, to := common.BytesToAddress(log.Topics[1][:]), common.BytesToAddress(log.Topics[2][:])
			if (i == 0 && from != addr) || (i == 1 && (to != addr || from == addr)) {
				continue
			}
			page.Rows = append(page.Rows, n.transfer(addr, from, to, log.TxHash, log.BlockNumber, times[log.BlockNumber-start], new(big.Int).SetBytes(log.Data), log.Address.Hex(), logID(uint64(log.Index))))
		}
	}
	return page, nil
}
