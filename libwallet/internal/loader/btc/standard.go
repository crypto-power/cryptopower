//go:build !btcmixing

package btc

import "github.com/btcsuite/btcwallet/wallet"

func (l *btcLoader) newWalletLoader(path string) *wallet.Loader {
	return wallet.NewLoader(l.chainParams, path, true, l.dbTimeout, l.recoveryWindow)
}
