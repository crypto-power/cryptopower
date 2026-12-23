// Package evm manages a dedicated Ethereum-compatible account. No existing
// BTC, LTC or Decred wallet material is used to derive this account.
package evm

import (
	"crypto/ecdsa"
	"crypto/rand"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"

	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/crypto"
	bip39 "github.com/tyler-smith/go-bip39"
	"golang.org/x/crypto/argon2"
	"golang.org/x/crypto/chacha20poly1305"
)

// Vault is a single encrypted account per application network.
type Vault struct{ File string }

type record struct {
	Version                 int
	Address                 common.Address
	Salt, Nonce, Ciphertext []byte
	Verified                bool
}

func (v Vault) load() (*record, error) {
	b, err := os.ReadFile(v.File)
	if err != nil {
		return nil, err
	}
	var r record
	if json.Unmarshal(b, &r) != nil || r.Version != 1 || len(r.Salt) != 16 || len(r.Nonce) != 24 || len(r.Ciphertext) < 17 || r.Address == (common.Address{}) {
		return nil, errors.New("invalid EVM account file")
	}
	return &r, nil
}

func (v Vault) Account() (common.Address, bool, error) {
	r, err := v.load()
	if errors.Is(err, os.ErrNotExist) {
		return common.Address{}, false, nil
	}
	if err != nil {
		return common.Address{}, false, errors.New("cannot read EVM account")
	}
	return r.Address, r.Verified, nil
}

// Derive the first Ethereum account using m/44'/60'/0'/0/0.
// Bitcoin network parameters only select extended-key serialization.
func derive(words string) (*ecdsa.PrivateKey, error) {
	seed, err := bip39.NewSeedWithErrorChecking(words, "")
	if err != nil {
		return nil, errors.New("invalid English BIP39 recovery phrase")
	}
	defer clear(seed)
	k, err := hdkeychain.NewMaster(seed, &chaincfg.MainNetParams)
	if err != nil {
		return nil, err
	}
	const h = hdkeychain.HardenedKeyStart
	for _, index := range []uint32{44 + h, 60 + h, h, 0, 0} {
		next, err := k.Derive(index)
		k.Zero()
		if err != nil {
			return nil, err
		}
		k = next
	}
	defer k.Zero()
	priv, err := k.ECPrivKey()
	if err != nil {
		return nil, err
	}
	defer priv.Zero()
	raw := priv.Serialize()
	defer clear(raw)
	return crypto.ToECDSA(raw)
}

func writeJSON(file string, r any, create bool) error {
	dir := filepath.Dir(file)
	if err := os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, ".evm-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(r)
	if err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	if create {
		return publishNew(f.Name(), file)
	}
	return os.Rename(f.Name(), file)
}

func (r *record) crypt(password string, plain []byte) ([]byte, error) {
	key := argon2.IDKey([]byte(password), r.Salt, 3, 64*1024, 2, 32)
	defer clear(key)
	box, err := chacha20poly1305.NewX(key)
	if err != nil {
		return nil, err
	}
	if plain != nil {
		return box.Seal(nil, r.Nonce, plain, r.Address[:]), nil
	}
	return box.Open(nil, r.Nonce, r.Ciphertext, r.Address[:])
}

func (v Vault) Create(password, phrase string, restore bool) error {
	if len([]rune(strings.TrimSpace(password))) < 10 {
		return errors.New("use a spending password of at least 10 characters")
	}
	if _, err := os.Stat(v.File); !errors.Is(err, os.ErrNotExist) {
		return errors.New("cannot overwrite an EVM account")
	}
	words := strings.Join(strings.Fields(phrase), " ")
	if restore {
		if !bip39.IsMnemonicValid(words) {
			return errors.New("invalid English BIP39 recovery phrase")
		}
	} else {
		if phrase != "" {
			return errors.New("use restore for an existing recovery phrase")
		}
		entropy, err := bip39.NewEntropy(256)
		if err != nil {
			return err
		}
		defer clear(entropy)
		words, err = bip39.NewMnemonic(entropy)
		if err != nil {
			return err
		}
	}
	priv, err := derive(words)
	if err != nil {
		return err
	}

	r := &record{Version: 1, Address: crypto.PubkeyToAddress(priv.PublicKey), Salt: make([]byte, 16), Nonce: make([]byte, 24), Verified: restore}
	rand.Read(r.Salt)
	rand.Read(r.Nonce)
	plain := []byte(words)
	defer clear(plain)
	r.Ciphertext, err = r.crypt(password, plain)
	if err != nil {
		return err
	}
	if err := writeJSON(v.File, r, true); err != nil {
		if errors.Is(err, os.ErrExist) {
			return errors.New("cannot overwrite an EVM account")
		}
		if errors.Is(err, os.ErrPermission) {
			return errors.New("permission denied saving EVM account in app storage")
		}
		return errors.New("could not store EVM account")
	}
	return nil
}

func (v Vault) Seed(password string) (string, error) {
	r, err := v.load()
	if err != nil {
		return "", errors.New("cannot read EVM account")
	}
	data, err := r.crypt(password, nil)
	if err != nil {
		return "", errors.New("incorrect spending password or damaged account")
	}
	defer clear(data)
	return string(data), nil
}

func (v Vault) Verify(password, phrase string) (bool, error) {
	r, err := v.load()
	if err != nil {
		return false, errors.New("cannot read EVM account")
	}
	data, err := r.crypt(password, nil)
	if err != nil {
		return false, errors.New("could not unlock account")
	}
	defer clear(data)
	if subtle.ConstantTimeCompare(data, []byte(strings.Join(strings.Fields(phrase), " "))) != 1 {
		return false, nil
	}
	if !r.Verified {
		r.Verified = true
		if writeJSON(v.File, r, false) != nil {
			return false, errors.New("could not save backup status")
		}
	}
	return true, nil
}

// MatchesAddress checks for a duplicate account without opening an existing vault.
func MatchesAddress(words string, address common.Address) bool {
	key, err := derive(words)
	if err != nil {
		return false
	}
	defer key.D.SetInt64(0)
	return crypto.PubkeyToAddress(key.PublicKey) == address
}
