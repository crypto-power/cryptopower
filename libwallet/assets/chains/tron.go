package chains

import (
	"context"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/btcsuite/btcd/btcutil/base58"
	"github.com/ethereum/go-ethereum/crypto"
	"github.com/fbsobreira/gotron-sdk/pkg/proto/core"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/anypb"
)

const tronUSDT = "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t"
const nileUSDT = "TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf"

func (c Client) tronToken() string {
	if c.testnet {
		return nileUSDT
	}
	return tronUSDT
}

const energyLimitSun = 40_000_000

func tronAddress(s string) ([]byte, error) {
	if len(s) != 34 {
		return nil, invalid
	}
	b, v, err := base58.CheckDecode(s)
	if err != nil || v != 0x41 || len(b) != 20 || strings.Trim(string(b), "\x00") == "" {
		return nil, invalid
	}
	return append([]byte{v}, b...), nil
}

// Retry rate-limited reads only. Never automatically resubmit a transfer.
func (c Client) tronRead(ctx context.Context, path string, in, out any) error {
	for attempt := 0; ; attempt++ {
		err := post(ctx, c.TRXURL+path, in, out)
		if err != rateLimited || attempt >= 2 {
			return err
		}
		select {
		case <-ctx.Done():
			return unavailable
		case <-time.After(time.Duration(attempt+1) * 2 * time.Second):
		}
	}
}

func (c Client) tronBalance(ctx context.Context, address string) (Balance, error) {
	a, err := tronAddress(address)
	if err != nil {
		return Balance{}, err
	}
	var acct struct {
		Balance              uint64
		Address, Error, Code string
	}
	if c.tronRead(ctx, "/wallet/getaccount", params{"address": address, "visible": true}, &acct) != nil || acct.Error != "" || acct.Code != "" || (acct.Address != "" && acct.Address != address) {
		return Balance{}, unavailable
	}
	var token struct {
		Result struct{ Result bool }
		Values []string `json:"constant_result"`
	}
	in := params{"owner_address": address, "contract_address": c.tronToken(), "function_selector": "balanceOf(address)", "parameter": fmt.Sprintf("%064x", a[1:]), "visible": true}
	if c.tronRead(ctx, "/wallet/triggerconstantcontract", in, &token) != nil || !token.Result.Result || len(token.Values) != 1 || len(token.Values[0]) != 64 {
		return Balance{}, unavailable
	}
	amount, err := strconv.ParseUint(token.Values[0], 16, 64)
	if err != nil {
		return Balance{}, unavailable
	}
	return Balance{format(acct.Balance, TRX), format(amount, USDT)}, nil
}

func (c Client) tronPrepare(ctx context.Context, r *Review, n uint64) error {
	from, err := tronAddress(r.From)
	if err != nil {
		return err
	}
	to, err := tronAddress(r.To)
	if err != nil || r.To == tronUSDT || r.To == nileUSDT {
		return invalid
	}
	var block struct {
		BlockID string
		Header  struct {
			Raw struct {
				Timestamp int64
				Number    uint64
			} `json:"raw_data"`
		} `json:"block_header"`
	}
	if c.tronRead(ctx, "/wallet/getblock", params{"detail": false}, &block) != nil {
		return unavailable
	}
	id, err := hex.DecodeString(block.BlockID)
	now := time.Now().UnixMilli()
	if err != nil || len(id) != 32 || binary.BigEndian.Uint64(id) != block.Header.Raw.Number || block.Header.Raw.Timestamp < now-60000 || block.Header.Raw.Timestamp > now+10000 {
		return unavailable
	}
	contract := &core.Transaction_Contract{}
	raw := &core.TransactionRaw{RefBlockBytes: id[6:8], RefBlockHash: id[8:16], Timestamp: now, Expiration: now + 90000, Contract: []*core.Transaction_Contract{contract}}
	if r.Asset == TRX {
		contract.Type = core.Transaction_Contract_TransferContract
		contract.Parameter, err = anypb.New(&core.TransferContract{OwnerAddress: from, ToAddress: to, Amount: int64(n)})
		r.Fee = "TRX bandwidth charges may apply. Sending to an inactive address also incurs account activation fees."
	} else {
		target, e := tronAddress(c.tronToken())
		if e != nil {
			return e
		}
		data := make([]byte, 68)
		copy(data, crypto.Keccak256([]byte("transfer(address,uint256)"))[:4])
		copy(data[16:36], to[1:])
		binary.BigEndian.PutUint64(data[60:], n)
		raw.FeeLimit = energyLimitSun
		contract.Type = core.Transaction_Contract_TriggerSmartContract
		contract.Parameter, err = anypb.New(&core.TriggerSmartContract{OwnerAddress: from, ContractAddress: target, Data: data})
		r.Fee = "Energy limit " + format(energyLimitSun, TRX) + " TRX plus bandwidth. Failed execution can consume fees."
	}
	if err != nil {
		return err
	}
	r.payload, err = proto.Marshal(raw)
	return err
}
func (c Client) tronSend(ctx context.Context, r *Review, key []byte) (Submission, error) {
	priv, err := crypto.ToECDSA(key)
	if err != nil {
		return Submission{}, err
	}
	defer priv.D.SetInt64(0)
	hash := sha256.Sum256(r.payload)
	sig, err := crypto.Sign(hash[:], priv)
	if err != nil {
		return Submission{}, err
	}
	var raw core.TransactionRaw
	if proto.Unmarshal(r.payload, &raw) != nil {
		return Submission{}, errors.New("invalid transaction")
	}
	wire, err := proto.Marshal(&core.Transaction{RawData: &raw, Signature: [][]byte{sig}})
	if err != nil {
		return Submission{}, err
	}
	var response struct {
		Result bool
		Txid   string
	}
	err = post(ctx, c.TRXURL+"/wallet/broadcasthex", params{"transaction": hex.EncodeToString(wire)}, &response)
	id := hex.EncodeToString(hash[:])
	return submitted(id, err == nil && response.Result && (response.Txid == "" || strings.EqualFold(response.Txid, id))), nil
}
