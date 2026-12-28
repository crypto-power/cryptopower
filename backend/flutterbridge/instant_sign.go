package flutterbridge

import (
	"bytes"
	"context"
	"errors"

	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/btcsuite/btcwallet/waddrmgr"
	"github.com/btcsuite/btcwallet/walletdb"
	"github.com/crypto-power/cryptopower/libwallet/assets/btc"
	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	"github.com/crypto-power/cryptopower/libwallet/assets/ltc"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	lm "github.com/dcrlabs/ltcwallet/waddrmgr"
	ldb "github.com/dcrlabs/ltcwallet/walletdb"
	dh "github.com/decred/dcrd/chaincfg/chainhash"
	dc "github.com/decred/dcrd/chaincfg/v3"
	"github.com/decred/dcrd/dcrec"
	ds "github.com/decred/dcrd/txscript/v4"
	"github.com/decred/dcrd/txscript/v4/sign"
	"github.com/decred/dcrd/txscript/v4/stdaddr"
	dw "github.com/decred/dcrd/wire"
	lc "github.com/ltcsuite/ltcd/chaincfg"
	"github.com/ltcsuite/ltcd/ltcutil"
	ls "github.com/ltcsuite/ltcd/txscript"
)

// Use the same scope as the persisted wallet (including legacy LTC coin 0).
// Deriving for discovery must not advance the wallet's receive cursor.
func bitcoinChild(a *btc.Asset, branch, index uint32) (waddrmgr.ManagedPubKeyAddress, error) {
	wallet := a.Internal().BTC
	mgr, err := wallet.Manager.FetchScopedKeyManager(btc.GetScope())
	if err != nil {
		return nil, err
	}
	var key waddrmgr.ManagedAddress
	err = walletdb.View(wallet.Database(), func(tx walletdb.ReadTx) error {
		var err error
		key, err = mgr.DeriveFromKeyPath(tx.ReadBucket([]byte("waddrmgr")), waddrmgr.DerivationPath{Branch: branch, Index: index})
		return err
	})
	if err != nil {
		return nil, err
	}
	pub, ok := key.(waddrmgr.ManagedPubKeyAddress)
	if !ok {
		return nil, errExplorer
	}
	return pub, nil
}
func litecoinChild(a *ltc.Asset, branch, index uint32) (lm.ManagedPubKeyAddress, error) {
	wallet := a.Internal().LTC
	mgr, err := wallet.Manager.FetchScopedKeyManager(a.Scope())
	if err != nil {
		return nil, err
	}
	var key lm.ManagedAddress
	err = ldb.View(wallet.Database(), func(tx ldb.ReadTx) error {
		var err error
		key, err = mgr.DeriveFromKeyPath(tx.ReadBucket([]byte("waddrmgr")), lm.DerivationPath{Branch: branch, Index: index})
		return err
	})
	if err != nil {
		return nil, err
	}
	pub, ok := key.(lm.ManagedPubKeyAddress)
	if !ok {
		return nil, errExplorer
	}
	return pub, nil
}

func instantAddress(ctx context.Context, a w.Asset, branch, index uint32) (string, error) {
	switch v := a.(type) {
	case *btc.Asset:
		k, err := bitcoinChild(v, branch, index)
		if err != nil {
			return "", err
		}
		return k.Address().EncodeAddress(), nil
	case *ltc.Asset:
		k, err := litecoinChild(v, branch, index)
		if err != nil {
			return "", err
		}
		return k.Address().EncodeAddress(), nil
	case *dcr.Asset:
		addr, err := v.Internal().DCR.AddressAtIdx(ctx, 0, branch, index)
		if err != nil {
			return "", err
		}
		return addr.String(), nil
	}
	return "", errInstantNetwork
}

func paymentScript(a w.Asset, address string) ([]byte, error) {
	invalid := errors.New("invalid mainnet destination address")
	switch a.(type) {
	case *btc.Asset:
		addr, err := btcutil.DecodeAddress(address, &chaincfg.MainNetParams)
		if err != nil || !addr.IsForNet(&chaincfg.MainNetParams) {
			return nil, invalid
		}
		return txscript.PayToAddrScript(addr)
	case *ltc.Asset:
		addr, err := ltcutil.DecodeAddress(address, &lc.MainNetParams)
		if err != nil || !addr.IsForNet(&lc.MainNetParams) {
			return nil, invalid
		}
		return ls.PayToAddrScript(addr)
	case *dcr.Asset:
		addr, err := stdaddr.DecodeAddress(address, dc.MainNetParams())
		if err != nil {
			return nil, invalid
		}
		version, script := addr.PaymentScript()
		if version != 0 {
			return nil, invalid
		}
		return script, nil
	}
	return nil, invalid
}

