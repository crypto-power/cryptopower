package send

import (
	"fmt"
	"strings"

	"gioui.org/io/event"
	"gioui.org/io/key"
	"gioui.org/widget"

	"github.com/crypto-power/cryptopower/app"
	sharedW "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	libUtil "github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/crypto-power/cryptopower/ui/cryptomaterial"
	"github.com/crypto-power/cryptopower/ui/load"
	"github.com/crypto-power/cryptopower/ui/modal"
	"github.com/crypto-power/cryptopower/ui/page/components"
	txpage "github.com/crypto-power/cryptopower/ui/page/transaction"
	"github.com/crypto-power/cryptopower/ui/utils"
	"github.com/crypto-power/cryptopower/ui/values"
)

const (
	SendPageID = "Send"

	// MaxTxLabelSize defines the maximum number of characters to be allowed on
	MaxTxLabelSize = 100

	// User-entered recipient IDs start at zero.
	serviceFeeDestinationID = -1
)

var (
	automaticCoinSelection = values.String(values.StrAutomatic)
	manualCoinSelection    = values.String(values.StrManual)
)

type Page struct {
	*load.Load
	// GenericPageModal defines methods such as ID() and OnAttachedToNavigator()
	// that helps this Page satisfy the app.Page interface. It also defines
	// helper methods for accessing the PageNavigator that displayed this page
	// and the root WindowNavigator.
	*app.GenericPageModal
	// modalLayout is initialized if this page will be displayed as a modal
	// rather than a full page. A modal display is used and a wallet selector is
	// displayed if this send page is opened from the home page.
	modalLayout *cryptomaterial.Modal

	pageContainer *widget.List

	walletDropdown  *components.WalletDropdown
	accountDropdown *components.AccountDropdown

	hideWalletDropdown, hideAdvancedOptions bool

	// recipient  *recipient
	recipients []*recipient

	infoButton cryptomaterial.IconButton
	// retryExchange cryptomaterial.Button // TODO not included in design
	nextButton      cryptomaterial.Button
	closeButton     cryptomaterial.Button
	addRecipientBtn *cryptomaterial.Clickable

	isFetchingExchangeRate bool
	exchangeRateResults    chan exchangeRateResult

	exchangeRate   float64
	usdExchangeSet bool
	confirmTxModal *sendConfirmModal

	*authoredTxData
	selectedWallet  sharedW.Asset
	feeRateSelector *components.FeeRateSelector

	toCoinSelection *cryptomaterial.Clickable
	advanceOptions  *cryptomaterial.Collapsible

	selectedUTXOs      selectedUTXOsInfo
	navigateToSyncBtn  cryptomaterial.Button
	currentIDRecipient int
	transactionReady   bool
}

type getPageFields func() pageFields

type exchangeRateResult struct {
	assetType libUtil.AssetType
	price     float64
}

type pageFields struct {
	exchangeRate           float64
	usdExchangeSet         bool
	isFetchingExchangeRate bool
}

type authoredTxData struct {
	destinationAddress  []string
	destinationAccount  []*sharedW.Account
	sourceAccount       *sharedW.Account
	txFee               string
	txFeeUSD            string
	serviceFee          string
	serviceFeeAddress   string
	totalCost           string
	totalCostUSD        string
	balanceAfterSend    string
	balanceAfterSendUSD string
	sendAmount          string
	sendAmountUSD       string
}

type selectedUTXOsInfo struct {
	sourceAccount    *sharedW.Account
	selectedUTXOs    []*sharedW.UnspentOutput
	totalUTXOsAmount int64
}

