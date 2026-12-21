//go:build simnet

package flutterbridge

import (
	"bytes"
	"crypto/rand"
	"crypto/sha256"
	"testing"
	"time"

	dexbtc "decred.org/dcrdex/dex/networks/btc"
	dexdcr "decred.org/dcrdex/dex/networks/dcr"
	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcutil"
	btcchain "github.com/btcsuite/btcd/chaincfg"
	btcscript "github.com/btcsuite/btcd/txscript"
	btcwire "github.com/btcsuite/btcd/wire"
	"github.com/decred/dcrd/chaincfg/v3"
	"github.com/decred/dcrd/dcrec"
	"github.com/decred/dcrd/dcrec/secp256k1/v4"
	"github.com/decred/dcrd/txscript/v4"
	"github.com/decred/dcrd/txscript/v4/sign"
	"github.com/decred/dcrd/txscript/v4/stdaddr"
	"github.com/decred/dcrd/wire"
)

// TestFundedDEXSimnet settles the last match from the in-process order book.
// The harness drives both sides instead of running a public DEX server.
func TestFundedDEXSimnet(t *testing.T) {
	ctx, d, b := exchangeNodes(t)
	check := simnetCheck(t)
	match := localDEXMatch(t)
	base, quote := int64(match.Total), int64(match.QuoteVolume())
	if base != 1e8 || quote != 21000 {
		t.Fatal("unexpected DCR/BTC match", base, quote)
	}
	dp, bp := chaincfg.SimNetParams(), &btcchain.SimNetParams
	var secret [32]byte
	_, err := rand.Read(secret[:])
	check(err)
	digest := sha256.Sum256(secret[:])
	now := time.Now()

	// The maker locks DCR before the taker funds the shorter BTC contract.
	taker, err := secp256k1.GeneratePrivateKey()
	check(err)
	defer taker.Zero()
	takerPub := taker.PubKey().SerializeCompressed()
	takerAddr, err := stdaddr.NewAddressPubKeyHashEcdsaSecp256k1V0(stdaddr.Hash160(takerPub), dp)
	check(err)
	refund, err := d.NewAddress(ctx)
	check(err)
	dcrContract, err := dexdcr.MakeContract(takerAddr.String(), refund.String(), digest[:], now.Add(2*time.Hour).Unix(), dp)
	check(err)
	dcrAddr, err := stdaddr.NewAddressScriptHashV0(dcrContract, dp)
	check(err)
	_, dcrScript := dcrAddr.PaymentScript()
	// Allow for the extra change output omitted by the harness fee estimate.
	dcrLock, err := d.SendOutputs(ctx, []*wire.TxOut{wire.NewTxOut(base, dcrScript)}, 20)
	check(err)
	_, err = d.Node.Generate(ctx, 2)
	check(err)
	dcrTx, err := d.Node.GetRawTransaction(ctx, dcrLock)
	check(err)
	dcrFunding, err := d.Node.GetRawTransactionVerbose(ctx, dcrLock)
	check(err)
	if dcrFunding.Confirmations < 1 {
		t.Fatal("unconfirmed DCR contract")
	}
	var dcrPoint *wire.OutPoint
	for i, out := range dcrTx.MsgTx().TxOut {
		if out.Value == base && bytes.Equal(out.PkScript, dcrScript) {
			dcrPoint = wire.NewOutPoint(dcrLock, uint32(i), wire.TxTreeRegular)
		}
	}
	if dcrPoint == nil {
		t.Fatal("missing DCR contract")
	}

	maker, err := btcec.NewPrivateKey()
	check(err)
	defer maker.Zero()
	makerPub := maker.PubKey().SerializeCompressed()
	makerAddr, err := btcutil.NewAddressWitnessPubKeyHash(btcutil.Hash160(makerPub), bp)
	check(err)
	refundKey, err := btcec.NewPrivateKey()
	check(err)
	defer refundKey.Zero()
	btcRefund, err := btcutil.NewAddressWitnessPubKeyHash(btcutil.Hash160(refundKey.PubKey().SerializeCompressed()), bp)
	check(err)
	btcContract, err := dexbtc.MakeContract(makerAddr, btcRefund, digest[:], now.Add(time.Hour).Unix(), true, bp)
	check(err)
	btcHash := sha256.Sum256(btcContract)
	btcAddr, err := btcutil.NewAddressWitnessScriptHash(btcHash[:], bp)
	check(err)
	btcScript, err := btcscript.PayToAddrScript(btcAddr)
	check(err)
	btcLock, err := b.SendOutputs([]*btcwire.TxOut{btcwire.NewTxOut(quote, btcScript)}, 10)
	check(err)
	_, err = b.Client.Generate(7)
	check(err)
	btcTx, err := b.Client.GetRawTransaction(btcLock)
	check(err)
	btcFunding, err := b.Client.GetRawTransactionVerbose(btcLock)
	check(err)
	if btcFunding.Confirmations < 6 {
		t.Fatal("insufficient BTC contract confirmations")
	}
	var btcPoint *btcwire.OutPoint
	for i, out := range btcTx.MsgTx().TxOut {
		if out.Value == quote && bytes.Equal(out.PkScript, btcScript) {
			btcPoint = btcwire.NewOutPoint(btcLock, uint32(i))
		}
	}
	if btcPoint == nil {
		t.Fatal("missing BTC contract")
	}

	// Redeem BTC and read the published witness back from the mined transaction.
	makerScript, err := btcscript.PayToAddrScript(makerAddr)
	check(err)
	btcSpend := btcwire.NewMsgTx(2)
	btcSpend.AddTxIn(btcwire.NewTxIn(btcPoint, nil, nil))
	btcSpend.AddTxOut(btcwire.NewTxOut(quote-1000, makerScript))
	hashes := btcscript.NewTxSigHashes(btcSpend, btcscript.NewCannedPrevOutputFetcher(btcScript, quote))
	sig, err := btcscript.RawTxInWitnessSignature(btcSpend, hashes, 0, quote, btcContract, btcscript.SigHashAll, maker)
	check(err)
	btcSpend.TxIn[0].Witness = dexbtc.RedeemP2WSHContract(btcContract, sig, makerPub, secret[:])
	btcID, err := b.Client.SendRawTransaction(btcSpend, false)
	check(err)
	_, err = b.Client.Generate(2)
	check(err)
	btcMined, err := b.Client.GetRawTransactionVerbose(btcID)
	check(err)
	if btcMined.Confirmations < 1 {
		t.Fatal("unconfirmed BTC redemption")
	}
	published, err := b.Client.GetRawTransaction(btcID)
	check(err)
	revealed, err := dexbtc.FindKeyPush(published.MsgTx().TxIn[0].Witness, nil, btcHash[:], true, bp)
	check(err)

	// The taker redeems using only the value observed on the BTC chain.
	_, takerScript := takerAddr.PaymentScript()
	dcrSpend := wire.NewMsgTx()
	dcrSpend.AddTxIn(wire.NewTxIn(dcrPoint, base, nil))
	dcrSpend.AddTxOut(wire.NewTxOut(base-5000, takerScript))
	dcrSig, err := sign.RawTxInSignature(dcrSpend, 0, dcrContract, txscript.SigHashAll, taker.Serialize(), dcrec.STEcdsaSecp256k1)
	check(err)
	dcrSpend.TxIn[0].SignatureScript, err = dexdcr.RedeemP2SHContract(dcrContract, dcrSig, takerPub, revealed)
	check(err)
	dcrID, err := d.Node.SendRawTransaction(ctx, dcrSpend, false)
	check(err)
	_, err = d.Node.Generate(ctx, 2)
	check(err)
	dcrMined, err := d.Node.GetRawTransactionVerbose(ctx, dcrID)
	check(err)
	if dcrMined.Confirmations < 1 {
		t.Fatal("unconfirmed DCR redemption")
	}
	t.Logf("mined locks DCR %s BTC %s", dcrLock, btcLock)
	t.Logf("confirmed redemptions BTC %s DCR %s", btcID, dcrID)
}
