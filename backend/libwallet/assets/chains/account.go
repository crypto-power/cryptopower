// Package chains implements profile-backed Solana and TRON transfers.
package chains

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha512"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/btcsuite/btcd/btcutil/base58"
	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/ethereum/go-ethereum/crypto"
	"github.com/tyler-smith/go-bip39"
)

const (
	SOL  = "SOL"
	TRX  = "TRX"
	USDT = "USDT"
)

var rateLimited = errors.New("provider rate limit reached. Try again later")
var unavailable = errors.New("network request failed. Check connectivity and try again")
var invalid = errors.New("invalid network or wallet address")

// SLIP-0010 Ed25519 hardened derivation, m/44'/501'/0'/0'.
func solKey(seed []byte) ed25519.PrivateKey {
	mac := hmac.New(sha512.New, []byte("ed25519 seed"))
	mac.Write(seed)
	key := mac.Sum(nil)
	for _, i := range []uint32{44, 501, 0, 0} {
		mac = hmac.New(sha512.New, key[32:])
		mac.Write([]byte{0})
		mac.Write(key[:32])
		mac.Write(binary.BigEndian.AppendUint32(nil, i|1<<31))
		clear(key)
		key = mac.Sum(nil)
	}
	defer clear(key)
	return ed25519.NewKeyFromSeed(key[:32])
}

// The caller owns and clears the returned signing key.
func derive(words, chain string) (string, []byte, error) {
	seed, err := bip39.NewSeedWithErrorChecking(words, "")
	if err != nil {
		return "", nil, errors.New("invalid recovery phrase")
	}
	defer clear(seed)
	switch chain {
	case SOL:
		k := solKey(seed)
		return base58.Encode(k[32:]), k, nil
	case TRX:
		k, err := hdkeychain.NewMaster(seed, &chaincfg.MainNetParams)
		if err != nil {
			return "", nil, err
		}
		const h = hdkeychain.HardenedKeyStart
		for _, i := range []uint32{44 + h, 195 + h, h, 0, 0} {
			next, err := k.Derive(i)
			k.Zero()
			if err != nil {
				return "", nil, err
			}
			k = next
		}
		defer k.Zero()
		priv, err := k.ECPrivKey()
		if err != nil {
			return "", nil, err
		}
		defer priv.Zero()
		hash := crypto.Keccak256(priv.PubKey().SerializeUncompressed()[1:])
		return base58.CheckEncode(hash[12:], 0x41), priv.Serialize(), nil
	}
	return "", nil, invalid
}

func Address(words, chain string) (string, error) {
	address, key, err := derive(words, chain)
	clear(key)
	return address, err
}

type Client struct {
	SOLURL, TRXURL string
	testnet        bool
}

func Testnet() Client {
	return Client{SOLURL: "https://api.devnet.solana.com", TRXURL: "https://nile.trongrid.io", testnet: true}
}

// A test transfer must use a block reference from the intended cluster.
func (c Client) verifyTestNetwork(ctx context.Context, chain string) error {
	if !c.testnet {
		return nil
	}
	if chain == SOL {
		var hash string
		if err := c.rpc(ctx, "getGenesisHash", []any{}, &hash); err != nil {
			return err
		}
		if hash != "EtWTRABZaYq6iMfeYKouRu166VU2xqa1wcaWoxPkrZBG" {
			return invalid
		}
	} else {
		var block struct{ BlockID string }
		if err := c.tronRead(ctx, "/wallet/getblock", params{"id_or_num": "0", "detail": false}, &block); err != nil {
			return err
		}
		if block.BlockID != "0000000000000000d698d4192c56cb6be724a558448e2684802de4d6cd8690dc" {
			return invalid
		}
	}
	return nil
}

func Mainnet() Client {
	return Client{SOLURL: "https://api.mainnet-beta.solana.com", TRXURL: "https://api.trongrid.io"}
}

type params = map[string]any