func NewSendPage(l *load.Load, wallet sharedW.Asset) *Page {
	pg := &Page{
		Load:                l,
		authoredTxData:      &authoredTxData{},
		exchangeRate:        -1,
		exchangeRateResults: make(chan exchangeRateResult, 1),
		navigateToSyncBtn:   l.Theme.Button(values.String(values.StrStartSync)),
		addRecipientBtn:     l.Theme.NewClickable(false),
		recipients:          make([]*recipient, 0),
	}

	if wallet == nil {
		// When this page is opened from the home page, the wallet to use is not
		// specified. This page will be opened as a modal and a wallet selector
		// will be displayed.
		pg.modalLayout = l.Theme.ModalFloatTitle(values.String(values.StrSend), pg.IsMobileView(), nil)
		pg.GenericPageModal = pg.modalLayout.GenericPageModal
		pg.hideWalletDropdown = false
		pg.hideAdvancedOptions = true
	} else {
		pg.GenericPageModal = app.NewGenericPageModal(SendPageID)
		pg.selectedWallet = wallet
		pg.hideWalletDropdown = true
		pg.hideAdvancedOptions = false
	}
	pg.initModalWalletSelector(wallet) // will auto select the first wallet in the dropdown as pg.selectedWallet
	callbackFunc := func() libUtil.AssetType {
		if pg.selectedWallet == nil {
			return libUtil.NilAsset
		}
		return pg.selectedWallet.GetAssetType()
	}
	pg.feeRateSelector = components.NewFeeRateSelector(l, callbackFunc).ShowSizeAndCost()
	pg.addRecipient()
	pg.initLayoutWidgets()
	pg.setAssetTypeForRecipients()
	return pg
}

func (pg *Page) addRecipient() {
	if pg.selectedWallet == nil {
		return
	}
	rc := newRecipient(pg.Load, pg.selectedWallet, pg.pageFields, pg.currentIDRecipient, pg.ParentWindow())
	rc.onAddressChanged(func() {
		pg.validateAndConstructTx()
	})

	rc.onAmountChanged(func() {
		pg.validateAndConstructTx()
	})

	rc.onDeleteRecipient(func(id int) {
		pg.removeRecipient(id)
	})

	if pg.accountDropdown != nil && pg.accountDropdown.SelectedAccount() != nil {
		rc.initializeAccountSelectors(pg.accountDropdown.SelectedAccount())
	}
	rc.amount.setExchangeRate(pg.exchangeRate)
	pg.recipients = append(pg.recipients, rc)
	pg.currentIDRecipient++
}

func (pg *Page) removeRecipient(id int) {
	for i, re := range pg.recipients {
		if re.id == id {
			pg.recipients = append(pg.recipients[:i], pg.recipients[i+1:]...)
			break
		}
	}

	pg.validateAndConstructTx()
}

func (pg *Page) pageFields() pageFields {
	return pageFields{
		exchangeRate:           pg.exchangeRate,
		usdExchangeSet:         pg.usdExchangeSet,
		isFetchingExchangeRate: pg.isFetchingExchangeRate,
	}
}

// initWalletSelector is used for the send modal for wallet selection.
func (pg *Page) initModalWalletSelector(wallet sharedW.Asset) {
	pg.walletDropdown = components.NewWalletDropdown(pg.Load).
		SetChangedCallback(func(w sharedW.Asset) {
			pg.transactionReady = false
			previousWallet := pg.selectedWallet
			pg.selectedWallet = w
			if pg.accountDropdown != nil && w != nil {
				if previousWallet != nil && previousWallet.GetAssetType() != w.GetAssetType() {
					pg.exchangeRate = -1
					pg.updateRecipientExchangeRate()
				}
				pg.setAssetTypeForRecipients()
				account := pg.sourceAccount
				if account != nil && account.WalletID != w.GetWalletID() {
					account = nil
				}
				pg.accountDropdown.Setup(w, account)
				go pg.feeRateSelector.UpdatedFeeRate(w)
				if pg.AssetsManager.ExchangeRateFetchingEnabled() {
					pg.fetchExchangeRate()
				}
			}

		}).
		Setup(wallet)
	if pg.selectedWallet == nil {
		pg.selectedWallet = pg.walletDropdown.SelectedWallet()
	}

	pg.accountDropdown = components.NewAccountDropdown(pg.Load).
		SetChangedCallback(func(account *sharedW.Account) {
			pg.initAccountsSelectorForRecipients(account)
			pg.validateAllRecipientsAmount()
			pg.validateAndConstructTx()
		}).
		AccountValidator(func(account *sharedW.Account) bool {
			if pg.selectedWallet == nil {
				return false
			}
			accountIsValid := account.Number != load.MaxInt32 && !pg.selectedWallet.IsWatchingOnlyWallet()

			if pg.selectedWallet.ReadBoolConfigValueForKey(sharedW.AccountMixerConfigSet, false) &&
				!pg.selectedWallet.ReadBoolConfigValueForKey(sharedW.SpendUnmixedFundsKey, false) {
				// Spending unmixed fund isn't permitted for the selected wallet

				// only mixed accounts can send to address/wallets for wallet with privacy setup
				// don't need to check account the same with destination account
				accountIsValid = account.Number == load.MixedAccountNumber(pg.selectedWallet)

				// For an Intra-Accounts transfer to happen the bare minimum expected is that:
				// 1. There is only one recipient instance available.
				// 2. Both (i.e. source and recipient) must use the same wallet.
				// 3. Source account selected must have a spendable balance
				// 4. Recipient's "Wallets" tab option must be active/on display.
				// 5. The destination and source accounts must be different.
				if len(pg.recipients) == 1 && !pg.recipients[0].isSendToAddress() && account.Balance.Spendable.ToInt() > 0 {
					if pg.recipients[0].selectedWallet.GetWalletName() == pg.selectedWallet.GetWalletName() {
						// If it is same wallet, make accounts different from the destination valid.
						accountIsValid = account != pg.recipients[0].destinationAccount()
					}
				}
			}

			return accountIsValid
		}).
		Setup(pg.selectedWallet)
}

