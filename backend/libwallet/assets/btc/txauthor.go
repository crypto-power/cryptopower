package btc

import (
	"bytes"
	"encoding/hex"
	"fmt"
	"math"
	"sort"
	"sync"
	"time"

	"decred.org/dcrwallet/v5/errors"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/btcsuite/btcwallet/wallet/txauthor"
	"github.com/btcsuite/btcwallet/wallet/txrules"
	"github.com/btcsuite/btcwallet/wallet/txsizes"
	sharedW "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/txhelper"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// TxAuthor holds the information required to construct a transaction that
// spends froma  wallet's account.
type TxAuthor struct {
	sourceAccountNumber uint32
	// A map is used in place of an array because every destination address
	// is supposed to be unique.
	destinations      map[int]*sharedW.TransactionDestination
	changeAddress     string
	changeDestination *sharedW.TransactionDestination

	unsignedTx       *txauthor.AuthoredTx
	needsConstruct   bool
	feeRatePerKVByte int64

	selectedUXTOs []*sharedW.UnspentOutput

	mu sync.RWMutex
}

// SetFeeRatePerKVByte overrides the wallet default for this unsigned
// transaction only. Once constructed, its fee is part of the reviewed draft.
func (tx *TxAuthor) SetFeeRatePerKVByte(rate int64) error {
	tx.mu.Lock()
	defer tx.mu.Unlock()
	if tx.unsignedTx != nil {
		return fmt.Errorf("transaction already constructed")
	}
	if rate < int64(MinFeeRatePerkvB) {
		return fmt.Errorf("minimum rate is %d Sat/kvB", int64(MinFeeRatePerkvB))
	}
	// Fee calculation multiplies rate by size before dividing by 1000.
	if rate > math.MaxInt64/wire.MaxBlockPayload {
		return fmt.Errorf("fee rate too large")
	}
	tx.feeRatePerKVByte = rate
	return nil
}

// The caller holds the transaction lock.
func (asset *Asset) txFeeRate() int64 {
	if rate := asset.TxAuthoredInfo.feeRatePerKVByte; rate != 0 {
		return rate
	}
	return asset.GetUserFeeRate().ToInt()
}

// NewUnsignedTx creates a new unsigned transaction.
func (asset *Asset) NewUnsignedTx(sourceAccountNumber int32, utxos []*sharedW.UnspentOutput) error {
	if asset == nil {
		return fmt.Errorf(utils.ErrWalletNotFound)
	}

	if len(utxos) == 0 {
		// Validate source account number if no utxos were passed.
		_, err := asset.GetAccount(sourceAccountNumber)
		if err != nil {
			return err
		}
	}

	asset.TxAuthoredInfo = &TxAuthor{
		sourceAccountNumber: uint32(sourceAccountNumber),
		destinations:        make(map[int]*sharedW.TransactionDestination, 0),
		needsConstruct:      true,
		selectedUXTOs:       utxos,
	}
	return nil
}

// GetUnsignedTx returns the unsigned transaction.
func (asset *Asset) GetUnsignedTx() *TxAuthor {
	return asset.TxAuthoredInfo
}

// IsUnsignedTxExist returns true if an unsigned transaction exists.
func (asset *Asset) IsUnsignedTxExist() bool {
	return asset.TxAuthoredInfo != nil
}

// ComputeTxSizeEstimation computes the estimated size of the final raw transaction.
func (asset *Asset) ComputeTxSizeEstimation(dstAddress string, utxos []*sharedW.UnspentOutput) (int, error) {
	if len(utxos) == 0 {
		return 0, nil
	}

	if dstAddress == "" {
		return -1, errors.New("destination address missing")
	}

	var sendAmount int64
	for _, c := range utxos {
		sendAmount += c.Amount.ToInt()
	}

	output, err := txhelper.MakeBTCTxOutput(dstAddress, sendAmount, asset.chainParams)
	if err != nil {
		return -1, fmt.Errorf("computing utxo size failed: %v", err)
	}

	estimatedSize := txsizes.EstimateSerializeSize(len(utxos), []*wire.TxOut{output}, true)
	return estimatedSize, nil
}

// AddSendDestination adds a destination address to the transaction.
// The amount to be sent to the address is specified in satoshi.
// If sendMax is true, the amount is ignored and the maximum amount is sent.
func (asset *Asset) AddSendDestination(id int, address string, satoshiAmount int64, sendMax bool) error {
	_, err := btcutil.DecodeAddress(address, asset.chainParams)
	if err != nil {
		return utils.TranslateError(err)
	}

	if err := asset.validateSendAmount(sendMax, satoshiAmount); err != nil {
		return err
	}

	asset.TxAuthoredInfo.mu.Lock()
	defer asset.TxAuthoredInfo.mu.Unlock()

	asset.TxAuthoredInfo.destinations[id] = &sharedW.TransactionDestination{
		ID:         id,
		Address:    address,
		UnitAmount: satoshiAmount,
		SendMax:    sendMax,
	}
	asset.TxAuthoredInfo.needsConstruct = true

	return nil
}

func (asset *Asset) UpdateSendDestination(id int, address string, atomAmount int64, sendMax bool) error {
	if err := asset.validateSendAmount(sendMax, atomAmount); err != nil {
		return err
	}

	foundID := false
	for i, dest := range asset.TxAuthoredInfo.destinations {
		if dest.ID == id {
			asset.TxAuthoredInfo.destinations[i] = &sharedW.TransactionDestination{
				ID:         id,
				Address:    address,
				UnitAmount: atomAmount,
				SendMax:    sendMax,
			}
			foundID = true
			break
		}
	}
	if !foundID {
		return errors.New(utils.ErrNotExist)
	}
	asset.TxAuthoredInfo.needsConstruct = true
	return nil
}

// RemoveSendDestination removes a destination address from the transaction.
func (asset *Asset) RemoveSendDestination(id int) {
	asset.TxAuthoredInfo.mu.Lock()
	defer asset.TxAuthoredInfo.mu.Unlock()
	if asset.TxAuthoredInfo != nil {
		if _, ok := asset.TxAuthoredInfo.destinations[id]; ok {
			delete(asset.TxAuthoredInfo.destinations, id)
			asset.TxAuthoredInfo.needsConstruct = true
		}
	}
}

// SendDestination returns a list of all destination addresses added to the transaction.
func (asset *Asset) SendDestination(id int) *sharedW.TransactionDestination {
	asset.TxAuthoredInfo.mu.RLock()
	defer asset.TxAuthoredInfo.mu.RUnlock()

	return asset.TxAuthoredInfo.destinations[id]
}

// SetChangeDestination sets the change address for the transaction.
func (asset *Asset) SetChangeDestination(address string) {
	asset.TxAuthoredInfo.mu.Lock()
	defer asset.TxAuthoredInfo.mu.Unlock()

	asset.TxAuthoredInfo.changeDestination = &sharedW.TransactionDestination{
		Address: address,
	}
	asset.TxAuthoredInfo.needsConstruct = true
}

// RemoveChangeDestination removes the change address from the transaction.
func (asset *Asset) RemoveChangeDestination() {
	asset.TxAuthoredInfo.mu.RLock()
	defer asset.TxAuthoredInfo.mu.RUnlock()

	asset.TxAuthoredInfo.changeDestination = nil
	asset.TxAuthoredInfo.needsConstruct = true
}

// TotalSendAmount returns the total amount to be sent in the transaction.
func (asset *Asset) TotalSendAmount() *sharedW.Amount {
	asset.TxAuthoredInfo.mu.RLock()
	defer asset.TxAuthoredInfo.mu.RUnlock()

	var totalSendAmountSatoshi int64
	for _, destination := range asset.TxAuthoredInfo.destinations {
		totalSendAmountSatoshi += destination.UnitAmount
	}

	return &sharedW.Amount{
		UnitValue: totalSendAmountSatoshi,
		CoinValue: btcutil.Amount(totalSendAmountSatoshi).ToBTC(),
	}
}

// EstimateFeeAndSize estimates the fee and size of the transaction.
func (asset *Asset) EstimateFeeAndSize() (*sharedW.TxFeeAndSize, error) {
	asset.TxAuthoredInfo.mu.Lock()
	defer asset.TxAuthoredInfo.mu.Unlock()

	unsignedTx, err := asset.unsignedTransaction()
	if err != nil {
		return nil, utils.TranslateError(err)
	}

	// Input selection starts with a single-input estimate. The actual fee
	// includes all selected inputs and the final change output.
	feeToSpend := unsignedTx.TotalInput - txauthor.SumOutputValues(unsignedTx.Tx.TxOut)
	feeAmount := &sharedW.Amount{
		UnitValue: int64(feeToSpend),
		CoinValue: feeToSpend.ToBTC(),
	}

	var change *sharedW.Amount
	if unsignedTx.ChangeIndex >= 0 {
		txOut := unsignedTx.Tx.TxOut[unsignedTx.ChangeIndex]
		change = &sharedW.Amount{
			UnitValue: txOut.Value,
			CoinValue: AmountBTC(txOut.Value),
		}
	}

	// Use txauthor's input classifications and virtual size estimator.
	// The authored outputs already include change, so do not add it twice.
	var p2pkh, p2tr, p2wpkh, nested int
	for _, script := range unsignedTx.PrevScripts {
		switch {
		case txscript.IsPayToScriptHash(script):
			nested++
		case txscript.IsPayToWitnessPubKeyHash(script):
			p2wpkh++
		case txscript.IsPayToTaproot(script):
			p2tr++
		default:
			p2pkh++
		}
	}
	estimatedSize := txsizes.EstimateVirtualSize(p2pkh, p2tr, p2wpkh, nested, unsignedTx.Tx.TxOut, 0)

	return &sharedW.TxFeeAndSize{
		FeeRate:             asset.txFeeRate(),
		EstimatedSignedSize: estimatedSize,
		Fee:                 feeAmount,
		Change:              change,
	}, nil
}

// EstimateMaxSendAmount estimates the maximum amount that can be sent in the transaction.
func (asset *Asset) EstimateMaxSendAmount() (*sharedW.Amount, error) {
	txFeeAndSize, err := asset.EstimateFeeAndSize()
	if err != nil {
		return nil, err
	}

	if asset.TxAuthoredInfo == nil {
		return nil, fmt.Errorf("TxAuthoredInfo is nil")
	}

	spendableAccountBalance, err := asset.SpendableForAccount(int32(asset.TxAuthoredInfo.sourceAccountNumber))
	if err != nil {
		return nil, err
	}

	maxSendableAmount := spendableAccountBalance - txFeeAndSize.Fee.UnitValue

	return &sharedW.Amount{
		UnitValue: maxSendableAmount,
		CoinValue: btcutil.Amount(maxSendableAmount).ToBTC(),
	}, nil
}

// Broadcast broadcasts the transaction to the network.
func (asset *Asset) Broadcast(privatePassphrase, transactionLabel string) (string, error) {
	if !asset.WalletOpened() {
		return "", utils.ErrBTCNotInitialized
	}

	asset.TxAuthoredInfo.mu.Lock()
	defer asset.TxAuthoredInfo.mu.Unlock()

	unsignedTx, err := asset.unsignedTransaction()
	if err != nil {
		return "", utils.TranslateError(err)
	}

	// If the change output is the only one, no need to change position.
	if unsignedTx.ChangeIndex > 0 {
		unsignedTx.RandomizeChangePosition()
	}

	// Test encode and decode the tx to check its validity after being signed.
	msgTx := unsignedTx.Tx

	lock := make(chan time.Time, 1)
	defer func() {
		lock <- time.Time{}
	}()

	err = asset.Internal().BTC.Unlock([]byte(privatePassphrase), lock)
	if err != nil {
		log.Errorf("unlocking the wallet failed: %v", err)
		return "", errors.New(utils.ErrInvalidPassphrase)
	}

	// To discourage fee sniping, LockTime is explicitly set in the raw tx.
	// More documentation on this:
	// https://bitcoin.stackexchange.com/questions/48384/why-bitcoin-core-creates-time-locked-transactions-by-default
	msgTx.LockTime = uint32(asset.GetBestBlockHeight())

	// Validate the reviewed amounts and scripts before using the inputs.
	// The shared hash cache needs every previous output for taproot.
	prevOutFetcher := txscript.NewMultiPrevOutFetcher(nil)
	for index, txIn := range msgTx.TxIn {
		_, previousTXout, _, _, err := asset.Internal().BTC.FetchInputInfo(&txIn.PreviousOutPoint)
		if err != nil {
			log.Errorf("fetch previous outpoint txout failed: %v", err)
			return "", err
		}
		if previousTXout == nil || previousTXout.Value != int64(unsignedTx.PrevInputValues[index]) ||
			!bytes.Equal(previousTXout.PkScript, unsignedTx.PrevScripts[index]) {
			return "", fmt.Errorf("input %d changed since review", index)
		}
		prevOutFetcher.AddPrevOut(txIn.PreviousOutPoint, previousTXout)
	}
	sigHashes := txscript.NewTxSigHashes(msgTx, prevOutFetcher)
	for index, txIn := range msgTx.TxIn {
		previousTXout := prevOutFetcher.FetchPrevOutput(txIn.PreviousOutPoint)
		witness, signature, err := asset.Internal().BTC.ComputeInputScript(
			msgTx, previousTXout, index, sigHashes, txscript.SigHashAll, nil,
		)
		if err != nil {
			log.Errorf("generating input signatures failed: %v", err)
			return "", err
		}

		msgTx.TxIn[index].Witness = witness
		msgTx.TxIn[index].SignatureScript = signature

		// Prove that the transaction has been validly signed by executing the
		// script pair.
		vm, err := txscript.NewEngine(previousTXout.PkScript, msgTx, index,
			txscript.StandardVerifyFlags, nil, sigHashes, previousTXout.Value, prevOutFetcher)
		if err != nil {
			log.Errorf("creating validation engine failed: %v", err)
			return "", err
		}
		if err := vm.Execute(); err != nil {
			log.Errorf("executing the validation engine failed: %v", err)
			return "", err
		}
	}

	var serializedTransaction bytes.Buffer
	serializedTransaction.Grow(msgTx.SerializeSize())
	err = msgTx.Serialize(&serializedTransaction)
	if err != nil {
		log.Errorf("encoding the tx to test its validity failed: %v", err)
		return "", err
	}

	err = msgTx.Deserialize(bytes.NewReader(serializedTransaction.Bytes()))
	if err != nil {
		// Invalid tx
		log.Errorf("decoding the tx to test its validity failed: %v", err)
		return "", err
	}

	err = asset.Internal().BTC.PublishTransaction(msgTx, transactionLabel)
	txHash := msgTx.TxHash()
	return txHash.String(), utils.TranslateError(err)
}

func (asset *Asset) unsignedTransaction() (*txauthor.AuthoredTx, error) {
	if asset.TxAuthoredInfo.needsConstruct || asset.TxAuthoredInfo.unsignedTx == nil {
		unsignedTx, err := asset.constructTransaction()
		if err != nil {
			return nil, err
		}

		asset.TxAuthoredInfo.needsConstruct = false
		asset.TxAuthoredInfo.unsignedTx = unsignedTx
	}

	return asset.TxAuthoredInfo.unsignedTx, nil
}

func (asset *Asset) constructTransaction() (*txauthor.AuthoredTx, error) {
	var err error
	outputs := make([]*wire.TxOut, 0)
	var changeSource *txauthor.ChangeSource
	setFeeRate := btcutil.Amount(asset.txFeeRate())
	var sendMax bool

	for _, destination := range asset.TxAuthoredInfo.destinations {
		if err := asset.validateSendAmount(destination.SendMax, destination.UnitAmount); err != nil {
			return nil, err
		}

		// check if multiple destinations are set to receive max amount
		if destination.SendMax && changeSource != nil {
			return nil, fmt.Errorf("cannot send max amount to multiple recipients")
		}

		if destination.SendMax {
			// Use this destination address to make a changeSource rather than a tx output.
			changeSource, err = txhelper.MakeBTCTxChangeSource(destination.Address, asset.chainParams)
			if err != nil {
				log.Errorf("constructTransaction: error preparing change source: %v", err)
				return nil, fmt.Errorf("max amount change source error: %v", err)
			}
			sendMax = true

		} else {
			output, err := txhelper.MakeBTCTxOutput(destination.Address, destination.UnitAmount, asset.chainParams)
			if err != nil {
				log.Errorf("constructTransaction: error preparing tx output: %v", err)
				return nil, fmt.Errorf("make tx output error: %v", err)
			}

			// Dust uses the relay threshold. A high miner fee rate must
			// not invalidate a standard fixed processing output.
			if err = txrules.CheckOutput(output, txrules.DefaultRelayFeePerKb); err != nil {
				return nil, fmt.Errorf("main txOut validation failed %v", err)
			}
			outputs = append(outputs, output)
		}
	}

	// Case activated when sendMax is false.
	if changeSource == nil {
		// btcwallet should ordinarily handle cases where a nil changeSource
		// is passed to `sharedW.NewUnsignedTransaction` but the changeSource
		// generated there errors on internal gap address limit exhaustion
		// instead of wrapping around to a previously returned address.
		//
		// Generating a changeSource manually here, ensures that the gap address
		// limit exhaustion error is avoided.
		changeSource, err = asset.changeSource()
		if err != nil {
			return nil, err
		}
	}

	// if preset with a selected list of UTXOs exists, use them instead.
	unspents := asset.TxAuthoredInfo.selectedUXTOs
	if len(unspents) == 0 {
		unspents, err = asset.UnspentOutputs(int32(asset.TxAuthoredInfo.sourceAccountNumber))
		if err != nil {
			return nil, err
		}
	}

	inputSource := asset.makeInputSource(unspents, sendMax)
	unsignedTx, err := txauthor.NewUnsignedTransaction(outputs, setFeeRate, inputSource, changeSource)
	if err != nil {
		return nil, fmt.Errorf("creating unsigned tx failed: %v", err)
	}

	if unsignedTx.ChangeIndex == -1 {
		// The change amount is zero or the Txout is likely to be considered as dust
		// if sent to the mempool the whole tx will be rejected.
		return nil, errors.New("adding the change txOut or sendMax tx failed")
	}

	// Confirm that the change output is valid too.
	if err = txrules.CheckOutput(unsignedTx.Tx.TxOut[unsignedTx.ChangeIndex], txrules.DefaultRelayFeePerKb); err != nil {
		return nil, fmt.Errorf("change txOut validation failed %v", err)
	}

	return unsignedTx, nil
}

// changeSource derives an internal address from the source wallet and account
// for this unsigned tx, if a change address had not been previously derived.
// The derived (or previously derived) address is used to prepare a
// change source for receiving change from this tx back into the sharedW.
func (asset *Asset) changeSource() (*txauthor.ChangeSource, error) {
	if asset.TxAuthoredInfo.changeAddress == "" {
		changeAccount := asset.TxAuthoredInfo.sourceAccountNumber
		address, err := asset.Internal().BTC.NewChangeAddress(changeAccount, GetScope())
		if err != nil {
			return nil, fmt.Errorf("change address error: %v", err)
		}
		asset.TxAuthoredInfo.changeAddress = address.String()
	}

	changeSource, err := txhelper.MakeBTCTxChangeSource(asset.TxAuthoredInfo.changeAddress, asset.chainParams)
	if err != nil {
		log.Errorf("constructTransaction: error preparing change source: %v", err)
		return nil, fmt.Errorf("change source error: %v", err)
	}

	return changeSource, nil
}

// validateSendAmount validate the amount to send to a destination address
func (asset *Asset) validateSendAmount(sendMax bool, satoshiAmount int64) error {
	if !sendMax && (satoshiAmount <= 0 || satoshiAmount > maxAmountSatoshi) {
		return errors.E(errors.Invalid, "invalid amount")
	}
	return nil
}

// makeInputSource creates an InputSource that creates inputs for every unspent
// output with non-zero output values. The importsource aims to create the leanest
// transaction possible. It plans not to spend all the utxos available when servicing
// the current transaction spending amount if possible. The sendMax shows that
// all utxos must be spent without any balance(unspent utxo) left in the account.
func (asset *Asset) makeInputSource(outputs []*sharedW.UnspentOutput, sendMax bool) txauthor.InputSource {
	var (
		sourceErr       error
		totalInputValue btcutil.Amount

		inputs      = make([]*wire.TxIn, 0, len(outputs))
		inputValues = make([]btcutil.Amount, 0, len(outputs))
		pkScripts   = make([][]byte, 0, len(outputs))
	)

	// sorting is only necessary when send max is false.
	if !sendMax {
		// Sorts the outputs in the descending order (utxo with largest amount start)
		// This descending order helps in selecting the least number of utxos needed
		// in the servicing the transaction to be made.
		sort.Slice(outputs, func(i, j int) bool { return outputs[i].Amount.ToCoin() > outputs[j].Amount.ToCoin() })
	}

	// validates the utxo amounts and if an invalid amount is discovered an
	// error is returned.
	for _, output := range outputs {
		// Ignore unspendable utxos
		if !output.Spendable {
			continue
		}

		if output.Amount == nil || output.Amount.ToCoin() == 0 {
			continue
		}

		if !saneOutputValue(output.Amount.(Amount)) {
			sourceErr = fmt.Errorf("impossible output amount `%v` in listunspent result", output.Amount)
			break
		}

		previousOutPoint, err := parseOutPoint(output)
		if err != nil {
			sourceErr = fmt.Errorf("invalid TxIn data found: %v", err)
			break
		}

		script, err := hex.DecodeString(output.ScriptPubKey)
		if err != nil {
			sourceErr = fmt.Errorf("invalid TxIn pkScript data found: %v", err)
			break
		}

		// Determine whether this transaction output is considered dust
		if txrules.IsDustOutput(wire.NewTxOut(output.Amount.ToInt(), script), txrules.DefaultRelayFeePerKb) {
			log.Errorf("transaction contains a dust output with value: %v", output.Amount.String())
			continue
		}

		totalInputValue += btcutil.Amount(output.Amount.(Amount))
		pkScripts = append(pkScripts, script)
		inputValues = append(inputValues, btcutil.Amount(output.Amount.(Amount)))
		inputs = append(inputs, wire.NewTxIn(previousOutPoint, nil, nil))
	}

	if sourceErr == nil && totalInputValue == 0 {
		// Constructs an error describing the possible reasons why the
		// wallet balance cannot be spent.
		sourceErr = fmt.Errorf("inputs not spendable or have less than %d confirmations",
			asset.RequiredConfirmations())
	}

	return func(target btcutil.Amount) (btcutil.Amount, []*wire.TxIn, []btcutil.Amount, [][]byte, error) {
		// If an error was found return it first.
		if sourceErr != nil {
			return 0, nil, nil, nil, sourceErr
		}

		// All utxos are to be spent with no change amount expected.
		if sendMax {
			return totalInputValue, inputs, inputValues, pkScripts, nil
		}

		var index int
		var totalUtxo btcutil.Amount

		for _, utxoAmount := range inputValues {
			if totalUtxo < target {
				// Found some utxo(s) we can spend in the current tx.
				index++

				totalUtxo += utxoAmount
				continue
			}
			break
		}
		return totalUtxo, inputs[:index], inputValues[:index], pkScripts[:index], nil
	}
}

func saneOutputValue(amount Amount) bool {
	return amount >= 0 && amount <= btcutil.MaxSatoshi
}

func parseOutPoint(input *sharedW.UnspentOutput) (*wire.OutPoint, error) {
	txHash, err := chainhash.NewHashFromStr(input.TxID)
	if err != nil {
		return nil, err
	}
	return wire.NewOutPoint(txHash, input.Vout), nil
}
