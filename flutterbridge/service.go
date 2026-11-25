package flutterbridge

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"github.com/crypto-power/cryptopower/libwallet"
	sharedwallet "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

type Service struct {
	mu      sync.Mutex
	manager *libwallet.AssetsManager
	closed  bool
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
	ID        int    `json:"id"`
	Name      string `json:"name"`
	Asset     string `json:"asset"`
	WatchOnly bool   `json:"watchOnly"`
	Opened    bool   `json:"opened"`
	Locked    bool   `json:"locked"`
}

type walletParams struct {
	Asset         string `json:"asset"`
	Name          string `json:"name"`
	Passphrase    string `json:"passphrase"`
	Seed          string `json:"seed"`
	XPub          string `json:"extendedPublicKey"`
	SeedWordCount int    `json:"seedWordCount"`
	WalletID      int    `json:"walletId"`
}

type walletResult struct {
	ID    int    `json:"id"`
	Name  string `json:"name"`
	Asset string `json:"asset"`
}

type walletOverview struct {
	ID           int    `json:"id"`
	Name         string `json:"name"`
	Asset        string `json:"asset"`
	WatchOnly    bool   `json:"watchOnly"`
	BackupNeeded bool   `json:"backupNeeded"`
	Opened       bool   `json:"opened"`
	Locked       bool   `json:"locked"`
	AutoSync     bool   `json:"autoSync"`
	Synced       bool   `json:"synced"`
	Syncing      bool   `json:"syncing"`
	Peers        int32  `json:"peers"`
	BlockHeight  int32  `json:"blockHeight"`
	Total        string `json:"total"`
	Spendable    string `json:"spendable"`
	LockedFunds  string `json:"lockedFunds"`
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

type accountInfo struct {
	Number    int32  `json:"number"`
	Name      string `json:"name"`
	Total     string `json:"total"`
	Spendable string `json:"spendable"`
	Locked    string `json:"locked"`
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

	manager, err := libwallet.NewAssetsManager(rootDir, logDir, netType, "")
	if err != nil {
		return nil, fmt.Errorf("initialize wallet backend: %w", err)
	}

	return &Service{manager: manager}, nil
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

	var result any
	var err error
	switch req.Method {
	case "status":
		result, err = s.status()
	case "walletOverview":
		result, err = s.walletOverview(req.Params)
	case "setWalletAutoSync":
		result, err = s.setWalletAutoSync(req.Params)
	case "transactions":
		result, err = s.transactions(req.Params)
	case "unlockWallet":
		result, err = s.unlockWallet(req.Params)
	case "accounts":
		result, err = s.accounts(req.Params)
	case "createAccount":
		result, err = s.createAccount(req.Params)
	case "receiveAddress":
		result, err = s.receiveAddress(req.Params)
	case "renameWallet":
		result, err = s.renameWallet(req.Params)
	case "lockWallet":
		result, err = s.lockWallet(req.Params)
	case "openWallets":
		err = s.openWallets(req.Params)
		if err == nil {
			result, err = s.status()
		}
	case "createWallet":
		result, err = s.createWallet(req.Params)
	case "restoreWallet":
		result, err = s.restoreWallet(req.Params)
	case "importWatchOnly":
		result, err = s.importWatchOnly(req.Params)
	case "getSeed":
		result, err = s.getSeed(req.Params)
	case "close":
		s.manager.Shutdown()
		s.closed = true
		result = map[string]bool{"closed": true}
	default:
		err = fmt.Errorf("unknown method %q", req.Method)
	}
	if err != nil {
		return encodeResponse(response{ID: req.ID, Error: err.Error()})
	}
	return encodeResponse(response{ID: req.ID, Result: result})
}

func (s *Service) unlockWallet(params json.RawMessage) (walletOverview, error) {
	var input struct {
		WalletID   *int   `json:"walletId"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return walletOverview{}, errors.New("invalid unlockWallet parameters")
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
	if isWalletLocked(wallet) {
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
		result = append(result, accountInfo{
			Number:    account.Number,
			Name:      account.AccountName,
			Total:     account.Balance.Total.String(),
			Spendable: account.Balance.Spendable.String(),
			Locked:    account.Balance.Locked.String(),
		})
	}
	return map[string]any{"accounts": result}, nil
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
	return accountInfo{
		Number:    account.Number,
		Name:      account.AccountName,
		Total:     account.Balance.Total.String(),
		Spendable: account.Balance.Spendable.String(),
		Locked:    account.Balance.Locked.String(),
	}, nil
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
	transactions, err := wallet.GetTransactionsRaw(input.Offset, input.Limit, utils.TxFilterAll, newestFirst, "")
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
		"transactions": items,
		"hasMore":      int32(len(items)) == input.Limit,
	}, nil
}

// Close shuts down wallet workers and releases the wallet database.
func (s *Service) Close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	s.manager.Shutdown()
	s.closed = true
}

func (s *Service) status() (map[string]any, error) {
	wallets := s.manager.AllWallets()
	infos := make([]walletInfo, 0, len(wallets))
	for _, w := range wallets {
		infos = append(infos, walletInfo{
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
		"startupSecuritySet": s.manager.IsStartupSecuritySet(),
		"wallets":            infos,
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

	overview := walletOverview{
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
	overview.Total = balance.Total.String()
	overview.Spendable = balance.Spendable.String()
	overview.LockedFunds = balance.Locked.String()
	return overview, nil
}

func (s *Service) setWalletAutoSync(params json.RawMessage) (walletOverview, error) {
	var input struct {
		WalletID *int  `json:"walletId"`
		Enabled  *bool `json:"enabled"`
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
	if *input.Enabled {
		if !wallet.IsConnectedToNetwork() {
			if err := wallet.SpvSync(); err != nil {
				return walletOverview{}, fmt.Errorf("start wallet sync: %w", err)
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
	return summarizeWallet(w), nil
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
	return summarizeWallet(w), nil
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

func (s *Service) getSeed(params json.RawMessage) (string, error) {
	var input struct {
		WalletID   int    `json:"walletId"`
		Passphrase string `json:"passphrase"`
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return "", errors.New("invalid getSeed parameters")
	}
	if input.WalletID < 0 || input.Passphrase == "" {
		return "", errors.New("wallet id and passphrase are required")
	}
	w := s.manager.WalletWithID(input.WalletID)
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