// RestyleWidgets restyles select widgets to match the current theme. This is
// especially necessary when the dark mode setting is changed.
func (pg *Page) RestyleWidgets() {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.restyleWidgets()
	}
}

func (pg *Page) UpdateSelectedUTXOs(utxos []*sharedW.UnspentOutput) {
	pg.selectedUTXOs = selectedUTXOsInfo{
		selectedUTXOs: utxos,
		sourceAccount: pg.accountDropdown.SelectedAccount(),
	}
	if len(utxos) > 0 {
		for _, elem := range utxos {
			pg.selectedUTXOs.totalUTXOsAmount += elem.Amount.ToInt()
		}
	}
	if pg.modalLayout != nil {
		pg.validateAndConstructTx()
	}
}

// OnNavigatedTo is called when the page is about to be displayed and
// may be used to initialize page features that are only relevant when
// the page is displayed.
// Part of the load.Page interface.
func (pg *Page) OnNavigatedTo() {
	pg.RestyleWidgets()
	if pg.selectedWallet == nil {
		return
	}

	if !pg.selectedWallet.IsSynced() {
		// Events are disabled until the wallet is fully synced.
		return
	}

	pg.walletDropdown.ListenForTxNotifications(pg.ParentWindow()) // listener is stopped in OnNavigatedFrom()

	pg.usdExchangeSet = false
	if pg.AssetsManager.ExchangeRateFetchingEnabled() {
		pg.usdExchangeSet = pg.AssetsManager.RateSource.Ready()
		pg.fetchExchangeRate()
	}
	pg.validateAndConstructTx()

	if pg.selectedWallet.GetAssetType() == libUtil.BTCWalletAsset && pg.isFeerateAPIApproved() {
		// This API call may take sometime to return. Call this before and cache
		// results.
		// TODO: @Wisdom Why was this line necessary?
		// go load.GetAPIFeeRate(pg.selectedWallet)
		go pg.feeRateSelector.UpdatedFeeRate(pg.selectedWallet)
	}
}

// OnDarkModeChanged is triggered whenever the dark mode setting is changed
// to enable restyling UI elements where necessary.
// Satisfies the load.DarkModeChangeHandler interface.
func (pg *Page) OnDarkModeChanged(_ bool) {
	pg.RestyleWidgets()
}

func (pg *Page) fetchExchangeRate() {
	if pg.isFetchingExchangeRate {
		return
	}
	assetType := pg.selectedWallet.GetAssetType()
	market, err := utils.USDMarketFromAsset(assetType)
	if err != nil {
		log.Errorf("Unsupported asset type: %s", assetType)
		return
	}

	pg.isFetchingExchangeRate = true
	rates, window := pg.AssetsManager.RateSource, pg.ParentWindow()
	go func() {
		result := exchangeRateResult{assetType: assetType}
		if rate := rates.GetTicker(market, false); rate != nil {
			result.price = rate.LastTradePrice
		}
		pg.exchangeRateResults <- result
		window.Reload()
	}()
}

