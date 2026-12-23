package chains

import (
	"context"
	"encoding/hex"
	"errors"
	"net/http"
	"strconv"
	"strings"

	sol "github.com/gagliardetto/solana-go"
)

// Activity is public transaction metadata. Signatures alone do not establish
// ownership of a transfer or its amount, so those fields can be absent.
type Activity struct {
	Hash      string `json:"hash"`
	Time      int64  `json:"time"`
	Label     string `json:"label"`
	State     string `json:"state"`
	Direction string `json:"direction,omitempty"`
	To        string `json:"to,omitempty"`
}

func (c Client) History(ctx context.Context, chain, address string) ([]Activity, error) {
	switch chain {
	case SOL:
		owner, err := solWallet(address)
		if err != nil {
			return nil, err
		}
		account, _, err := sol.FindAssociatedTokenAddress(owner, c.solMint())
		if err != nil {
			return nil, err
		}
		var result []Activity
		seen := map[string]bool{}
		for _, key := range []string{account.String(), address} {
			var rows []struct {
				Signature          string
				BlockTime          int64
				Err                any
				ConfirmationStatus string
			}
			if err := c.rpc(ctx, "getSignaturesForAddress", []any{key, params{"limit": 100, "commitment": "confirmed"}}, &rows); err != nil {
				return nil, err
			}
			for _, r := range rows {
				if r.Signature == "" || seen[r.Signature] {
					continue
				}
				seen[r.Signature] = true
				label := "Solana activity"
				if key != address {
					label = "USDT account activity"
				}
				state := r.ConfirmationStatus
				if r.Err != nil {
					state = "Failed"
				}
				result = append(result, Activity{Hash: r.Signature, Time: r.BlockTime, State: state, Label: label})
			}
		}
		return result, nil
	case TRX:
		return c.tronHistory(ctx, address)
	}
	return nil, invalid
}

func (c Client) tronHistory(ctx context.Context, address string) ([]Activity, error) {
	raw, err := tronAddress(address)
	if err != nil {
		return nil, err
	}
	owner := hex.EncodeToString(raw)
	var result []Activity
	for _, path := range []string{"?", "/trc20?contract_address=" + c.tronToken() + "&"} {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.TRXURL+"/v1/accounts/"+address+"/transactions"+path+"only_confirmed=true&limit=100", nil)
		if err != nil {
			return nil, err
		}
		var reply struct {
			Success bool
			Data    []struct {
				ID                    string `json:"transaction_id"`
				TxID                  string `json:"txID"`
				BlockTime             int64  `json:"block_timestamp"`
				From, To, Value, Type string
				Token                 struct{ Address string } `json:"token_info"`
				Ret                   []struct{ ContractRet string }
				Raw                   struct {
					Contract []struct {
						Type      string
						Parameter struct {
							Value struct {
								From   string `json:"owner_address"`
								To     string `json:"to_address"`
								Amount uint64
							}
						}
					}
				} `json:"raw_data"`
			}
		}
		if err := fetch(req, &reply); err != nil {
			return nil, err
		}
		if !reply.Success {
			return nil, errors.New("TRON history unavailable")
		}
		for _, r := range reply.Data {
			a := Activity{Time: r.BlockTime / 1000, State: "Confirmed"}
			if path == "?" {
				a.Hash = r.TxID
				a.Label = "TRON activity"
				if len(r.Ret) > 0 && r.Ret[0].ContractRet != "SUCCESS" {
					a.State = "Failed"
				}
				if len(r.Raw.Contract) == 1 && r.Raw.Contract[0].Type == "TransferContract" {
					v := r.Raw.Contract[0].Parameter.Value
					a.Label = format(v.Amount, TRX) + " TRX"
					if strings.EqualFold(v.From, owner) {
						a.Direction = "Sent"
					} else if strings.EqualFold(v.To, owner) {
						a.Direction = "Received"
					}
				}
			} else {
				if r.Token.Address != c.tronToken() || !strings.EqualFold(r.Type, "transfer") {
					continue
				}
				a.Hash = r.ID
				a.Label = "USDT transfer"
				if n, e := strconv.ParseUint(r.Value, 10, 64); e == nil {
					a.Label = format(n, USDT) + " USDT"
				}
				if r.From == address {
					a.Direction = "Sent"
				} else if r.To == address {
					a.Direction = "Received"
				} else {
					continue
				}
			}
			if a.Hash != "" {
				result = append(result, a)
			}
		}
	}
	return result, nil
}
