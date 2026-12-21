package dcr

import (
	"errors"

	"decred.org/dcrwallet/v5/ticketbuyer"
	"decred.org/dcrwallet/v5/wallet/udb"
	sharedW "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/decred/dcrd/dcrutil/v4"
)

const (
	smalletSplitPoint  = 000.00262144
	MixedAccountBranch = int32(udb.ExternalBranch)
)

func (asset *Asset) AddAccountMixerNotificationListener(accountMixerNotificationListener *AccountMixerNotificationListener, uniqueIdentifier string) error {
	asset.notificationListenersMu.Lock()
	defer asset.notificationListenersMu.Unlock()

	if _, ok := asset.accountMixerNotificationListeners[uniqueIdentifier]; ok {
		return errors.New(utils.ErrListenerAlreadyExist)
	}

	asset.accountMixerNotificationListeners[uniqueIdentifier] = accountMixerNotificationListener
	return nil
}

func (asset *Asset) RemoveAccountMixerNotificationListener(uniqueIdentifier string) {
	asset.notificationListenersMu.Lock()
	defer asset.notificationListenersMu.Unlock()

	delete(asset.accountMixerNotificationListeners, uniqueIdentifier)
}

// CreateMixerAccounts creates the two accounts needed for the account mixer. This function
// is added to ease unlocking the wallet before creating accounts. This function should be
// used with auto cspp mixer setup.
func (asset *Asset) CreateMixerAccounts(mixedAccount, unmixedAccount, privPass string) error {
	accountMixerConfigSet := asset.ReadBoolConfigValueForKey(sharedW.AccountMixerConfigSet, false)
	if accountMixerConfigSet {
		return errors.New(utils.ErrInvalid)
	}

	if asset.HasAccount(mixedAccount) || asset.HasAccount(unmixedAccount) {
		return errors.New(utils.ErrExist)
	}

	err := asset.UnlockWallet(privPass)
	if err != nil {
		return err
	}

	defer asset.LockWallet()

	mixedAccountNumber, err := asset.NextAccount(mixedAccount)
	if err != nil {
		return err
	}

	unmixedAccountNumber, err := asset.NextAccount(unmixedAccount)
	if err != nil {
		return err
	}

	asset.SetInt32ConfigValueForKey(sharedW.AccountMixerMixedAccount, mixedAccountNumber)
	asset.SetInt32ConfigValueForKey(sharedW.AccountMixerUnmixedAccount, unmixedAccountNumber)
	asset.SetBoolConfigValueForKey(sharedW.AccountMixerConfigSet, true)
	asset.SetBoolConfigValueForKey(sharedW.SpendUnmixedFundsKey, false)

	return nil
}

// SetAccountMixerConfig sets the config for mixed and unmixed account. Private passphrase is verifed
// for security even if not used. This function should be used with manual cspp mixer setup.
func (asset *Asset) SetAccountMixerConfig(mixedAccount, unmixedAccount int32, privPass string) error {
	if mixedAccount == unmixedAccount {
		return errors.New(utils.ErrInvalid)
	}

	// Verify that account numbers are correct
	_, err := asset.GetAccount(mixedAccount)
	if err != nil {
		return errors.New(utils.ErrNotExist)
	}

	_, err = asset.GetAccount(unmixedAccount)
	if err != nil {
		return errors.New(utils.ErrNotExist)
	}

	err = asset.UnlockWallet(privPass)
	if err != nil {
		return err
	}
	asset.LockWallet()

	asset.SetInt32ConfigValueForKey(sharedW.AccountMixerMixedAccount, mixedAccount)
	asset.SetInt32ConfigValueForKey(sharedW.AccountMixerUnmixedAccount, unmixedAccount)
	asset.SetBoolConfigValueForKey(sharedW.AccountMixerConfigSet, true)
	asset.SetBoolConfigValueForKey(sharedW.SpendUnmixedFundsKey, false)

	return nil
}

func (asset *Asset) AccountMixerMixChange() bool {
	return asset.ReadBoolConfigValueForKey(sharedW.AccountMixerMixTxChange, false)
}

func (asset *Asset) AccountMixerConfigIsSet() bool {
	return asset.ReadBoolConfigValueForKey(sharedW.AccountMixerConfigSet, false)
}

func (asset *Asset) MixedAccountNumber() int32 {
	return asset.ReadInt32ConfigValueForKey(sharedW.AccountMixerMixedAccount, -1)
}

func (asset *Asset) UnmixedAccountNumber() int32 {
	return asset.ReadInt32ConfigValueForKey(sharedW.AccountMixerUnmixedAccount, -1)
}

func (asset *Asset) ClearMixerConfig() {
	asset.SetInt32ConfigValueForKey(sharedW.AccountMixerMixedAccount, -1)
	asset.SetInt32ConfigValueForKey(sharedW.AccountMixerUnmixedAccount, -1)
	asset.SetBoolConfigValueForKey(sharedW.AccountMixerConfigSet, false)
	asset.SetBoolConfigValueForKey(sharedW.SpendUnmixedFundsKey, true)
}

func (asset *Asset) ReadyToMix(_ int) (bool, error) {
	if asset == nil {
		return false, errors.New(utils.ErrNotExist)
	}

	unmixedAccount := asset.ReadInt32ConfigValueForKey(sharedW.AccountMixerUnmixedAccount, -1)
	return asset.accountHasMixableOutput(unmixedAccount), nil
}