func (pg *Page) applyExchangeRate() {
	select {
	case result := <-pg.exchangeRateResults:
		pg.isFetchingExchangeRate = false
		if pg.selectedWallet == nil || !pg.AssetsManager.ExchangeRateFetchingEnabled() {
			return
		}
		if result.assetType != pg.selectedWallet.GetAssetType() {
			pg.fetchExchangeRate()
			return
		}
		if result.price > 0 {
			pg.exchangeRate = result.price
			pg.updateRecipientExchangeRate()
			pg.validateAndConstructTx()
		}
	default:
	}
}

func (pg *Page) validateAndConstructTx() {
	if pg.selectedWallet == nil || (pg.confirmTxModal != nil && pg.ParentWindow().TopModal() == pg.confirmTxModal) {
		return
	}
	// delete all the previous errors set earlier.
	pg.cleanAllRecipientErrors()

	if len(pg.recipients) > 0 && pg.isAllRecipientValidated() {
		pg.constructTx()
	} else {
		pg.clearEstimates()
		pg.showBalanceAfterSend()
	}
}

func (pg *Page) constructTx() {
	pg.transactionReady = false
	if pg.accountDropdown == nil {
		return
	}
	sourceAccount := pg.accountDropdown.SelectedAccount()
	if sourceAccount == nil || sourceAccount.WalletID != pg.selectedWallet.GetWalletID() {
		return
	}
	selectedUTXOs := make([]*sharedW.UnspentOutput, 0)
	if sourceAccount == pg.selectedUTXOs.sourceAccount {
		selectedUTXOs = pg.selectedUTXOs.selectedUTXOs
	}

	err := pg.selectedWallet.NewUnsignedTx(sourceAccount.Number, selectedUTXOs)
	if err != nil {
		pg.setRecipientsAmountErr(err)
		return
	}

	wal := pg.selectedWallet
	var totalAmount int64
	var maxRecipient *recipient
	for _, recipient := range pg.recipients {
		amount, sendMax := recipient.validAmount()
		err := wal.AddSendDestination(recipient.id, recipient.destinationAddress(), amount, sendMax)
		if err != nil {
			if strings.Contains(err.Error(), "amount") {
				recipient.amountValidationError(err.Error())
			} else {
				recipient.addressValidationError(err.Error())
			}
			pg.clearEstimates()
			return
		}
		if sendMax {
			maxRecipient = recipient
		} else {
			totalAmount += amount
		}
	}

	feeAddress, serviceFee := sendServiceFee(wal)
	if feeAddress != "" {
		if err := wal.AddSendDestination(serviceFeeDestinationID, feeAddress, serviceFee, false); err != nil {
			pg.setRecipientsAmountErr(fmt.Errorf("adding the service fee: %w", err))
			return
		}
	}

	feeAndSize, err := wal.EstimateFeeAndSize()
	if err != nil {
		pg.setRecipientsAmountErr(err)
		return
	}

	if maxRecipient != nil {
		// The wallet author uses the change output to pay the Send Max recipient.
		if feeAndSize.Change == nil {
			pg.setRecipientsAmountErr(fmt.Errorf("insufficient funds for the Send Max recipient"))
			return
		}
		maxRecipient.setAmount(feeAndSize.Change.UnitValue)
		totalAmount += feeAndSize.Change.UnitValue
	}
	feeAtom := feeAndSize.Fee.UnitValue
	totalCost := wal.ToAmount(totalAmount + serviceFee + feeAtom)
	spendableAmount := sourceAccount.Balance.Spendable.ToInt()
	if len(selectedUTXOs) > 0 {
		spendableAmount = pg.selectedUTXOs.totalUTXOsAmount
	}
	balanceAfterSend := wal.ToAmount(spendableAmount - totalCost.ToInt())

	// populate display data
	pg.txFee = wal.ToAmount(feeAtom).String()
	pg.serviceFeeAddress = feeAddress
	pg.serviceFee = ""
	if feeAddress != "" {
		pg.serviceFee = wal.ToAmount(serviceFee).String()
	}

	pg.feeRateSelector.EstSignedSize = fmt.Sprintf("%d Bytes", feeAndSize.EstimatedSignedSize)
	pg.feeRateSelector.TxFee = pg.txFee
	pg.feeRateSelector.SetFeerate(feeAndSize.FeeRate)
	pg.totalCost = totalCost.String()
	pg.balanceAfterSend = balanceAfterSend.String()
	pg.sendAmount = wal.ToAmount(totalAmount).String()
	pg.destinationAddress = pg.getDestinationAddresses()
	pg.destinationAccount = pg.getDestinationAccounts()
	pg.sourceAccount = sourceAccount

	if pg.exchangeRate != -1 && pg.usdExchangeSet {
		pg.feeRateSelector.USDExchangeSet = true
		pg.txFeeUSD = fmt.Sprintf("$%.4f", utils.CryptoToUSD(pg.exchangeRate, feeAndSize.Fee.CoinValue))
		pg.feeRateSelector.TxFeeUSD = pg.txFeeUSD
		pg.totalCostUSD = utils.FormatAsUSDString(pg.Printer, utils.CryptoToUSD(pg.exchangeRate, totalCost.ToCoin()))
		pg.balanceAfterSendUSD = utils.FormatAsUSDString(pg.Printer, utils.CryptoToUSD(pg.exchangeRate, balanceAfterSend.ToCoin()))

		usdAmount := utils.CryptoToUSD(pg.exchangeRate, wal.ToAmount(totalAmount).ToCoin())
		pg.sendAmountUSD = utils.FormatAsUSDString(pg.Printer, usdAmount)
	}
	pg.transactionReady = true
}