// Only spend standard payments matching a locally derived script. The explorer
// cannot substitute a different output value to increase the actual fee.
func verifyInstantCoin(c instantCoin, raw, script []byte, decred bool) error {
	r := bytes.NewReader(raw)
	if decred {
		var tx dw.MsgTx
		if tx.Deserialize(r) != nil || r.Len() != 0 || tx.TxHash().String() != c.hash || uint64(c.n) >= uint64(len(tx.TxOut)) {
			return errExplorer
		}
		o := tx.TxOut[c.n]
		if o.Version != 0 || o.Value != c.value || !bytes.Equal(o.PkScript, script) {
			return errExplorer
		}
	} else {
		var tx wire.MsgTx
		if tx.Deserialize(r) != nil || r.Len() != 0 || tx.TxHash().String() != c.hash || uint64(c.n) >= uint64(len(tx.TxOut)) {
			return errExplorer
		}
		o := tx.TxOut[c.n]
		if o.Value != c.value || !bytes.Equal(o.PkScript, script) || !txscript.IsPayToWitnessPubKeyHash(script) {
			return errExplorer
		}
	}
	return nil
}

func witnessKey(a w.Asset, c instantCoin) (*btcec.PrivateKey, error) {
	switch v := a.(type) {
	case *btc.Asset:
		key, err := bitcoinChild(v, c.branch, c.index)
		if err != nil {
			return nil, err
		}
		return key.PrivKey()
	case *ltc.Asset:
		key, err := litecoinChild(v, c.branch, c.index)
		if err != nil {
			return nil, err
		}
		priv, err := key.PrivKey()
		if err != nil {
			return nil, err
		}
		defer priv.Zero()
		buf := priv.Serialize()
		defer clear(buf)
		result, _ := btcec.PrivKeyFromBytes(buf)
		return result, nil
	}
	return nil, errInstantNetwork
}

// Bitcoin and ordinary Litecoin native SegWit v0 payments share the same
// wire format and sighash. Address parsing and derivation remain chain-specific.
func (d *instantDraft) signWitness() ([]byte, string, error) {
	tx := wire.NewMsgTx(2)
	prev := txscript.NewMultiPrevOutFetcher(nil)
	for _, c := range d.coins {
		hash, err := chainhash.NewHashFromStr(c.hash)
		if err != nil {
			return nil, "", err
		}
		op := wire.NewOutPoint(hash, c.n)
		tx.AddTxIn(wire.NewTxIn(op, nil, nil))
		prev.AddPrevOut(*op, wire.NewTxOut(c.value, c.script))
	}
	for _, o := range d.outputs {
		tx.AddTxOut(wire.NewTxOut(o.value, o.script))
	}
	hashes := txscript.NewTxSigHashes(tx, prev)
	for i, c := range d.coins {
		key, err := witnessKey(d.wallet, c.instantCoin)
		if err != nil {
			return nil, "", err
		}
		wit, err := txscript.WitnessSignature(tx, hashes, i, c.value, c.script, txscript.SigHashAll, key, true)
		key.Zero()
		if err != nil {
			return nil, "", err
		}
		tx.TxIn[i].Witness = wit
		engine, err := txscript.NewEngine(c.script, tx, i, txscript.StandardVerifyFlags, nil, hashes, c.value, prev)
		if err != nil || engine.Execute() != nil {
			return nil, "", errors.New("signature verification failed")
		}
	}
	var buf bytes.Buffer
	err := tx.Serialize(&buf)
	return buf.Bytes(), tx.TxHash().String(), err
}

func (d *instantDraft) signDecred(ctx context.Context) ([]byte, string, error) {
	tx := dw.NewMsgTx()
	for _, c := range d.coins {
		hash, err := dh.NewHashFromStr(c.hash)
		if err != nil {
			return nil, "", err
		}
		tx.AddTxIn(dw.NewTxIn(dw.NewOutPoint(hash, c.n, dw.TxTreeRegular), c.value, nil))
	}
	for _, o := range d.outputs {
		tx.AddTxOut(dw.NewTxOut(o.value, o.script))
	}
	account, err := d.wallet.Internal().DCR.AccountXpriv(ctx, 0)
	if err != nil {
		return nil, "", err
	}
	// AccountXpriv is owned by dcrwallet. LockWallet clears it after signing.
	for i, c := range d.coins {
		branch, err := account.Child(c.branch)
		if err != nil {
			return nil, "", err
		}
		key, err := branch.Child(c.index)
		branch.Zero()
		if err != nil {
			return nil, "", err
		}
		secret, err := key.SerializedPrivKey()
		if err != nil {
			key.Zero()
			return nil, "", err
		}
		sig, err := sign.SignatureScript(tx, i, c.script, ds.SigHashAll, secret, dcrec.STEcdsaSecp256k1, true)
		clear(secret)
		key.Zero()
		if err != nil {
			return nil, "", err
		}
		tx.TxIn[i].SignatureScript = sig
		engine, err := ds.NewEngine(c.script, tx, i, 0, 0, nil)
		if err != nil || engine.Execute() != nil {
			return nil, "", errors.New("signature verification failed")
		}
	}
	raw, err := tx.Bytes()
	return raw, tx.TxHash().String(), err
}
