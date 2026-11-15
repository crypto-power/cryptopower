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
			Locked:    w.IsLocked(),
		})
	}
	return map[string]any{
		"network":            string(s.manager.NetType()),
		"startupSecuritySet": s.manager.IsStartupSecuritySet(),
		"wallets":            infos,
	}, nil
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
