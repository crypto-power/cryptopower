package libwallet

import (
	"errors"

	shared "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// ProfileWallet creates the first member with fresh entropy, or imports a
// member using a verified backup. Each member retains its encrypted recovery
// copy, so deleting the original member does not strand the rest.
func (mgr *AssetsManager) ProfileWallet(asset utils.AssetType, profile shared.Profile, password, phrase string) (shared.Asset, error) {
	if profile.ID == "" || profile.Name == "" || password == "" {
		return nil, errors.New("incomplete profile")
	}
	pass := &shared.AuthInfo{Profile: profile, Name: profile.Name + " · " + asset.String(), PrivatePass: password, PrivatePassType: shared.PassphraseTypePass, WordSeedType: shared.WordSeed24}
	switch asset {
	case utils.BTCWalletAsset:
		if phrase == "" {
			return mgr.btcCreateNew(pass)
		}
		return mgr.btcRestore(phrase, pass)
	case utils.LTCWalletAsset:
		if phrase == "" {
			return mgr.ltcCreateNew(pass)
		}
		return mgr.ltcRestore(phrase, pass)
	case utils.DCRWalletAsset:
		if phrase == "" {
			return mgr.dcrCreateNew(pass)
		}
		return mgr.dcrRestore(phrase, pass)
	}
	return nil, errors.New("unsupported profile asset")
}
