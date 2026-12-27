package flutterbridge

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"sort"
	"strings"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"golang.org/x/sync/errgroup"
)

const instantKey = "instantWallet"
const instantGap = 20
const instantMaxValue int64 = 84_000_000 * 100_000_000

var errInstantNetwork = errors.New("Instant wallets require mainnet")
var errExplorer = errors.New("could not verify explorer data • try refreshing later")

func isInstant(a w.Asset) bool { return a.ReadBoolConfigValueForKey(instantKey, false) }
func configureInstant(a w.Asset, enabled bool) error {
	if !enabled {
		return nil
	}
	a.SaveUserConfigValue(w.AutoSyncConfigKey, false)
	a.SaveUserConfigValue(instantKey, true)
	if !isInstant(a) {
		return errors.New("wallet saved but could not enable Instant mode")
	}
	return nil
}

type explorer struct {
	base   string
	decred bool
}

func explorerFor(a w.Asset) (explorer, error) {
	if a.NetType() != utils.Mainnet {
		return explorer{}, errInstantNetwork
	}
	switch a.GetAssetType() {
	case utils.BTCWalletAsset:
		return explorer{"https://blockstream.info/api", false}, nil
	case utils.LTCWalletAsset:
		return explorer{"https://litecoinspace.org/api", false}, nil
	case utils.DCRWalletAsset:
		return explorer{"https://dcrdata.decred.org/insight/api", true}, nil
	}
	return explorer{}, errInstantNetwork
}

