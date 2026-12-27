package flutterbridge

import (
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"

	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	sharedwallet "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

type Service struct {
	instantDraft                  *instantDraft
	instantBalances               sync.Map
	chainReview                   *chainReview
	chainAddresses, chainBalances sync.Map
	evmReview                     *evm.Review
	evmBalances                   sync.Map
	evmDiscovery                  sync.Map
	logs                          *diagnosticLogs
	balanceRevision               atomic.Uint64
	rateRevision                  atomic.Uint64
	proposalRevision              atomic.Uint64
	dexReview                     *dexReview
	dexCancel                     func()
	dexStream                     *dexBookStream
	alerts                        transactionAlerts
	mu                            sync.Mutex
	manager                       *libwallet.AssetsManager
	closed                        bool
	startupLocked                 bool
	activity                      map[int]*activity
	job                           *operation
	operations                    map[uint64]*operation
	publicFeed                    atomic.Pointer[[]object]
	sequence                      uint64
	draft                         *sendDraft
	quote                         *quote
}

type request struct {
	Version int             `json:"version"`
	ID      string          `json:"id"`
	Method  string          `json:"method"`
	Params  json.RawMessage `json:"params"`
}

type response struct {
	Version int    `json:"version"`
	ID      string `json:"id"`
	Result  any    `json:"result,omitempty"`
	Error   string `json:"error,omitempty"`
}

const protocolVersion = 1

type walletInfo struct {
	Instant   bool   `json:"instant,omitempty"`
	ID        int    `json:"id"`
	Name      string `json:"name"`
	Asset     string `json:"asset"`
	WatchOnly bool   `json:"watchOnly"`
	Opened    bool   `json:"opened"`
	Locked    bool   `json:"locked"`
}

type walletParams struct {
	Instant       bool   `json:"instant,omitempty"`
	Asset         string `json:"asset"`
	Name          string `json:"name"`
	Passphrase    string `json:"passphrase"`
	Seed          string `json:"seed"`
	XPub          string `json:"extendedPublicKey"`
	SeedWordCount int    `json:"seedWordCount"`
	WalletID      int    `json:"walletId"`
}

type walletResult struct {
	SyncWarning string `json:"syncWarning,omitempty"`
	ID          int    `json:"id"`
	Name        string `json:"name"`
	Asset       string `json:"asset"`
}

type walletOverview struct {
	Instant           bool          `json:"instant,omitempty"`
	BitcoinMixer      bool          `json:"bitcoinMixer,omitempty"`
	Mixer             *mixerSummary `json:"mixer,omitempty"`
	ActivitySupported bool          `json:"activitySupported"`
	ID                int           `json:"id"`
	Name              string        `json:"name"`
	Asset             string        `json:"asset"`
	WatchOnly         bool          `json:"watchOnly"`
	BackupNeeded      bool          `json:"backupNeeded"`
	Opened            bool          `json:"opened"`
	Locked            bool          `json:"locked"`
	AutoSync          bool          `json:"autoSync"`
	Synced            bool          `json:"synced"`
	Syncing           bool          `json:"syncing"`
	Peers             int32         `json:"peers"`
	BlockHeight       int32         `json:"blockHeight"`
	Total             string        `json:"total"`
	Spendable         string        `json:"spendable"`
	LockedFunds       string        `json:"lockedFunds"`
}

type transactionInfo struct {
	Hash        string `json:"hash"`
	Type        string `json:"type"`
	Timestamp   int64  `json:"timestamp"`
	BlockHeight int32  `json:"blockHeight"`
	Direction   int32  `json:"direction"`
	Amount      string `json:"amount"`
	Fee         string `json:"fee"`
	Label       string `json:"label"`
}

type transactionInputInfo struct {
	PreviousOutpoint string `json:"previousOutpoint"`
	Amount           string `json:"amount"`
	AccountNumber    int32  `json:"accountNumber"`
	AccountName      string `json:"accountName,omitempty"`
}

type transactionOutputInfo struct {
	Index         int32  `json:"index"`
	Amount        string `json:"amount"`
	ScriptType    string `json:"scriptType"`
	Address       string `json:"address"`
	Internal      bool   `json:"internal"`
	AccountNumber int32  `json:"accountNumber"`
	AccountName   string `json:"accountName,omitempty"`
}

type transactionDetailsInfo struct {
	transactionInfo
	ExplorerURL           string                  `json:"explorerUrl,omitempty"`
	BestHeight            int32                   `json:"bestHeight"`
	RequiredConfirmations int32                   `json:"requiredConfirmations"`
	Version               int32                   `json:"version"`
	LockTime              int32                   `json:"lockTime"`
	Size                  int                     `json:"size"`
	FeeRate               int64                   `json:"feeRate"`
	Inputs                []transactionInputInfo  `json:"inputs"`
	Outputs               []transactionOutputInfo `json:"outputs"`
}

type accountInfo struct {
	Number                  int32  `json:"number"`
	Name                    string `json:"name"`
	Total                   string `json:"total"`
	Spendable               string `json:"spendable"`
	Locked                  string `json:"locked"`
	ImmatureReward          string `json:"immatureReward"`
	ImmatureStakeGeneration string `json:"immatureStakeGeneration"`
	LockedByTickets         string `json:"lockedByTickets"`
	VotingAuthority         string `json:"votingAuthority"`
	ExternalKeyCount        int32  `json:"externalKeyCount"`
	InternalKeyCount        int32  `json:"internalKeyCount"`
	ImportedKeyCount        int32  `json:"importedKeyCount"`
	CanSend                 bool   `json:"canSend"`
	CanSendReceive          bool   `json:"canSendReceive"`
}

type accountDetailsResult struct {
	accountInfo
	HDPath            string `json:"hdPath"`
	ExtendedPublicKey string `json:"extendedPublicKey"`
}

func summarizeAccount(wallet sharedwallet.Asset, account *sharedwallet.Account) accountInfo {
	balance := account.Balance
	return accountInfo{
		Number:                  account.Number,
		Name:                    account.AccountName,
		Total:                   assetAmountString(balance.Total),
		Spendable:               assetAmountString(balance.Spendable),
		Locked:                  assetAmountString(balance.Locked),
		ImmatureReward:          assetAmountString(balance.ImmatureReward),
		ImmatureStakeGeneration: assetAmountString(balance.ImmatureStakeGeneration),
		LockedByTickets:         assetAmountString(balance.LockedByTickets),
		VotingAuthority:         assetAmountString(balance.VotingAuthority),
		ExternalKeyCount:        account.ExternalKeyCount,
		InternalKeyCount:        account.InternalKeyCount,
		ImportedKeyCount:        account.ImportedKeyCount,
		CanSend:                 accountCanSpend(wallet, account.Number),
		CanSendReceive:          accountCanSendReceive(wallet, account.Number),
	}
}

func accountCanSendReceive(wallet sharedwallet.Asset, accountNumber int32) bool {
	if accountNumber == int32(^uint32(0)>>1) {
		return false
	}
	dcrWallet, ok := wallet.(interface {
		MixedAccountNumber() int32
	})
	return !ok || accountNumber != dcrWallet.MixedAccountNumber()
}

func assetAmountString(amount sharedwallet.AssetAmount) string {
	if amount == nil {
		return "0"
	}
	return amount.String()
}

// NewService opens the existing wallet database in rootDir for network.
func NewService(rootDir, network string) (*Service, error) {
	if !filepath.IsAbs(rootDir) {
		return nil, errors.New("wallet data directory must be an absolute path")
	}

	netType := utils.ToNetworkType(network)
	if netType == utils.Unknown {
		return nil, fmt.Errorf("unsupported network %q", network)
	}
	if err := os.MkdirAll(rootDir, utils.UserFilePerm); err != nil {
		return nil, fmt.Errorf("create wallet data directory: %w", err)
	}

	logDir := filepath.Join(rootDir, "logs", string(netType))
	if err := os.MkdirAll(logDir, utils.UserFilePerm); err != nil {
		return nil, fmt.Errorf("create wallet log directory: %w", err)
	}

	logs := newDiagnosticLogs(rootDir, netType)
	logs.register(true)
	manager, err := libwallet.NewAssetsManager(rootDir, logDir, netType, "")
	if err != nil {
		logs.register(false)
		logs.close()
		return nil, fmt.Errorf("initialize wallet backend: %w", err)
	}

	s := &Service{manager: manager, startupLocked: manager.VerifyStartupPassphrase("") != nil, activity: make(map[int]*activity)}
	s.logs = logs
	if netType == utils.Testnet {
		s.restorePublicFeed()
	}
	s.startLogging()
	manager.ListenForRate(func() { s.rateRevision.Add(1); s.rateUpdated() })
	return s, nil
}

// Call dispatches a versioned JSON request and returns a JSON response.
// Sensitive values are accepted only by explicit wallet operations; callers
// must not log request or response payloads.
func (s *Service) Call(payload string) string {
	var req request
	if err := json.Unmarshal([]byte(payload), &req); err != nil {
		return encodeResponse(response{Error: "invalid request"})
	}
	if req.ID == "" || req.Method == "" {
		return encodeResponse(response{ID: req.ID, Error: "request id and method are required"})
	}
	if req.Version != protocolVersion {
		return encodeResponse(response{ID: req.ID, Error: "unsupported protocol version"})
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	if s.closed {
		return encodeResponse(response{ID: req.ID, Error: "wallet service is closed"})
	}

	if s.startupLocked && req.Method != "status" && req.Method != "openWallets" && req.Method != "close" {
		return encodeResponse(response{ID: req.ID, Error: "startup password required"})
	}
	s.reapOperations()
	if req.Method == "deleteWallet" {
		for _, op := range s.operations {
			if op.service == "vsp" && !op.finished() {
				return encodeResponse(response{ID: req.ID, Error: "wait for the VSP refresh to finish"})
			}
		}
	}
	if s.job != nil {
		switch req.Method {
		case "settings", "rates", "operation", "cancelOperation", "close", "walletActivity", "status", "applicationLog", "walletLog":
		case "setPreference":
			var p featureParams
			if json.Unmarshal(req.Params, &p) != nil || p.Name == "startup" || p.Name == "privacy" || p.Name == "logLevel" {
				return encodeResponse(response{ID: req.ID, Error: "Finish the current wallet operation before changing this setting."})
			}
			// Diagnostics have their own locks and remain available during jobs.
		default:
			return encodeResponse(response{ID: req.ID, Error: "a wallet operation is in progress"})
		}
	}
	var result any
	var err error
	switch req.Method {
	case "status":
		result, err = s.status()
	case "evmRefreshAssets", "evmWallets", "evmStatus", "evmCreate", "evmRestore", "evmGetSeed", "evmVerifySeed", "evmBalance", "evmSpeedUp", "evmReview", "evmSend", "evmReceipt", "evmHistory", "evmInspectToken", "evmImportToken", "evmRemoveToken":
		result, err = s.evmCall(req)
	case "recordLaunch":
		// Store this independently of wallet creation. A user may dismiss the
		// tutorial and return later to restore a wallet.
		const key = "flutterOnboardingShown"
		var seen bool
		s.manager.ReadAppConfigValue(key, &seen)
		if !seen {
			s.manager.SaveAppConfigValue(key, true)
		}
		result = object{"firstLaunch": !seen && !s.manager.IsStartupSecuritySet() && len(s.manager.AllWallets()) == 0}
	case "instantRefresh", "instantPrepare", "instantSend":
		result, err = s.instantCall(req)
	case "walletOverview":
		result, err = s.walletOverview(req.Params)
	case "setWalletAutoSync":
		result, err = s.setWalletAutoSync(req.Params)
	case "transactions":
		result, err = s.transactions(req.Params)
	case "transactionDetails":
		result, err = s.transactionDetails(req.Params)
	case "openWallet", "unlockWallet":
		result, err = s.openWallet(req.Params, req.Method == "unlockWallet")
	case "accounts":
		result, err = s.accounts(req.Params)
	case "createAccount":
		result, err = s.createAccount(req.Params)
	case "renameAccount":
		result, err = s.renameAccount(req.Params)
	case "accountDetails":
		result, err = s.accountDetails(req.Params)
	case "receiveAddress":
		result, err = s.receiveAddress(req.Params)
	case "renameWallet":
		result, err = s.renameWallet(req.Params)
	case "changeWalletPassphrase":
		err = s.changeWalletPassphrase(req.Params)
		if err == nil {
			result, err = s.status()
		}
	case "deleteWallet":
		err = s.deleteWallet(req.Params)
		if err == nil {
			result, err = s.status()
		}
	case "lockWallet":
		result, err = s.lockWallet(req.Params)
	case "sendPrepare":
		result, err = s.sendPrepare(req.Params)
	case "sendBroadcast":
		result, err = s.sendBroadcast(req.Params)
	case "openWallets":
		err = s.openWallets(req.Params)
		if err == nil {
			s.startupLocked = false
			result, err = s.status()
		}
	case "chainAddress", "chainBalance", "chainHistory", "chainLocal", "chainReview", "chainSend":
		result, err = s.chainCall(req)
	case "profiles":
		result, err = s.profiles()
	case "createProfile", "restoreProfile", "addProfileAssets":
		result, err = s.profileCall(req)
	case "createWallet":
		result, err = s.createWallet(req.Params)
	case "restoreWallet":
		result, err = s.restoreWallet(req.Params)
	case "importWatchOnly":
		result, err = s.importWatchOnly(req.Params)
	case "validateAddress", "signMessage", "verifyMessage":
		result, err = s.walletMessage(req.Method, req.Params)
	case "verifySeed":
		result, err = s.verifySeed(req.Params)
	case "getSeed":
		result, err = s.getSeed(req.Params)
	case "close":
		s.shutdown()
		s.closed = true
		result = map[string]bool{"closed": true}
	default:
		result, err = s.feature(req)
	}
	if err != nil {
		return encodeResponse(response{ID: req.ID, Error: err.Error()})
	}
	return encodeResponse(response{ID: req.ID, Result: result})
}

// Opening a wallet makes balances and history available after startup
// authentication. Access to private keys is a separate, explicit operation.
func (s *Service) openWallet(params json.RawMessage, unlock bool) (walletOverview, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return walletOverview{}, errors.New("invalid wallet opening parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 {
		return walletOverview{}, errors.New("wallet id is required")
	}
	wallet := s.manager.WalletWithID(*input.WalletID)
	if wallet == nil {
		return walletOverview{}, errors.New("wallet not found")
	}
	if !wallet.WalletOpened() {
		if err := wallet.OpenWallet(); err != nil {
			return walletOverview{}, fmt.Errorf("open wallet: %w", err)
		}
	}
	if unlock && isWalletLocked(wallet) {
		if input.Passphrase == "" {
			return walletOverview{}, errors.New("wallet passphrase is required")
		}
		if err := wallet.UnlockWallet(input.Passphrase); err != nil {
			return walletOverview{}, fmt.Errorf("unlock wallet: %w", err)
		}
	}
	return s.walletOverviewFor(*input.WalletID)
}

func (s *Service) accounts(params json.RawMessage) (map[string]any, error) {
	var input struct {
		WalletID *int `json:"walletId"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return nil, errors.New("invalid accounts parameters")
	}
	wallet, err := s.getOpenWallet(input.WalletID)
	if err != nil {
		return nil, err
	}
	accounts, err := wallet.GetAccountsRaw()
	if err != nil {
		return nil, fmt.Errorf("get wallet accounts: %w", err)
	}
	result := make([]accountInfo, 0, len(accounts.Accounts))
	for _, account := range accounts.Accounts {
		result = append(result, summarizeAccount(wallet, account))
	}
	return map[string]any{
		"accounts": result, "reviewedSend": true, "network": s.manager.NetType(),
		"synced": wallet.IsSynced(), "syncing": wallet.IsSyncing(), "rescanning": wallet.IsRescanning(),
	}, nil
}

func (s *Service) createAccount(params json.RawMessage) (accountInfo, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Name       string `json:"name"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return accountInfo{}, errors.New("invalid createAccount parameters")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return accountInfo{}, err
	}
	if wallet.IsWatchingOnlyWallet() {
		return accountInfo{}, errors.New("cannot create an account in a watch-only wallet")
	}
	name := strings.TrimSpace(input.Name)
	if name == "" || input.Passphrase == "" {
		return accountInfo{}, errors.New("account name and wallet passphrase are required")
	}
	wasLocked := wallet.IsLocked()
	number, err := wallet.CreateNewAccount(name, input.Passphrase)
	if err != nil {
		return accountInfo{}, fmt.Errorf("create wallet account: %w", err)
	}
	if !wasLocked && wallet.IsLocked() {
		if err := wallet.UnlockWallet(input.Passphrase); err != nil {
			return accountInfo{}, fmt.Errorf("unlock wallet after account creation: %w", err)
		}
	}
	account, err := wallet.GetAccount(number)
	if err != nil {
		return accountInfo{}, fmt.Errorf("get created wallet account: %w", err)
	}
	return summarizeAccount(wallet, account), nil
}

func (s *Service) renameAccount(params json.RawMessage) (accountInfo, error) {
	var input struct {
		WalletID      *int   `json:"walletId"`
		AccountNumber *int32 `json:"accountNumber"`
		Name          string `json:"name"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return accountInfo{}, errors.New("invalid renameAccount parameters")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return accountInfo{}, err
	}
	if input.AccountNumber == nil {
		return accountInfo{}, errors.New("account number is required")
	}
	name := strings.TrimSpace(input.Name)
	if name == "" {
		return accountInfo{}, errors.New("account name is required")
	}
	if err := wallet.RenameAccount(*input.AccountNumber, name); err != nil {
		return accountInfo{}, fmt.Errorf("rename wallet account: %w", err)
	}
	account, err := wallet.GetAccount(*input.AccountNumber)
	if err != nil {
		return accountInfo{}, fmt.Errorf("get renamed wallet account: %w", err)
	}
	return summarizeAccount(wallet, account), nil
}

func (s *Service) accountDetails(params json.RawMessage) (accountDetailsResult, error) {
	var input struct {
		WalletID      *int   `json:"walletId"`
		AccountNumber *int32 `json:"accountNumber"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return accountDetailsResult{}, errors.New("invalid accountDetails parameters")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return accountDetailsResult{}, err
	}
	if input.AccountNumber == nil || *input.AccountNumber < 0 {
		return accountDetailsResult{}, errors.New("account number is required")
	}
	account, err := wallet.GetAccount(*input.AccountNumber)
	if err != nil {
		return accountDetailsResult{}, fmt.Errorf("get wallet account: %w", err)
	}
	var hdPath, extendedPublicKey string
	if *input.AccountNumber != int32(^uint32(0)>>1) {
		hdPathWallet, ok := wallet.(interface {
			HDPathForAccount(int32) (string, error)
		})
		if !ok {
			return accountDetailsResult{}, errors.New("wallet does not expose account paths")
		}
		hdPath, err = hdPathWallet.HDPathForAccount(*input.AccountNumber)
		if err != nil {
			return accountDetailsResult{}, fmt.Errorf("get account derivation path: %w", err)
		}
		extendedPublicKey, err = wallet.GetExtendedPubKey(*input.AccountNumber)
		if err != nil {
			return accountDetailsResult{}, fmt.Errorf("get account extended public key: %w", err)
		}
	}
	return accountDetailsResult{
		accountInfo:       summarizeAccount(wallet, account),
		HDPath:            hdPath,
		ExtendedPublicKey: extendedPublicKey,
	}, nil
}

// Accept only the decimal format shown on the confirmation screen.
// big.Rat also accepts fractions, exponents and non-decimal bases.
var coinDecimal = regexp.MustCompile(`^[0-9]{1,19}([.][0-9]{1,8})?$`)

func parseCoinAmount(amount string) (int64, error) {
	amount = strings.TrimSpace(amount)
	if !coinDecimal.MatchString(amount) {
		return 0, errors.New("enter a positive decimal amount with up to 8 decimal places")
	}
	rat, ok := new(big.Rat).SetString(amount)
	if !ok || rat.Sign() <= 0 {
		return 0, errors.New("amount must be a positive coin value")
	}
	rat.Mul(rat, big.NewRat(100000000, 1))
	if !rat.IsInt() {
		return 0, errors.New("amount has more than 8 decimal places")
	}
	value := rat.Num()
	if !value.IsInt64() {
		return 0, errors.New("amount is too large")
	}
	return value.Int64(), nil
}

func (s *Service) receiveAddress(params json.RawMessage) (map[string]string, error) {
	var input struct {
		WalletID      *int   `json:"walletId"`
		AccountNumber *int32 `json:"accountNumber"`
		Next          bool   `json:"next"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return nil, errors.New("invalid receiveAddress parameters")
	}
	wallet, err := s.getOpenWallet(input.WalletID)
	if err != nil {
		return nil, err
	}
	if input.AccountNumber == nil || *input.AccountNumber < 0 {
		return nil, errors.New("account number is required")
	}
	if !accountCanSendReceive(wallet, *input.AccountNumber) {
		return nil, errors.New("unavailable receiving account")
	}
	var address string
	if input.Next {
		address, err = wallet.NextAddress(*input.AccountNumber)
	} else {
		address, err = wallet.CurrentAddress(*input.AccountNumber)
	}
	if err != nil {
		return nil, fmt.Errorf("get receive address: %w", err)
	}
	return map[string]string{"address": address}, nil
}

func (s *Service) renameWallet(params json.RawMessage) (walletResult, error) {
	var input struct {
		WalletID *int   `json:"walletId"`
		Name     string `json:"name"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return walletResult{}, errors.New("invalid renameWallet parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 {
		return walletResult{}, errors.New("wallet id is required")
	}
	name := strings.TrimSpace(input.Name)
	if name == "" {
		return walletResult{}, errors.New("wallet name is required")
	}
	wallet := s.manager.WalletWithID(*input.WalletID)
	if wallet == nil {
		return walletResult{}, errors.New("wallet not found")
	}
	if err := wallet.RenameWallet(name); err != nil {
		return walletResult{}, fmt.Errorf("rename wallet: %w", err)
	}
	return summarizeWallet(wallet), nil
}

func (s *Service) changeWalletPassphrase(params json.RawMessage) error {
	var input struct {
		WalletID    *int   `json:"walletId"`
		OldPassword string `json:"oldPassphrase"`
		NewPassword string `json:"newPassphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return errors.New("invalid changeWalletPassphrase parameters")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return err
	}
	if wallet.IsWatchingOnlyWallet() {
		return errors.New("watch-only wallets do not have private passphrases")
	}
	if input.OldPassword == "" || input.NewPassword == "" {
		return errors.New("old and new wallet passphrases are required")
	}
	if err := wallet.ChangePrivatePassphraseForWallet(
		input.OldPassword,
		input.NewPassword,
		sharedwallet.PassphraseTypePass,
	); err != nil {
		return fmt.Errorf("change wallet passphrase: %w", err)
	}
	return nil
}

func (s *Service) deleteWallet(params json.RawMessage) error {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return errors.New("invalid deleteWallet parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 {
		return errors.New("wallet id is required")
	}
	wallet := s.manager.WalletWithID(*input.WalletID)
	s.unwatch(*input.WalletID)
	if err := s.manager.DeleteWallet(*input.WalletID, input.Passphrase); err != nil {
		return fmt.Errorf("delete wallet: %w", err)
	}
	s.instantBalances.Delete(wallet)
	if s.instantDraft != nil && s.instantDraft.wallet == wallet {
		s.instantDraft = nil
	}
	return nil
}

func (s *Service) lockWallet(params json.RawMessage) (walletOverview, error) {
	var input struct {
		WalletID *int `json:"walletId"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return walletOverview{}, errors.New("invalid lockWallet parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 {
		return walletOverview{}, errors.New("wallet id is required")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return walletOverview{}, err
	}
	if wallet.IsWatchingOnlyWallet() {
		return walletOverview{}, errors.New("watch-only wallets cannot be locked")
	}
	wallet.LockWallet()
	return s.walletOverviewFor(*input.WalletID)
}

func (s *Service) getOpenWallet(walletID *int) (sharedwallet.Asset, error) {
	return s.getLoadedWallet(walletID)
}

func (s *Service) getLoadedWallet(walletID *int) (sharedwallet.Asset, error) {
	if walletID == nil || *walletID < 0 {
		return nil, errors.New("wallet id is required")
	}
	wallet := s.manager.WalletWithID(*walletID)
	if wallet == nil {
		return nil, errors.New("wallet not found")
	}
	if !wallet.WalletOpened() {
		return nil, errors.New("wallet is not open")
	}
	return wallet, nil
}

func (s *Service) transactions(params json.RawMessage) (map[string]any, error) {
	var input struct {
		WalletID    *int  `json:"walletId"`
		Offset      int32 `json:"offset"`
		Limit       int32 `json:"limit"`
		NewestFirst *bool `json:"newestFirst"`
		Staking     bool  `json:"staking"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return nil, errors.New("invalid transactions parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 {
		return nil, errors.New("wallet id is required")
	}
	if input.Offset < 0 || input.Limit < 1 || input.Limit > 100 {
		return nil, errors.New("transaction offset must be non-negative and limit must be between 1 and 100")
	}
	wallet := s.manager.WalletWithID(*input.WalletID)
	if wallet == nil {
		return nil, errors.New("wallet not found")
	}
	if !wallet.WalletOpened() {
		return nil, errors.New("wallet is not open")
	}

	newestFirst := true
	if input.NewestFirst != nil {
		newestFirst = *input.NewestFirst
	}
	// TxFilterAll covers regular, mixed and coinbase transactions only.
	filter := utils.TxFilterAll
	if input.Staking {
		if wallet.GetAssetType() != utils.DCRWalletAsset {
			return nil, errors.New("staking transactions require a DCR wallet")
		}
		filter = utils.TxFilterStaking
	}
	transactions, err := wallet.GetTransactionsRaw(input.Offset, input.Limit, filter, newestFirst, "")
	if err != nil {
		return nil, fmt.Errorf("get wallet transactions: %w", err)
	}

	items := make([]transactionInfo, 0, len(transactions))
	for _, tx := range transactions {
		items = append(items, transactionInfo{
			Hash:        tx.Hash,
			Type:        tx.Type,
			Timestamp:   tx.Timestamp,
			BlockHeight: tx.BlockHeight,
			Direction:   tx.Direction,
			Amount:      wallet.ToAmount(tx.Amount).String(),
			Fee:         wallet.ToAmount(tx.Fee).String(),
			Label:       tx.Label,
		})
	}
	return map[string]any{
		"transactions":          items,
		"bestHeight":            wallet.GetBestBlockHeight(),
		"requiredConfirmations": wallet.RequiredConfirmations(),
		"hasMore":               int32(len(items)) == input.Limit,
	}, nil
}

func (s *Service) transactionDetails(params json.RawMessage) (transactionDetailsInfo, error) {
	var input struct {
		WalletID *int   `json:"walletId"`
		Hash     string `json:"hash"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return transactionDetailsInfo{}, errors.New("invalid transactionDetails parameters")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return transactionDetailsInfo{}, err
	}
	hash := strings.TrimSpace(input.Hash)
	if hash == "" {
		return transactionDetailsInfo{}, errors.New("transaction hash is required")
	}
	tx, err := wallet.GetTransactionRaw(hash)
	if err != nil {
		return transactionDetailsInfo{}, fmt.Errorf("get wallet transaction: %w", err)
	}
	// A transaction can use many outputs from the same account. Look up
	// each name once and keep the account number when a name is unavailable.
	names := make(map[int32]string)
	accountName := func(number int32) string {
		if number < 0 {
			return ""
		}
		if name, ok := names[number]; ok {
			return name
		}
		name, _ := wallet.AccountName(number)
		names[number] = name
		return name
	}
	inputs := make([]transactionInputInfo, 0, len(tx.Inputs))
	for _, txInput := range tx.Inputs {
		if txInput == nil {
			return transactionDetailsInfo{}, errors.New("wallet transaction contains an invalid input")
		}
		inputs = append(inputs, transactionInputInfo{
			PreviousOutpoint: txInput.PreviousOutpoint,
			Amount:           wallet.ToAmount(txInput.Amount).String(),
			AccountNumber:    txInput.AccountNumber,
			AccountName:      accountName(txInput.AccountNumber),
		})
	}
	outputs := make([]transactionOutputInfo, 0, len(tx.Outputs))
	for _, txOutput := range tx.Outputs {
		if txOutput == nil {
			return transactionDetailsInfo{}, errors.New("wallet transaction contains an invalid output")
		}
		outputs = append(outputs, transactionOutputInfo{
			Index:         txOutput.Index,
			Amount:        wallet.ToAmount(txOutput.Amount).String(),
			ScriptType:    txOutput.ScriptType,
			Address:       txOutput.Address,
			Internal:      txOutput.Internal,
			AccountNumber: txOutput.AccountNumber,
			AccountName:   accountName(txOutput.AccountNumber),
		})
	}
	return transactionDetailsInfo{
		transactionInfo: transactionInfo{
			Hash:        tx.Hash,
			Type:        tx.Type,
			Timestamp:   tx.Timestamp,
			BlockHeight: tx.BlockHeight,
			Direction:   tx.Direction,
			Amount:      wallet.ToAmount(tx.Amount).String(),
			Fee:         wallet.ToAmount(tx.Fee).String(),
			Label:       tx.Label,
		},
		ExplorerURL:           s.manager.BlockExplorerURLForTx(wallet.GetAssetType(), tx.Hash),
		BestHeight:            wallet.GetBestBlockHeight(),
		RequiredConfirmations: wallet.RequiredConfirmations(),
		Version:               tx.Version,
		LockTime:              tx.LockTime,
		Size:                  tx.Size,
		FeeRate:               tx.FeeRate,
		Inputs:                inputs,
		Outputs:               outputs,
	}, nil
}

// Close shuts down wallet workers and releases the wallet database.
func (s *Service) Close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	s.shutdown()
	s.closed = true
}

func (s *Service) status() (map[string]any, error) {
	if s.startupLocked {
		return object{"network": s.manager.NetType(), "startupSecuritySet": true, "startupLocked": true, "wallets": []walletInfo{}}, nil
	}
	wallets := s.manager.AllWallets()
	infos := make([]walletInfo, 0, len(wallets))
	var networks []object
	for _, p := range s.verifiedProfiles() {
		for _, chain := range s.profileChains(p.ID) {
			balances, _ := s.chainBalances.Load("profile/" + p.ID + "/" + chain)
			networks = append(networks, object{"walletId": p.WalletID, "name": p.Name, "chain": chain, "network": s.manager.NetType(), "usdtEnabled": s.usdtEnabled(p.ID, chain), "balances": balances})
		}
	}
	for _, w := range wallets {
		infos = append(infos, walletInfo{
			Instant:   isInstant(w),
			ID:        w.GetWalletID(),
			Name:      w.GetWalletName(),
			Asset:     w.GetAssetType().String(),
			WatchOnly: w.IsWatchingOnlyWallet(),
			Opened:    w.WalletOpened(),
			Locked:    isWalletLocked(w),
		})
	}
	return map[string]any{
		"network":            string(s.manager.NetType()),
		"startupSecuritySet": s.manager.IsStartupSecuritySet(), "startupLocked": false, "settings": s.settings(),
		"wallets":         infos,
		"profileNetworks": networks,
		"evmAvailable":    len(evm.Networks(string(s.manager.NetType()))) > 0,
	}, nil
}

func (s *Service) walletOverview(params json.RawMessage) (walletOverview, error) {
	var input struct {
		WalletID *int `json:"walletId"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return walletOverview{}, errors.New("invalid wallet overview parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 {
		return walletOverview{}, errors.New("wallet id is required")
	}
	return s.walletOverviewFor(*input.WalletID)
}

func (s *Service) walletOverviewFor(walletID int) (walletOverview, error) {
	wallet := s.manager.WalletWithID(walletID)
	if wallet == nil {
		return walletOverview{}, errors.New("wallet not found")
	}

	overview := walletOverview{ActivitySupported: true,
		ID:           wallet.GetWalletID(),
		Name:         wallet.GetWalletName(),
		Asset:        wallet.GetAssetType().String(),
		WatchOnly:    wallet.IsWatchingOnlyWallet(),
		BackupNeeded: !wallet.IsWalletBackedUp(),
		Opened:       wallet.WalletOpened(),
		Locked:       isWalletLocked(wallet),
		AutoSync:     wallet.ReadBoolConfigValueForKey(sharedwallet.AutoSyncConfigKey, false),
		Synced:       wallet.IsSynced(),
		Syncing:      wallet.IsSyncing(),
		Peers:        wallet.ConnectedPeers(),
	}
	if isInstant(wallet) {
		overview.Instant = true
		overview.AutoSync = false
		if v, ok := s.instantBalances.Load(wallet); ok && overview.Opened {
			overview.Total = v.(string)
		}
		return overview, nil
	}
	if block := wallet.GetBestBlock(); block != nil {
		overview.BlockHeight = block.Height
	}
	if !overview.Opened {
		return overview, nil
	}

	balance, err := wallet.GetWalletBalance()
	if err != nil {
		return walletOverview{}, fmt.Errorf("get wallet balance: %w", err)
	}
	overview.BitcoinMixer = btcMixerFor(wallet) != nil
	overview.Mixer = activeMixerSummary(wallet)
	overview.Total = balance.Total.String()
	overview.Spendable = balance.Spendable.String()
	overview.LockedFunds = balance.Locked.String()
	return overview, nil
}

func (s *Service) setWalletAutoSync(params json.RawMessage) (walletOverview, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Enabled    *bool  `json:"enabled"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return walletOverview{}, errors.New("invalid setWalletAutoSync parameters")
	}
	if input.WalletID == nil || *input.WalletID < 0 || input.Enabled == nil {
		return walletOverview{}, errors.New("wallet id and auto-sync state are required")
	}

	wallet := s.manager.WalletWithID(*input.WalletID)
	if wallet == nil {
		return walletOverview{}, errors.New("wallet not found")
	}
	if isInstant(wallet) {
		return walletOverview{}, errors.New("Instant wallets use explorer refresh instead of SPV")
	}
	if *input.Enabled {
		if !wallet.IsConnectedToNetwork() {
			if err := startManualWalletSync(wallet, input.Passphrase); err != nil {
				return walletOverview{}, err
			}
		}
	} else if wallet.IsConnectedToNetwork() {
		wallet.EnableSyncShuttingDown()
		wallet.CancelSync()
	}
	wallet.SaveUserConfigValue(sharedwallet.AutoSyncConfigKey, *input.Enabled)
	return s.walletOverviewFor(*input.WalletID)
}

func isWalletLocked(wallet sharedwallet.Asset) bool {
	return !wallet.IsWatchingOnlyWallet() && wallet.IsLocked()
}

func (s *Service) openWallets(params json.RawMessage) error {
	var input struct {
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return errors.New("invalid openWallets parameters")
	}
	return s.manager.OpenWallets(input.Passphrase)
}

func (s *Service) createWallet(params json.RawMessage) (walletResult, error) {
	input, err := parseWalletParams(params)
	if err != nil {
		return walletResult{}, err
	}
	if strings.TrimSpace(input.Name) == "" || input.Passphrase == "" {
		return walletResult{}, errors.New("wallet name and passphrase are required")
	}
	asset, err := parseAsset(input.Asset)
	if err != nil {
		return walletResult{}, err
	}
	seedType, err := parseSeedType(input.SeedWordCount)
	if err != nil {
		return walletResult{}, err
	}

	exists, err := s.manager.DoesWalletNameExist(input.Name)
	if err != nil {
		return walletResult{}, err
	}
	if exists {
		return walletResult{}, errors.New("a wallet with that name already exists")
	}

	if input.Instant && s.manager.NetType() != utils.Mainnet {
		return walletResult{}, errInstantNetwork
	}
	var w sharedwallet.Asset
	switch asset {
	case utils.DCRWalletAsset:
		w, err = s.manager.CreateNewDCRWallet(input.Name, input.Passphrase, sharedwallet.PassphraseTypePass, seedType)
	case utils.BTCWalletAsset:
		w, err = s.manager.CreateNewBTCWallet(input.Name, input.Passphrase, sharedwallet.PassphraseTypePass, seedType)
	case utils.LTCWalletAsset:
		w, err = s.manager.CreateNewLTCWallet(input.Name, input.Passphrase, sharedwallet.PassphraseTypePass, seedType)
	}
	if err != nil {
		return walletResult{}, err
	}
	return summarizeWallet(w), configureInstant(w, input.Instant)
}

func (s *Service) restoreWallet(params json.RawMessage) (walletResult, error) {
	input, err := parseWalletParams(params)
	if err != nil {
		return walletResult{}, err
	}
	if strings.TrimSpace(input.Name) == "" || input.Passphrase == "" || strings.TrimSpace(input.Seed) == "" {
		return walletResult{}, errors.New("wallet name, passphrase, and seed are required")
	}
	asset, err := parseAsset(input.Asset)
	if err != nil {
		return walletResult{}, err
	}
	seedType, err := parseSeedType(input.SeedWordCount)
	if err != nil {
		return walletResult{}, err
	}
	exists, err := s.manager.DoesWalletNameExist(input.Name)
	if err != nil {
		return walletResult{}, err
	}
	if exists {
		return walletResult{}, errors.New("a wallet with that name already exists")
	}

	if input.Instant && s.manager.NetType() != utils.Mainnet {
		return walletResult{}, errInstantNetwork
	}
	var w sharedwallet.Asset
	switch asset {
	case utils.DCRWalletAsset:
		w, err = s.manager.RestoreDCRWallet(input.Name, input.Seed, input.Passphrase, seedType, sharedwallet.PassphraseTypePass)
	case utils.BTCWalletAsset:
		w, err = s.manager.RestoreBTCWallet(input.Name, input.Seed, input.Passphrase, seedType, sharedwallet.PassphraseTypePass)
	case utils.LTCWalletAsset:
		w, err = s.manager.RestoreLTCWallet(input.Name, input.Seed, input.Passphrase, seedType, sharedwallet.PassphraseTypePass)
	}
	if err != nil {
		return walletResult{}, err
	}
	return summarizeWallet(w), configureInstant(w, input.Instant)
}

func (s *Service) importWatchOnly(params json.RawMessage) (walletResult, error) {
	input, err := parseWalletParams(params)
	if err != nil {
		return walletResult{}, err
	}
	if strings.TrimSpace(input.Name) == "" || strings.TrimSpace(input.XPub) == "" {
		return walletResult{}, errors.New("wallet name and extended public key are required")
	}
	asset, err := parseAsset(input.Asset)
	if err != nil {
		return walletResult{}, err
	}
	exists, err := s.manager.DoesWalletNameExist(input.Name)
	if err != nil {
		return walletResult{}, err
	}
	if exists {
		return walletResult{}, errors.New("a wallet with that name already exists")
	}

	var w sharedwallet.Asset
	switch asset {
	case utils.DCRWalletAsset:
		w, err = s.manager.CreateNewDCRWatchOnlyWallet(input.Name, input.XPub)
	case utils.BTCWalletAsset:
		w, err = s.manager.CreateNewBTCWatchOnlyWallet(input.Name, input.XPub)
	case utils.LTCWalletAsset:
		w, err = s.manager.CreateNewLTCWatchOnlyWallet(input.Name, input.XPub)
	}
	if err != nil {
		return walletResult{}, err
	}
	return summarizeWallet(w), nil
}

func (s *Service) walletMessage(method string, params json.RawMessage) (map[string]any, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Address    string `json:"address"`
		Message    string `json:"message"`
		Signature  string `json:"signature"`
		Passphrase string `json:"passphrase"`
	}
	if json.Unmarshal(params, &input) != nil {
		return nil, errors.New("invalid message parameters")
	}
	wallet, err := s.getLoadedWallet(input.WalletID)
	if err != nil {
		return nil, err
	}
	address := strings.TrimSpace(input.Address)
	if !wallet.IsAddressValid(address) {
		return nil, errors.New("invalid address")
	}
	if method == "validateAddress" {
		return map[string]any{"owned": wallet.HaveAddress(address)}, nil
	}
	if strings.TrimSpace(input.Message) == "" {
		return nil, errors.New("message is required")
	}
	if method == "verifyMessage" {
		valid, err := wallet.VerifyMessage(address, input.Message, strings.TrimSpace(input.Signature))
		return map[string]any{"valid": err == nil && valid}, nil
	}
	if method != "signMessage" || input.Passphrase == "" || wallet.IsWatchingOnlyWallet() || !wallet.HaveAddress(address) {
		return nil, errors.New("an owned address and spending password are required")
	}
	sig, err := wallet.SignMessage(input.Passphrase, address, input.Message)
	if err != nil {
		return nil, errors.New("could not sign message")
	}
	return map[string]any{"signature": utils.EncodeBase64(sig)}, nil
}

func (s *Service) verifySeed(params json.RawMessage) (map[string]bool, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Passphrase string `json:"passphrase"`
		Seed       string `json:"seed"`
	}
	if json.Unmarshal(params, &input) != nil || input.WalletID == nil || input.Passphrase == "" || input.Seed == "" {
		return nil, errors.New("wallet id, seed and passphrase are required")
	}
	if *input.WalletID < 0 {
		row, err := s.seedProfile(*input.WalletID)
		if err != nil {
			return nil, err
		}
		ok, err := s.seedVault(row.ID).Verify(input.Passphrase, input.Seed)
		if err != nil || !ok {
			return nil, errors.New("could not verify seed backup")
		}
		return map[string]bool{"verified": true}, nil
	}
	w := s.manager.WalletWithID(*input.WalletID)
	if w == nil || w.IsWatchingOnlyWallet() {
		return nil, errors.New("wallet unavailable")
	}
	ok, err := w.VerifySeedForWallet(input.Seed, input.Passphrase)
	if err != nil || !ok {
		return nil, errors.New("could not verify seed backup")
	}
	return map[string]bool{"verified": true}, nil
}

func (s *Service) getSeed(params json.RawMessage) (string, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return "", errors.New("invalid getSeed parameters")
	}
	if input.WalletID == nil || input.Passphrase == "" {
		return "", errors.New("wallet id and passphrase are required")
	}
	if *input.WalletID < 0 {
		row, err := s.seedProfile(*input.WalletID)
		if err != nil {
			return "", err
		}
		return s.seedVault(row.ID).Seed(input.Passphrase)
	}
	w := s.manager.WalletWithID(*input.WalletID)
	if w == nil {
		return "", errors.New("wallet not found")
	}
	return w.DecryptSeed(input.Passphrase)
}

