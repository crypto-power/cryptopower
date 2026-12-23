package flutterbridge

import (
	"testing"
	"time"

	dcrrules "decred.org/dcrwallet/v5/wallet/txrules"
	btcrules "github.com/btcsuite/btcwallet/wallet/txrules"
	"github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/txhelper"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

type serviceFeeTestAsset struct {
	wallet.Asset
	network utils.NetworkType
	asset   utils.AssetType
}

func (a serviceFeeTestAsset) NetType() utils.NetworkType    { return a.network }
func (a serviceFeeTestAsset) GetAssetType() utils.AssetType { return a.asset }

func TestServiceFeeOutputPolicy(t *testing.T) {
	t.Run("bitcoin mainnet", func(t *testing.T) {
		address, amount := sendServiceFee(serviceFeeTestAsset{network: utils.Mainnet, asset: utils.BTCWalletAsset})
		if amount != 1_000 {
			t.Fatalf("service fee = %d sats, want 1000", amount)
		}
		output, err := txhelper.MakeBTCTxOutput(address, amount, utils.BTCmainnetParams)
		if err != nil {
			t.Fatal(err)
		}
		if err := btcrules.CheckOutput(output, btcrules.DefaultRelayFeePerKb); err != nil {
			t.Fatal(err)
		}
	})
	t.Run("decred mainnet", func(t *testing.T) {
		address, amount := sendServiceFee(serviceFeeTestAsset{network: utils.Mainnet, asset: utils.DCRWalletAsset})
		if amount != 10_000 {
			t.Fatalf("service fee = %d atoms, want 10000", amount)
		}
		output, err := txhelper.MakeTxOutput(address, amount, utils.DCRmainnetParams)
		if err != nil {
			t.Fatal(err)
		}
		if err := dcrrules.CheckOutput(output, dcrrules.DefaultRelayFeePerKb); err != nil {
			t.Fatal(err)
		}
	})
	for _, asset := range []serviceFeeTestAsset{
		{network: utils.Testnet, asset: utils.BTCWalletAsset},
		{network: utils.Testnet, asset: utils.DCRWalletAsset},
		{network: utils.Mainnet, asset: utils.LTCWalletAsset},
	} {
		if address, amount := sendServiceFee(asset); address != "" || amount != 0 {
			t.Errorf("%s %s unexpectedly charges %d to %s", asset.asset, asset.network, amount, address)
		}
	}
}

func TestProcessingFeeReviewRequired(t *testing.T) {
	for _, fields := range []string{"", `,"serviceFee":"0.00001 BTC","serviceFeeAddress":"changed"`, `,"serviceFee":"0","serviceFeeAddress":"expected"`} {
		s := &Service{draft: &sendDraft{id: 1, expires: time.Now().Add(time.Minute), processingReview: processingReview{"0.00001 BTC", "expected"}}}
		_, err := s.sendBroadcast([]byte(`{"draft":1,"passphrase":"fixture"` + fields + `}`))
		if err == nil || err.Error() != "review transaction again" || s.draft != nil {
			t.Fatalf("invalid processing review accepted: %v", err)
		}
	}
}
