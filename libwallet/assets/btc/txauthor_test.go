package btc

import (
	"bytes"
	"encoding/hex"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcwallet/wallet/txauthor"
	sharedW "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/txhelper"
)

func TestEstimateFeeWithAdditionalOutput(t *testing.T) {
	const (
		recipient      = "1BoatSLRHtKNngkdXEeobR76b53LETtpyT"
		serviceAddress = "bc1q98kfmrdkc8pp889tsdl8ylqj4cr09rhhd7up89"
		serviceAmount  = 1_000
		inputAmount    = 100_000
	)

	params := &chaincfg.MainNetParams
	previousOutput, err := txhelper.MakeBTCTxOutput(recipient, inputAmount, params)
	if err != nil {
		t.Fatal(err)
	}
	wantServiceOutput, err := txhelper.MakeBTCTxOutput(serviceAddress, serviceAmount, params)
	if err != nil {
		t.Fatal(err)
	}
	utxos := []*sharedW.UnspentOutput{{
		TxID:         chaincfg.MainNetParams.GenesisHash.String(),
		Amount:       Amount(inputAmount),
		ScriptPubKey: hex.EncodeToString(previousOutput.PkScript),
		Spendable:    true,
	}}

	for _, sendMax := range []bool{false, true} {
		asset := &Asset{chainParams: params}
		if err := asset.NewUnsignedTx(0, utxos); err != nil {
			t.Fatal(err)
		}
		asset.TxAuthoredInfo.changeAddress = recipient
		if err := asset.AddSendDestination(0, recipient, 10_000, sendMax); err != nil {
			t.Fatal(err)
		}
		if err := asset.AddSendDestination(1, serviceAddress, serviceAmount, false); err != nil {
			t.Fatal(err)
		}
		estimate, err := asset.EstimateFeeAndSize()
		if err != nil {
			t.Fatalf("sendMax=%t: %v", sendMax, err)
		}
		tx := asset.TxAuthoredInfo.unsignedTx.Tx
		wantFee := inputAmount - int64(txauthor.SumOutputValues(tx.TxOut))
		if estimate.Fee.UnitValue != wantFee {
			t.Errorf("sendMax=%t: estimated fee %d, want %d", sendMax, estimate.Fee.UnitValue, wantFee)
		}
		var serviceOutputs int
		for _, output := range tx.TxOut {
			if bytes.Equal(output.PkScript, wantServiceOutput.PkScript) && output.Value == serviceAmount {
				serviceOutputs++
			}
		}
		if serviceOutputs != 1 {
			t.Errorf("sendMax=%t: found %d matching service outputs, want one", sendMax, serviceOutputs)
		}
	}
}
