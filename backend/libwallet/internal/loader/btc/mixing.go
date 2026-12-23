//go:build btcmixing

package btc

import (
	"github.com/btcsuite/btcd/wire"
	"github.com/btcsuite/btclog"
	"github.com/btcsuite/btcwallet/wallet"
)

func (l *btcLoader) newWalletLoader(path string) *wallet.Loader {
	cfg := wallet.MixingConfig{MixingEnabled: l.chainParams.Net == wire.SimNet, MixSplitLimit: 1, MixcLog: btclog.Disabled}
	return wallet.NewLoader(l.chainParams, path, true, l.dbTimeout, l.recoveryWindow, cfg)
}