func sendServiceFee(asset sharedW.Asset) (address string, amount int64) {
	if asset != nil && asset.NetType() == libUtil.Mainnet {
		switch asset.GetAssetType() {
		case libUtil.BTCWalletAsset:
			return "bc1q98kfmrdkc8pp889tsdl8ylqj4cr09rhhd7up89", 1_000
		case libUtil.DCRWalletAsset:
			return "DsbyQ6vNipT5dRqYV1x6J7VXMWebbEYpDJP", 10_000
		}
	}
	return "", 0
}

func (pg *Page) isAllRecipientValidated() bool {
	isValid := true
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		isValid = isValid && recipient.isValidated()
	}
	return isValid
}

func (pg *Page) cleanAllRecipientErrors() {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.cleanAllErrors()
	}
}

func (pg *Page) updateRecipientExchangeRate() {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.amount.setExchangeRate(pg.exchangeRate)
	}
}

func (pg *Page) setAssetTypeForRecipients() {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.setDestinationAssetType(pg.selectedWallet.GetAssetType())
	}
}

func (pg *Page) initAccountsSelectorForRecipients(account *sharedW.Account) {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.initializeAccountSelectors(account)
	}
}

func (pg *Page) setRecipientsAmountErr(err error) {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.amountValidationError(err.Error())
	}
	pg.clearEstimates()
}

func (pg *Page) allRecipientsIsValid() bool {
	isValid := pg.selectedWallet != nil && pg.selectedWallet.IsSynced()
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		isValid = isValid && recipient.isValidated()
	}
	return isValid
}

func (pg *Page) validateAllRecipientsAmount() bool {
	isValid := true
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.validateAmount()
	}
	return isValid
}

func (pg *Page) resetRecipientsFields() {
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		recipient.resetFields()
	}
}

func (pg *Page) getDestinationAccounts() []*sharedW.Account {
	accounts := make([]*sharedW.Account, 0)
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		destinationAccount := recipient.destinationAccount()
		if destinationAccount != nil && !recipient.isSendToAddress() {
			accounts = append(accounts, destinationAccount)
		}
	}
	return accounts
}