func post(ctx context.Context, url string, in, out any) error {
	body, err := json.Marshal(in)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(body))
	if err != nil {
		return unavailable
	}
	req.Header.Set("Content-Type", "application/json")
	return fetch(req, out)
}
func fetch(req *http.Request, out any) error {
	client := http.Client{Timeout: 12 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := client.Do(req)
	if err != nil {
		return unavailable
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusTooManyRequests {
		return rateLimited
	}
	if resp.StatusCode != 200 {
		return unavailable
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil || json.Unmarshal(b, out) != nil {
		return unavailable
	}
	return nil
}

type Balance struct {
	Native string `json:"native"`
	Token  string `json:"usdt"`
}

func (c Client) Balances(ctx context.Context, chain, address string) (Balance, error) {
	switch chain {
	case SOL:
		return c.solBalance(ctx, address)
	case TRX:
		return c.tronBalance(ctx, address)
	}
	return Balance{}, invalid
}

func decimals(asset string) int {
	if asset == SOL {
		return 9
	}
	return 6
}
func format(n uint64, asset string) string {
	d := decimals(asset)
	s := fmt.Sprintf("%0*d", d+1, n)
	return strings.TrimRight(strings.TrimRight(s[:len(s)-d]+"."+s[len(s)-d:], "0"), ".")
}
func units(amount, asset string) (uint64, error) {
	d := decimals(asset)
	whole, frac, dot := strings.Cut(amount, ".")
	bad := fmt.Errorf("enter a positive amount with up to %d decimal places", d)
	if whole == "" || len(amount) > 32 || len(frac) > d || (dot && frac == "") {
		return 0, bad
	}
	for _, r := range whole + frac {
		if r < '0' || r > '9' {
			return 0, bad
		}
	}
	n, err := strconv.ParseUint(whole+frac+strings.Repeat("0", d-len(frac)), 10, 63)
	if err != nil || n == 0 {
		return 0, bad
	}
	return n, nil
}

type Review struct {
	Testnet bool   `json:"testnet"`
	ID      string `json:"id"`
	Chain   string `json:"chain"`
	Asset   string `json:"asset"`
	Amount  string `json:"amount"`
	From    string `json:"from"`
	To      string `json:"to"`
	Fee     string `json:"fee"`
	expires time.Time
	payload []byte
}

func (c Client) Prepare(ctx context.Context, chain, asset, from, to, amount string) (*Review, error) {
	if (chain != SOL && chain != TRX) || (asset != chain && asset != USDT) || from == to {
		return nil, invalid
	}
	n, err := units(amount, asset)
	if err != nil {
		return nil, err
	}
	if err := c.verifyTestNetwork(ctx, chain); err != nil {
		return nil, err
	}
	r := &Review{Testnet: c.testnet, ID: rand.Text(), Chain: chain, Asset: asset, Amount: format(n, asset), From: from, To: to, expires: time.Now().Add(45 * time.Second)}
	if chain == SOL {
		err = c.solPrepare(ctx, r, n)
	} else {
		err = c.tronPrepare(ctx, r, n)
	}
	if err != nil {
		return nil, err
	}
	return r, nil
}

type Submission struct {
	Hash  string `json:"hash"`
	State string `json:"state"`
}

func (c Client) Send(ctx context.Context, r *Review, words string) (Submission, error) {
	if r == nil || r.Testnet != c.testnet || len(r.payload) == 0 || time.Now().After(r.expires) {
		return Submission{}, errors.New("transfer expired. Review again")
	}
	address, key, err := derive(words, r.Chain)
	defer clear(key)
	if err != nil || address != r.From {
		return Submission{}, errors.New("sender does not match this profile")
	}
	if r.Chain == SOL {
		return c.solSend(ctx, r, key)
	}
	return c.tronSend(ctx, r, key)
}
func submitted(hash string, ok bool) Submission {
	if !ok {
		return Submission{hash, "Submission unconfirmed. Check this transaction ID before retrying."}
	}
	return Submission{hash, "Submitted. Check the transaction ID for confirmation."}
}
