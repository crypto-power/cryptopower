package flutterbridge

import (
	"github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// Match the original desktop wallet. The price is per transaction in base units.
func sendServiceFee(asset wallet.Asset) (address string, amount int64) {
	if asset != nil && asset.NetType() == utils.Mainnet {
		switch asset.GetAssetType() {
		case utils.BTCWalletAsset:
			return "bc1q98kfmrdkc8pp889tsdl8ylqj4cr09rhhd7up89", 1_000
		case utils.DCRWalletAsset:
			return "DsbyQ6vNipT5dRqYV1x6J7VXMWebbEYpDJP", 10_000
		}
	}
	return "", 0
}