func (pg *Page) getDestinationAddresses() []string {
	addresses := make([]string, 0)
	for i := range pg.recipients {
		recipient := pg.recipients[i]
		destinationAddress := recipient.destinationAddress()
		if destinationAddress != "" {
			addresses = append(addresses, destinationAddress)
		}
	}
	return addresses
}

func (pg *Page) showBalanceAfterSend() {
	if pg.accountDropdown != nil {
		sourceAccount := pg.accountDropdown.SelectedAccount()
		if sourceAccount == nil || sourceAccount.Balance == nil {
			return
		}
		balanceAfterSend := sourceAccount.Balance.Spendable
		pg.balanceAfterSend = balanceAfterSend.String()
		pg.balanceAfterSendUSD = utils.FormatAsUSDString(pg.Printer, utils.CryptoToUSD(pg.exchangeRate, balanceAfterSend.ToCoin()))
	}
}

func (pg *Page) clearEstimates() {
	pg.transactionReady = false
	pg.txFee = " - " + string(pg.selectedWallet.GetAssetType())
	pg.feeRateSelector.TxFee = pg.txFee
	pg.txFeeUSD = " - "
	pg.feeRateSelector.TxFeeUSD = pg.txFeeUSD
	pg.totalCost = " - " + string(pg.selectedWallet.GetAssetType())
	pg.totalCostUSD = " - "
	pg.balanceAfterSend = " - " + string(pg.selectedWallet.GetAssetType())
	pg.balanceAfterSendUSD = " - "
	pg.sendAmount = " - "
	pg.sendAmountUSD = " - "
	pg.feeRateSelector.SetFeerate(0)
}

// HandleUserInteractions is called just before Layout() to determine
// if any user interaction recently occurred on the page and may be
// used to update the page's UI components shortly before they are
// displayed.
// Part of the load.Page interface.
func (pg *Page) HandleUserInteractions(gtx C) {
	if pg.confirmTxModal != nil && pg.ParentWindow().TopModal() == pg.confirmTxModal {
		return
	}
	pg.applyExchangeRate()
	pg.walletDropdown.Handle(gtx)
	pg.accountDropdown.Handle(gtx)
	if pg.feeRateSelector.SaveRate.Clicked(gtx) {
		pg.feeRateSelector.OnEditRateClicked(pg.selectedWallet)
		pg.validateAndConstructTx()
	}

	pg.nextButton.SetEnabled(pg.transactionReady && pg.allRecipientsIsValid())

	if pg.infoButton.Button.Clicked(gtx) {
		textWithUnit := values.String(values.StrSend) + " " + string(pg.selectedWallet.GetAssetType())
		info := modal.NewCustomModal(pg.Load).
			Title(textWithUnit).
			Body(values.String(values.StrSendInfo)).
			SetPositiveButtonText(values.String(values.StrGotIt))
		pg.ParentWindow().ShowModal(info)
	}

	//TODO not included in design
	// if pg.retryExchange.Clicked(gtx) {
	// 	go pg.fetchExchangeRate()
	// }

	if pg.toCoinSelection.Clicked(gtx) {
		if (len(pg.getDestinationAddresses()) == len(pg.recipients)) || !pg.recipients[0].isSendToAddress() {
			pg.ParentNavigator().Display(NewManualCoinSelectionPage(pg.Load, pg))
		}
	}

	if pg.nextButton.Clicked(gtx) {
		if pg.transactionReady && pg.selectedWallet.IsUnsignedTxExist() {
			data := *pg.authoredTxData
			pg.confirmTxModal = newSendConfirmModal(pg.Load, &data, pg.selectedWallet, func(txHash string) {
				if pg.modalLayout == nil {
					transaction, err := pg.selectedWallet.GetTransactionRaw(txHash)
					if err != nil {
						log.Error("get transaction error: ", err)
					}
					pg.ParentNavigator().Display(txpage.NewTransactionDetailsPage(pg.Load, pg.selectedWallet, transaction))
				}
			})
			pg.confirmTxModal.exchangeRateSet = pg.exchangeRate != -1 && pg.usdExchangeSet
			// TODO handle if there are many description texts
			// this workaround shows the description text when there is only one recipient and does not show when have more than one recipient
			descriptionText := ""
			if len(pg.recipients) == 1 {
				descriptionText = pg.recipients[0].descriptionText()
			}
			pg.confirmTxModal.txLabel = descriptionText
			pg.confirmTxModal.txSent = func() {
				pg.resetRecipientsFields()
				pg.clearEstimates()
				if pg.modalLayout != nil {
					pg.modalLayout.Dismiss()
				}
			}

			pg.ParentWindow().ShowModal(pg.confirmTxModal)
		}
	}

	if pg.navigateToSyncBtn.Button.Clicked(gtx) {
		pg.ToggleSync(pg.selectedWallet, func(b bool) {
			pg.selectedWallet.SaveUserConfigValue(sharedW.AutoSyncConfigKey, b)
		})
	}

	if pg.addRecipientBtn.Clicked(gtx) {
		pg.addRecipient()
	}

	// handle recipient user interactions
	for _, re := range pg.recipients {
		re.HandleUserInteractions(gtx)
	}
}