func parseWalletParams(params json.RawMessage) (walletParams, error) {
	var input walletParams
	if err := json.Unmarshal(params, &input); err != nil {
		return walletParams{}, errors.New("invalid wallet parameters")
	}
	return input, nil
}

func parseAsset(value string) (utils.AssetType, error) {
	switch strings.ToUpper(strings.TrimSpace(value)) {
	case "DCR":
		return utils.DCRWalletAsset, nil
	case "BTC":
		return utils.BTCWalletAsset, nil
	case "LTC":
		return utils.LTCWalletAsset, nil
	default:
		return "", fmt.Errorf("unsupported asset %q", value)
	}
}

func parseSeedType(wordCount int) (sharedwallet.WordSeedType, error) {
	switch wordCount {
	case 12:
		return sharedwallet.WordSeed12, nil
	case 24:
		return sharedwallet.WordSeed24, nil
	case 33:
		return sharedwallet.WordSeed33, nil
	default:
		return 0, errors.New("seed word count must be 12, 24, or 33")
	}
}

func summarizeWallet(w sharedwallet.Asset) walletResult {
	return walletResult{
		ID:    w.GetWalletID(),
		Name:  w.GetWalletName(),
		Asset: w.GetAssetType().String(),
	}
}

func encodeResponse(value response) string {
	value.Version = protocolVersion
	encoded, err := json.Marshal(value)
	if err != nil {
		return `{"error":"encode response failed"}`
	}
	return string(encoded)
}
