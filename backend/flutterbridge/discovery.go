package flutterbridge

import (
	"errors"
	"fmt"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

// Decred's SPV syncer decides whether to discover additional accounts when
// it is constructed. Bitcoin and Litecoin scan using public child keys and
// do not need a spending password for recovery.
func discoveryPasswordRequired(wallet w.Asset) bool {
	a, ok := wallet.(*dcr.Asset)
	return ok && a.IsRestored && a.WalletOpened() && !a.IsConnectedToNetwork() &&
		!a.IsWatchingOnlyWallet() && !a.ContainsDiscoveredAccounts() && a.IsLocked()
}

// Only a manual start may supply a password. Do not unlock an unrelated
// wallet if its discovery status changed while a dialog was on screen.
func startManualWalletSync(wallet w.Asset, passphrase string) error {
	if !wallet.WalletOpened() {
		return errors.New("wallet is not open")
	}
	discovery := discoveryPasswordRequired(wallet)
	if discovery {
		if passphrase == "" {
			return errors.New("account_discovery_password_required")
		}
		if err := wallet.UnlockWallet(passphrase); err != nil {
			return err
		}
	}
	if err := wallet.SpvSync(); err != nil {
		if discovery {
			wallet.LockWallet()
		}
		return fmt.Errorf("start wallet sync: %w", err)
	}
	// After successful startup Decred owns the temporary unlock. Its
	// syncedWallet locks on completion and resetSyncData locks on cancel
	// and asynchronous failures, even when no UI listener is registered.
	return nil
}