// Never follow a redirect with a wallet address or signed transaction. Keep
// provider responses and request URLs out of errors returned to the UI.
func (e explorer) request(ctx context.Context, path string, body []byte, out any) error {
	method := http.MethodGet
	if body != nil {
		method = http.MethodPost
	}
	req, err := http.NewRequestWithContext(ctx, method, e.base+path, bytes.NewReader(body))
	if err != nil {
		return errExplorer
	}
	if body != nil {
		typ := "text/plain"
		if e.decred {
			typ = "application/json"
		}
		req.Header.Set("Content-Type", typ)
	}
	client := http.Client{Timeout: 15 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := client.Do(req)
	if err != nil {
		return errExplorer
	}
	defer resp.Body.Close()
	if resp.StatusCode/100 != 2 {
		return errExplorer
	}
	const limit = 8 << 20
	data, err := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if err != nil || len(data) > limit || len(data) == 0 {
		return errExplorer
	}
	if dst, ok := out.(*string); ok {
		*dst = strings.TrimSpace(string(data))
		return nil
	}
	if json.Unmarshal(data, out) != nil {
		return errExplorer
	}
	return nil
}

type instantPath struct {
	branch, index uint32
	address       string
}
type instantCoin struct {
	instantPath
	hash  string
	n     uint32
	value int64
}
type instantActivity struct {
	Hash   string `json:"txid"`
	Status struct {
		Time int64 `json:"block_time"`
	} `json:"status"`
}
type instantRow struct {
	history []instantActivity
	coins   []instantCoin
	pending int64
}
type instantSnapshot struct {
	receive, change    string
	history            []instantActivity
	coins              []instantCoin
	confirmed, pending int64
}

func (e explorer) address(ctx context.Context, p instantPath) (instantRow, error) {
	var row instantRow
	path := "/address/" + p.address
	if e.decred {
		path = "/addr/" + p.address
		var info struct {
			AddrStr                               string
			Transactions                          []string
			TxApperances, UnconfirmedTxApperances int
		}
		if e.request(ctx, path+"?from=0&to=25", nil, &info) != nil || info.AddrStr != p.address {
			return row, errExplorer
		}
		for _, h := range info.Transactions {
			row.history = append(row.history, instantActivity{Hash: h})
		}
		if len(row.history) == 0 && info.TxApperances+info.UnconfirmedTxApperances > 0 {
			return row, errExplorer
		}
	} else if e.request(ctx, path+"/txs", nil, &row.history) != nil || row.history == nil {
		return row, errExplorer
	}
	if len(row.history) == 0 {
		return row, nil
	}
	for _, tx := range row.history {
		if !validTxID(tx.Hash) {
			return row, errExplorer
		}
	}
	var coins []struct {
		TxID                        string
		Vout                        *uint32
		Value, Atoms, Confirmations int64
		Status                      struct{ Confirmed bool }
	}
	if e.request(ctx, path+"/utxo", nil, &coins) != nil || coins == nil {
		return row, errExplorer
	}
	for _, u := range coins {
		value, confirmed := u.Value, u.Status.Confirmed
		if e.decred {
			value, confirmed = u.Atoms, u.Confirmations > 0
		}
		if !validTxID(u.TxID) || u.Vout == nil || value < 0 || value > instantMaxValue-row.pending {
			return row, errExplorer
		}
		if value == 0 {
			continue
		}
		if confirmed {
			row.coins = append(row.coins, instantCoin{p, u.TxID, *u.Vout, value})
		} else {
			row.pending += value
		}
	}
	return row, nil
}

// Discover account zero independently on both branches. Stop on a complete
// unused gap. Never return a partial balance on timeouts or excessive scans.
func (e explorer) scan(ctx context.Context, a w.Asset) (instantSnapshot, error) {
	var snap instantSnapshot
	seen, spent := map[string]bool{}, map[string]bool{}
	for branch := uint32(0); branch < 2; branch++ {
		gap := 0
		next := ""
		for index := uint32(0); gap < instantGap; {
			if index >= 200 {
				return snap, errors.New("address scan limit reached • restore using SPV for full discovery")
			}
			rows := make([]instantRow, instantGap-gap)
			paths := make([]instantPath, len(rows))
			for i := range paths {
				addr, err := instantAddress(ctx, a, branch, index)
				if err != nil {
					return snap, err
				}
				paths[i] = instantPath{branch, index, addr}
				index++
			}
			g, groupCtx := errgroup.WithContext(ctx)
			g.SetLimit(4)
			for i, p := range paths {
				g.Go(func() error { r, err := e.address(groupCtx, p); rows[i] = r; return err })
			}
			if err := g.Wait(); err != nil {
				return snap, err
			}
			for i, r := range rows {
				if len(r.history) == 0 {
					if gap == 0 {
						next = paths[i].address
					}
					gap++
					continue
				}
				gap = 0
				for _, tx := range r.history {
					if !seen[tx.Hash] {
						snap.history = append(snap.history, tx)
						seen[tx.Hash] = true
					}
				}
				if r.pending > instantMaxValue-snap.pending {
					return snap, errExplorer
				}
				snap.pending += r.pending
				for _, c := range r.coins {
					id := fmt.Sprintf("%s:%d", c.hash, c.n)
					if spent[id] || c.value > instantMaxValue-snap.confirmed {
						return snap, errExplorer
					}
					spent[id] = true
					snap.coins = append(snap.coins, c)
					snap.confirmed += c.value
				}
			}
		}
		if branch == 0 {
			snap.receive = next
		} else {
			snap.change = next
		}
	}
	sort.SliceStable(snap.history, func(i, j int) bool { return snap.history[i].Status.Time > snap.history[j].Status.Time })
	return snap, nil
}

func (e explorer) raw(ctx context.Context, hash string) ([]byte, error) {
	var raw string
	if e.decred {
		var data struct{ RawTx string }
		if e.request(ctx, "/rawtx/"+hash, nil, &data) != nil {
			return nil, errExplorer
		}
		raw = data.RawTx
	} else if e.request(ctx, "/tx/"+hash+"/hex", nil, &raw) != nil {
		return nil, errExplorer
	}
	tx, err := hex.DecodeString(raw)
	if err != nil || len(tx) == 0 {
		return nil, errExplorer
	}
	return tx, nil
}

func (e explorer) publish(ctx context.Context, raw []byte, hash string) error {
	var got string
	encoded := hex.EncodeToString(raw)
	if e.decred {
		body, _ := json.Marshal(object{"rawtx": encoded})
		var result struct{ TxID string }
		if e.request(ctx, "/tx/send", body, &result) == nil {
			got = result.TxID
		}
	} else if e.request(ctx, "/tx", []byte(encoded), &got) != nil {
		got = ""
	}
	if got != hash {
		return fmt.Errorf("broadcast status unknown for %s, check history before retrying", hash)
	}
	return nil
}
