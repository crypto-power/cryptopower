package evm

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net/http"
	"net/url"
	"strconv"
	"time"

	"github.com/ethereum/go-ethereum/common"
	"golang.org/x/sync/errgroup"
)

type indexedEntry struct {
	Hash            common.Hash
	TransactionHash common.Hash `json:"transaction_hash"`
	From, To        struct{ Hash common.Address }
	Value, Status   string
	Success         bool
	Timestamp       *time.Time
	Block           uint64 `json:"block_number"`
	Fee             struct{ Value string }
	Index           uint64
	Log             uint64 `json:"log_index"`
	Token           struct {
		Address common.Address `json:"address_hash"`
		Type    string
	}
	Total json.RawMessage
}

var errIndex = errors.New("history provider unavailable or returned incomplete data. Retry later")

func (n Network) indexPage(ctx context.Context, addr common.Address, kind, params string) ([]Transfer, string, error) {
	query, err := url.ParseQuery(params)
	if err != nil || len(params) > 2048 {
		return nil, "", errIndex
	}
	if kind == "token-transfers" {
		query.Set("type", "ERC-20")
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, n.Explorer+"/api/v2/addresses/"+addr.Hex()+"/"+kind+"?"+query.Encode(), nil)
	if err != nil {
		return nil, "", errIndex
	}
	res, err := rpcHTTP.Do(req)
	if err != nil {
		return nil, "", errIndex
	}
	defer res.Body.Close()
	var page struct {
		Items []indexedEntry
		Next  map[string]json.RawMessage `json:"next_page_params"`
	}
	if res.StatusCode != 200 || json.NewDecoder(io.LimitReader(res.Body, 8<<20)).Decode(&page) != nil || page.Items == nil {
		return nil, "", errIndex
	}
	next := url.Values{}
	for k, v := range page.Next {
		var s string
		if json.Unmarshal(v, &s) != nil {
			s = string(v)
		}
		next.Set(k, s)
	}
	var rows []Transfer
	for _, e := range page.Items {
		if e.From.Hash != addr && e.To.Hash != addr {
			continue
		}
		hash := e.TransactionHash
		contract, event := "", ""
		switch kind {
		case "transactions":
			hash = e.Hash
		case "internal-transactions":
			if e.Value == "0" || e.Index == 0 {
				continue
			}
			event = "internal-" + strconv.FormatUint(e.Index, 10)
		case "token-transfers":
			if e.Token.Type != "ERC-20" {
				continue
			}
			var total struct{ Value string }
			if json.Unmarshal(e.Total, &total) != nil || e.Token.Address == (common.Address{}) {
				return nil, "", errIndex
			}
			e.Value = total.Value
			contract = e.Token.Address.Hex()
			event = logID(e.Log)
		}
		value, ok := new(big.Int).SetString(e.Value, 10)
		if !ok || value.Sign() < 0 || value.BitLen() > 256 || hash == (common.Hash{}) {
			return nil, "", errIndex
		}
		var when int64
		if e.Timestamp != nil {
			when = e.Timestamp.Unix()
		}
		row := n.transfer(addr, e.From.Hash, e.To.Hash, hash, e.Block, when, value, contract, event)
		if e.Block == 0 {
			row.State = "Pending"
		} else if e.Status == "error" || (kind == "internal-transactions" && !e.Success) {
			row.State = "Failed"
		}
		if fee, ok := new(big.Int).SetString(e.Fee.Value, 10); ok && fee.Sign() >= 0 && fee.BitLen() <= 256 {
			row.Fee = format(fee, 18) + " " + n.Symbol
		}
		rows = append(rows, row)
	}
	return rows, next.Encode(), nil
}

func (n Network) indexed(ctx context.Context, addr common.Address, cursor *Cursor) (HistoryPage, error) {
	kinds := []string{"transactions", "token-transfers", "internal-transactions"}
	var results [3][]Transfer
	var next [3]string
	group, ctx := errgroup.WithContext(ctx)
	for i, kind := range kinds {
		var params string
		if cursor != nil {
			params = cursor.Pages[kind]
			if params == "" {
				continue
			}
		}
		group.Go(func() error {
			var err error
			results[i], next[i], err = n.indexPage(ctx, addr, kind, params)
			return err
		})
	}
	if err := group.Wait(); err != nil {
		return HistoryPage{}, err
	}
	var page HistoryPage
	for i, kind := range kinds {
		page.Rows = append(page.Rows, results[i]...)
		if next[i] != "" {
			if page.Next == nil {
				page.Next = &Cursor{Pages: map[string]string{}}
			}
			page.Next.Pages[kind] = next[i]
		}
	}
	return page, nil
}
