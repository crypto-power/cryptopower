package flutterbridge

import (
	"errors"

	"github.com/btcsuite/btcd/btcutil"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// Only the opt-in mixing build implements this interface.
type bitcoinMixer interface {
	BitcoinMixerAvailable() bool
	BitcoinMixerActivity() (bool, string)
	BitcoinMixerStatus() (map[string]any, error)
	SetupBitcoinMixer(string) (string, error)
	StartBitcoinMixer(string, func() (btcutil.Amount, error), btcutil.Amount) error
	StopBitcoinMixer()
}

func btcMixerFor(wallet w.Asset) bitcoinMixer {
	if a, ok := wallet.(bitcoinMixer); ok && a.BitcoinMixerAvailable() {
		return a
	}
	return nil
}

func (s *Service) bitcoinMixerCall(method string, p featureParams) (any, error) {
	wallet, err := s.getLoadedWallet(p.WalletID)
	if err != nil {
		return nil, err
	}
	a := btcMixerFor(wallet)
	if a == nil || s.manager.NetType() != utils.Simulation {
		return nil, errors.New("use the experimental Simnet build for Bitcoin mixing")
	}
	switch method {
	case "bitcoinMixer":
		return a.BitcoinMixerStatus()
	case "bitcoinMixerStop":
		a.StopBitcoinMixer()
		return object{}, nil
	case "bitcoinMixerSetup":
		address, err := a.SetupBitcoinMixer(p.Passphrase)
		if err != nil {
			return nil, err
		}
		return object{"address": address}, nil
	case "bitcoinMixerStart":
		if p.Enabled == nil || !*p.Enabled {
			return nil, errors.New("confirm Bitcoin mixing first")
		}
		// No public fee oracle applies to a private chain.
		const simnetRate btcutil.Amount = 1000
		return object{}, a.StartBitcoinMixer(p.Passphrase, func() (btcutil.Amount, error) { return simnetRate, nil }, simnetRate)
	}
	return nil, errors.New("unsupported Bitcoin mixer method")
}
