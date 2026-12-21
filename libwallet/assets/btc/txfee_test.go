package btc

import (
	"math"
	"testing"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/wire"
	"github.com/btcsuite/btcwallet/wallet/txauthor"
	"github.com/btcsuite/btcwallet/wallet/txsizes"
	"github.com/crypto-power/cryptopower/libwallet/txhelper"
)

func TestManualFeeRateIsDraftScoped(t *testing.T) {
	asset := &Asset{TxAuthoredInfo: new(TxAuthor)}
	if err := asset.SetUserFeeRate(asset.ToAmount(12345)); err != nil {
		t.Fatal(err)
	}
	draft := asset.GetUnsignedTx()
	for _, rate := range []int64{-10, 0, 999, math.MaxInt64} {
		if err := draft.SetFeeRatePerKVByte(rate); err == nil {
			t.Fatalf("accepted rate %d", rate)
		}
	}
	for _, rate := range []int64{1000, 5357} {
		if err := draft.SetFeeRatePerKVByte(rate); err != nil {
			t.Fatal(err)
		}
		if asset.txFeeRate() != rate {
			t.Fatal("manual rate ignored")
		}
	}
	draft.unsignedTx = new(txauthor.AuthoredTx)
	if err := draft.SetFeeRatePerKVByte(3333); err == nil || asset.txFeeRate() != 5357 {
		t.Fatal("changed a constructed transaction")
	}
	asset.TxAuthoredInfo = new(TxAuthor)
	if asset.txFeeRate() != 12345 {
		t.Fatal("manual rate leaked to another draft")
	}
}

// Exercise the unsigned transaction builder with synthetic witness inputs.
// The final fee should include both inputs and the real change script, even
// when the first one-input estimate was sufficient to select the coins.
func TestReviewVirtualSizeAndFinalFee(t *testing.T) {
	net := &chaincfg.MainNetParams
	address, err := btcutil.NewAddressWitnessPubKeyHash(make([]byte, 20), net)
	if err != nil {
		t.Fatal(err)
	}
	change, err := txhelper.MakeBTCTxChangeSource(address.EncodeAddress(), net)
	if err != nil {
		t.Fatal(err)
	}
	script, err := change.NewScript()
	if err != nil || len(script) != 22 || change.ScriptSize != len(script) {
		t.Fatalf("change size %d, err %v", change.ScriptSize, err)
	}
	const rate = 2437
	getInputs := func(_ btcutil.Amount) (btcutil.Amount, []*wire.TxIn, []btcutil.Amount, [][]byte, error) {
		return 200000, []*wire.TxIn{{}, {}}, []btcutil.Amount{100000, 100000}, [][]byte{script, script}, nil
	}
	for _, outputs := range [][]*wire.TxOut{nil, {wire.NewTxOut(150000, script)}} {
		unsigned, err := txauthor.NewUnsignedTransaction(outputs, rate, getInputs, change)
		if err != nil {
			t.Fatal(err)
		}
		asset := &Asset{TxAuthoredInfo: &TxAuthor{unsignedTx: unsigned, feeRatePerKVByte: rate}}
		review, err := asset.EstimateFeeAndSize()
		if err != nil {
			t.Fatal(err)
		}
		size := txsizes.EstimateVirtualSize(0, 0, 2, 0, outputs, len(script))
		expected := int64(size * rate / 1000)
		actual := int64(unsigned.TotalInput - txauthor.SumOutputValues(unsigned.Tx.TxOut))
		if review.EstimatedSignedSize != size || review.Fee.UnitValue != expected || actual != expected {
			t.Fatalf("expected %d vB paying %d, got %d vB paying %d, reviewed %d", size, expected, review.EstimatedSignedSize, actual, review.Fee.UnitValue)
		}
	}
}
