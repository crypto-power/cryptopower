package evm

import (
	"context"
	"encoding/json"
	"errors"
	"math/big"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"github.com/ethereum/go-ethereum/common"
)

// Transfer contains only public metadata. Each ERC-20 log and internal
// transfer has a distinct event ID within its parent transaction.
type Transfer struct {
	Replaces  string      `json:"replaces,omitempty"`
	ChainID   int64       `json:"chainId"`
	Hash      common.Hash `json:"hash"`
	Label     string      `json:"label"`
	State     string      `json:"state"`
	From      string      `json:"from,omitempty"`
	To        string      `json:"to,omitempty"`
	Contract  string      `json:"contract,omitempty"`
	Event     string      `json:"event,omitempty"`
	Block     uint64      `json:"block,omitempty"`
	Time      int64       `json:"time,omitempty"`
	Fee       string      `json:"fee,omitempty"`
	Direction string      `json:"direction,omitempty"`
}

func (v Vault) historyFile() string { return filepath.Join(filepath.Dir(v.File), "outgoing.json") }

func (v Vault) History() ([]Transfer, error) {
	var rows []Transfer
	data, err := os.ReadFile(v.historyFile())
	if errors.Is(err, os.ErrNotExist) {
		return []Transfer{}, nil
	}
	if err != nil || json.Unmarshal(data, &rows) != nil {
		return nil, errors.New("cannot load transfer history")
	}
	return rows, nil
}

func (v Vault) Remember(tx Transfer) error {
	rows, err := v.History()
	if err != nil {
		return err
	}
	found := false
	for i, row := range rows {
		if tx.ChainID == row.ChainID && tx.Hash == row.Hash && row.Event == "" {
			rows[i].State = tx.State
			if tx.State == "Mined" || tx.State == "Failed" {
				for j, prior := range rows {
					if prior.ChainID == row.ChainID && row.Replaces == prior.Hash.Hex() {
						rows[j].State = "Replaced"
					}
				}
			}
			found = true
		}
	}
	if !found {
		if tx.Label == "" {
			return nil
		}
		rows = append([]Transfer{tx}, rows...)
	}
	return writeJSON(v.historyFile(), rows, false)
}

type Cursor struct {
	Before *uint64           `json:"before,omitempty"`
	Pages  map[string]string `json:"pages,omitempty"`
}
type HistoryPage struct {
	Newest     *uint64    `json:"newest,omitempty"`
	ListedOnly bool       `json:"listedOnly,omitempty"`
	Rows       []Transfer `json:"rows"`
	Next       *Cursor    `json:"next"`
	Oldest     *uint64    `json:"oldest,omitempty"`
}

func (n Network) Activity(ctx context.Context, addr common.Address, cursor *Cursor) (HistoryPage, error) {
	if err := n.check(ctx); err != nil {
		return HistoryPage{}, err
	}
	page, err := n.activityPage(ctx, addr, cursor)
	if err == nil && cursor == nil && len(n.Tokens) > 0 {
		n.addDeposits(ctx, addr, &page)
	}
	return page, err
}

func (n Network) activityPage(ctx context.Context, addr common.Address, cursor *Cursor) (HistoryPage, error) {
	if n.Explorer != "" && (cursor == nil || cursor.Before == nil) {
		page, err := n.indexed(ctx, addr, cursor)
		// Never discard an indexer's pagination cursor on an older-page error.
		if err == nil || cursor != nil || ctx.Err() != nil {
			return page, err
		}
	}
	return n.blocks(ctx, addr, cursor)
}

func (n Network) transfer(addr, from, to common.Address, hash common.Hash, block uint64, when int64, value *big.Int, contract string, event string) Transfer {
	row := Transfer{ChainID: n.ID, Hash: hash, From: from.Hex(), To: to.Hex(), State: "Mined", Time: when, Block: block, Contract: contract, Event: event, Direction: "Received"}
	if from == addr {
		row.Direction = "Sent"
		if to == addr {
			row.Direction = "Self"
		}
	}
	asset := contract
	if asset == "" {
		asset = n.Symbol
	}
	if token, ok := n.token(asset); ok {
		row.Label = format(value, token.Decimals) + " " + token.Symbol
		if token.Custom {
			row.Label += " (custom)"
		}
	} else {
		row.Label = value.String() + " raw units (unlisted token)"
	}
	if value.Sign() == 0 && contract == "" {
		row.Label = "Contract call"
	}
	return row
}

func (v Vault) MergeHistory(page []Transfer) ([]Transfer, error) {
	rows, err := v.History()
	if err != nil {
		return nil, err
	}
	type key struct {
		chain int64
		hash  common.Hash
		event string
	}
	entries := make(map[key]Transfer)
	for _, row := range append(rows, page...) {
		k := key{row.ChainID, row.Hash, row.Event}
		if previous, found := entries[k]; found && row.Replaces == "" {
			row.Replaces = previous.Replaces
		}
		entries[k] = row
	}
	for k, row := range entries {
		if row.Replaces != "" && (row.State == "Mined" || row.State == "Failed") {
			id := key{k.chain, common.HexToHash(row.Replaces), ""}
			if old, ok := entries[id]; ok {
				old.State = "Replaced"
				entries[id] = old
			}
		}
	}
	// A token send may be represented by a local pending row, an outer
	// contract invocation and several Transfer events. Keep each log once.
	for k, row := range entries {
		if !strings.HasPrefix(row.Event, "log-") {
			continue
		}
		base := key{k.chain, k.hash, ""}
		outer, ok := entries[base]
		if !ok || outer.State == "Failed" || (outer.Contract == "" && outer.Label != "Contract call" && outer.Block != 0) {
			continue
		}
		if outer.Fee != "" {
			row.Fee = outer.Fee
			entries[k] = row
		}
		delete(entries, base)
	}
	rows = make([]Transfer, 0, len(entries))
	for _, row := range entries {
		rows = append(rows, row)
	}
	sort.Slice(rows, func(i, j int) bool {
		a, b := rows[i], rows[j]
		if a.Time != b.Time {
			return a.Time > b.Time
		}
		if a.Block != b.Block {
			return a.Block > b.Block
		}
		if a.Hash != b.Hash {
			return a.Hash.Hex() > b.Hash.Hex()
		}
		return a.Event > b.Event
	})
	return rows, writeJSON(v.historyFile(), rows, false)
}

func logID(index uint64) string { return "log-" + strconv.FormatUint(index, 10) }