// Handle is like HandleUserInteractions but Handle is called if this page is
// displayed as a modal while HandleUserInteractions is called if this page
// is displayed as a full page. Either Handle or HandleUserInteractions will
// be called just before Layout() is called to determine if any user interaction
// recently occurred on the modal or page and may be used to update any affected
// UI components shortly before they are displayed by the Layout() method.
func (pg *Page) Handle(gtx C) {
	if pg.modalLayout.BackdropClicked(gtx, true) || pg.closeButton.Clicked(gtx) {
		pg.modalLayout.Dismiss()
	} else {
		pg.HandleUserInteractions(gtx)
	}
}

// OnResume is called to initialize data and get UI elements ready to be
// displayed. This is called just before Handle() and Layout() are called (in
// that order).

// OnResume is like OnNavigatedTo but OnResume is called if this page is
// displayed as a modal while OnNavigatedTo is called if this page is displayed
// as a full page. Either OnResume or OnNavigatedTo is called to initialize
// data and get UI elements ready to be displayed. This is called just before
// Handle() and Layout() are called (in that order).
func (pg *Page) OnResume() {
	pg.OnNavigatedTo()
}

// OnDismiss is like OnNavigatedFrom but OnDismiss is called if this page is
// displayed as a modal while OnNavigatedFrom is called if this page is
// displayed as a full page. Either OnDismiss or OnNavigatedFrom is called
// after the modal is dismissed.
// NOTE: The modal may be re-displayed on the app's window, in which case
// OnResume() will be called again. This method should not destroy UI
// components unless they'll be recreated in the OnResume() method.
func (pg *Page) OnDismiss() {
	pg.OnNavigatedFrom()
}

// KeysToHandle returns a Filter's slice that describes a set of key combinations
// that this page wishes to capture. The HandleKeyPress() method will only be
// called when any of these key combinations is pressed.
// Satisfies the load.KeyEventHandler interface for receiving key events.
func (pg *Page) KeysToHandle() []event.Filter {
	return []event.Filter{key.FocusFilter{Target: pg}, key.Filter{Focus: pg, Name: key.NameTab, Optional: key.ModShift}}
}

// HandleKeyPress is called when one or more keys are pressed on the current
// window that match any of the key combinations returned by KeysToHandle().
// Satisfies the load.KeyEventHandler interface for receiving key events.
func (pg *Page) HandleKeyPress(_ *key.Event) {}

// OnNavigatedFrom is called when the page is about to be removed from
// the displayed window. This method should ideally be used to disable
// features that are irrelevant when the page is NOT displayed.
// NOTE: The page may be re-displayed on the app's window, in which case
// OnNavigatedTo() will be called again. This method should not destroy UI
// components unless they'll be recreated in the OnNavigatedTo() method.
// Part of the load.Page interface.
func (pg *Page) OnNavigatedFrom() {
	pg.walletDropdown.StopTxNtfnListener()
}

func (pg *Page) isFeerateAPIApproved() bool {
	return pg.AssetsManager.IsHTTPAPIPrivacyModeOff(libUtil.FeeRateHTTPAPI)
}