// StartAccountMixer starts the automatic account mixer
func (asset *Asset) StartAccountMixer(walletPassphrase string) error {
	if !asset.IsConnectedToDecredNetwork() {
		return errors.New(utils.ErrNotConnected)
	}

	if asset == nil {
		return errors.New(utils.ErrNotExist)
	}

	cfg := asset.readCSPPConfig()
	if cfg == nil {
		return utils.ErrStakingAccountsMissing
	}

	hasMixableOutput := asset.accountHasMixableOutput(int32(cfg.ChangeAccount))
	if !hasMixableOutput {
		return errors.New(utils.ErrNoMixableOutput)
	}

	tb := ticketbuyer.New(asset.Internal().DCR, ticketbuyer.Config{
		MixedAccountBranch: cfg.MixedAccountBranch,
		MixedAccount:       cfg.MixedAccount,
		ChangeAccount:      cfg.ChangeAccount,
		Mixing:             cfg.Mixing,
		TicketSplitAccount: cfg.TicketSplitAccount,
		BuyTickets:         false,
		MixChange:          true,
	})

	// Publish the active state before returning so the dashboard and
	// StopAccountMixer cannot race the launch of the worker.
	asset.cancelAccountMixerMu.Lock()
	defer asset.cancelAccountMixerMu.Unlock()
	if asset.cancelAccountMixer != nil {
		return errors.New("account mixer already running")
	}
	if err := asset.UnlockWallet(walletPassphrase); err != nil {
		return utils.TranslateError(err)
	}
	ctx, cancel := asset.ShutdownContextWithCancel()
	asset.cancelAccountMixer = cancel
	go func() {
		defer cancel()
		log.Info("Running account mixer")
		if asset.accountMixerNotificationListeners != nil {
			asset.publishAccountMixerStarted(asset.ID)
		}

		if err := tb.Run(ctx, []byte(walletPassphrase)); err != nil {
			log.Errorf("AccountMixer instance errored: %v", err)
		}

		asset.cancelAccountMixerMu.Lock()
		asset.cancelAccountMixer = nil
		asset.cancelAccountMixerMu.Unlock()
		if asset.accountMixerNotificationListeners != nil {
			asset.publishAccountMixerEnded(asset.ID)
		}
	}()

	return nil
}

func (asset *Asset) readCSPPConfig() *CSPPConfig {
	mixedAccount := asset.MixedAccountNumber()
	unmixedAccount := asset.UnmixedAccountNumber()

	if mixedAccount == -1 || unmixedAccount == -1 {
		// not configured for mixing
		return nil
	}

	return &CSPPConfig{
		Mixing:             true,
		MixedAccount:       uint32(mixedAccount),
		MixedAccountBranch: uint32(MixedAccountBranch),
		ChangeAccount:      uint32(unmixedAccount),
		TicketSplitAccount: uint32(mixedAccount), // upstream desc: Account to derive fresh addresses from for mixed ticket splits; uses mixedaccount if unset
	}
}

// StopAccountMixer stops the active account mixer
func (asset *Asset) StopAccountMixer() error {
	if asset == nil {
		return errors.New(utils.ErrNotExist)
	}

	asset.cancelAccountMixerMu.RLock()
	defer asset.cancelAccountMixerMu.RUnlock()
	if asset.cancelAccountMixer == nil {
		return errors.New(utils.ErrInvalid)
	}

	// The worker clears the state once shutdown is complete.
	asset.cancelAccountMixer()
	return nil
}

func (asset *Asset) accountHasMixableOutput(accountNumber int32) bool {
	// fetch all utxos in account to extract details for the utxos selected by user
	// use targetAmount = 0 to fetch ALL utxos in account
	ctx, _ := asset.ShutdownContextWithCancel()
	inputDetail, err := asset.Internal().DCR.SelectInputs(ctx, dcrutil.Amount(0), uint32(accountNumber), asset.RequiredConfirmations())
	if err != nil {
		return false
	}

	hasMixableOutput := false
	for _, input := range inputDetail.Inputs {
		if asset.ToAmount(input.ValueIn).ToCoin() > smalletSplitPoint {
			hasMixableOutput = true
			break
		}
	}

	if !hasMixableOutput {
		accountName, err := asset.AccountName(accountNumber)
		if err != nil {
			return hasMixableOutput
		}

		ctx, _ := asset.ShutdownContextWithCancel()
		lockedOutpoints, err := asset.Internal().DCR.LockedOutpoints(ctx, accountName)
		if err != nil {
			return hasMixableOutput
		}
		hasMixableOutput = len(lockedOutpoints) > 0
	}

	return hasMixableOutput
}

// IsAccountMixerActive returns true if account mixer is active
func (asset *Asset) IsAccountMixerActive() bool {
	asset.cancelAccountMixerMu.RLock()
	defer asset.cancelAccountMixerMu.RUnlock()
	return asset.cancelAccountMixer != nil
}

func (asset *Asset) publishAccountMixerStarted(walletID int) {
	asset.notificationListenersMu.RLock()
	defer asset.notificationListenersMu.RUnlock()

	for _, accountMixerNotificationListener := range asset.accountMixerNotificationListeners {
		if accountMixerNotificationListener.OnAccountMixerStarted != nil {
			accountMixerNotificationListener.OnAccountMixerStarted(walletID)
		}
	}
}

func (asset *Asset) publishAccountMixerEnded(walletID int) {
	asset.notificationListenersMu.RLock()
	defer asset.notificationListenersMu.RUnlock()

	for _, accountMixerNotificationListener := range asset.accountMixerNotificationListeners {
		if accountMixerNotificationListener.OnAccountMixerEnded != nil {
			accountMixerNotificationListener.OnAccountMixerEnded(walletID)
		}
	}
}
