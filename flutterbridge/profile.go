package flutterbridge

import (
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	shared "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/ethereum/go-ethereum/common"
	"github.com/tyler-smith/go-bip39"
)

var profileID = regexp.MustCompile("^[A-Z2-7]{26,}$")

func (s *Service) vault(id string) evm.Vault {
	dir := filepath.Join(s.manager.RootDir(), "evm", string(s.manager.NetType()))
	if id != "" {
		dir = filepath.Join(dir, "profiles", id)
	}
	return evm.Vault{File: filepath.Join(dir, "account.json")}
}

// Include vaults even when the last native member has been removed.
func (s *Service) vaultIDs() ([]string, error) {
	entries, err := os.ReadDir(filepath.Join(filepath.Dir(s.vault("").File), "profiles"))
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	var ids []string
	for _, entry := range entries {
		if !entry.IsDir() || !profileID.MatchString(entry.Name()) {
			continue
		}
		addr, _, err := s.vault(entry.Name()).Account()
		if err != nil {
			return nil, err
		}
		if addr != (common.Address{}) {
			ids = append(ids, entry.Name())
		}
	}
	return ids, nil
}

type profileInfo struct {
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	WalletID int      `json:"walletId"`
	Assets   []string `json:"assets"`
	Verified bool     `json:"verified"`
}

func (s *Service) profiles() (object, error) {
	rows := []*profileInfo{}
	byID := map[string]*profileInfo{}
	for _, w := range s.manager.AllWallets() {
		p := w.WalletProfile()
		if p.ID == "" {
			continue
		}
		row := byID[p.ID]
		if row == nil {
			row = &profileInfo{ID: p.ID, Name: p.Name, WalletID: w.GetWalletID(), Verified: w.IsWalletBackedUp()}
			byID[p.ID] = row
			rows = append(rows, row)
		}
		if w.GetWalletID() < row.WalletID {
			row.WalletID = w.GetWalletID()
		}
		row.Assets = append(row.Assets, w.GetAssetType().String())
	}
	ids, err := s.vaultIDs()
	if err != nil {
		return nil, err
	}
	for _, id := range ids {
		if row := byID[id]; row != nil {
			row.Assets = append(row.Assets, "EVM")
		}
	}
	return object{"profiles": rows, "mainnet": s.manager.NetType() == utils.Mainnet, "evm": len(evm.Networks(string(s.manager.NetType()))) > 0}, nil
}

type profileParams struct {
	Name, Passphrase, Seed, Asset string
	WalletID                      *int
	Assets                        []string
	ConfirmMainnet, Sync          bool
}

// profileCall runs under the service lock. A verified member is the only
// source of recovery material for additions. Never return it to the UI.
func (s *Service) profileCall(req request) (walletResult, error) {
	var in profileParams
	var result walletResult
	if json.Unmarshal(req.Params, &in) != nil || len([]rune(strings.TrimSpace(in.Passphrase))) < 10 {
		return result, errors.New("use a spending password of at least 10 characters")
	}
	profile := shared.Profile{ID: rand.Text(), Name: strings.TrimSpace(in.Name)}
	existing := map[string]bool{}
	switch req.Method {
	case "createProfile":
		if in.Seed != "" {
			return result, errors.New("use restore for an existing recovery phrase")
		}
		in.Assets = []string{in.Asset}
	case "restoreProfile":
		in.Seed = strings.Join(strings.Fields(in.Seed), " ")
		if len(strings.Fields(in.Seed)) != 24 || !bip39.IsMnemonicValid(in.Seed) {
			return result, errors.New("enter a valid 24-word BIP39 recovery phrase")
		}
		in.Assets = []string{"BTC", "LTC", "DCR"}
		if len(evm.Networks(string(s.manager.NetType()))) > 0 {
			in.Assets = append(in.Assets, "EVM")
		}
	case "addProfileAssets":
		w, err := s.getLoadedWallet(in.WalletID)
		if err != nil {
			return result, err
		}
		profile = w.WalletProfile()
		if !profileID.MatchString(profile.ID) || !w.IsWalletBackedUp() {
			return result, errors.New("verify the profile backup first")
		}
		in.Seed, err = w.DecryptSeed(in.Passphrase)
		if err != nil {
			return result, errors.New("incorrect spending password")
		}
		result = summarizeWallet(w)
	default:
		return result, errors.New("unknown profile operation")
	}
	if profile.Name == "" || len(in.Assets) == 0 {
		return result, errors.New("choose a profile name and assets")
	}
	for _, w := range s.manager.AllWallets() {
		other := w.WalletProfile()
		if other.ID == profile.ID {
			existing[w.GetAssetType().String()] = true
		} else if strings.EqualFold(other.Name, profile.Name) {
			return result, errors.New("profile name already in use")
		}
	}
	var native []utils.AssetType
	addEVM := false
	for _, symbol := range in.Assets {
		if existing[symbol] {
			return result, errors.New("asset already enabled")
		}
		existing[symbol] = true
		if symbol == "EVM" {
			if in.Seed == "" || len(evm.Networks(string(s.manager.NetType()))) == 0 {
				return result, errors.New("EVM unavailable")
			}
			if s.manager.NetType() == utils.Mainnet && !in.ConfirmMainnet {
				return result, errors.New("confirm mainnet account creation")
			}
			ids, err := s.vaultIDs()
			if err != nil {
				return result, err
			}
			for _, id := range append(ids, "") {
				v := s.vault(id)
				addr, _, err := v.Account()
				if err != nil {
					return result, err
				}
				if addr != (common.Address{}) && (id == profile.ID || evm.MatchesAddress(in.Seed, addr)) {
					return result, errors.New("EVM account already exists")
				}
			}
			addEVM = true
			continue
		}
		asset, err := parseAsset(symbol)
		if err != nil || symbol != asset.String() {
			return result, errors.New("invalid profile asset")
		}
		exists, err := s.manager.DoesWalletNameExist(profile.Name + " · " + symbol)
		if err != nil {
			return result, err
		}
		if exists {
			return result, fmt.Errorf("%s wallet name already exists", symbol)
		}
		if in.Seed != "" {
			id, err := s.manager.WalletWithSeed(asset, in.Seed, shared.WordSeed24)
			if err != nil {
				return result, err
			}
			if id >= 0 {
				return result, fmt.Errorf("a %s wallet already uses this phrase", symbol)
			}
		}
		native = append(native, asset)
	}
	// Avoid destructive rollback of a published wallet. Persist membership
	// with each member so Add assets can resume after an interrupted write.
	var members []shared.Asset
	for i, asset := range native {
		w, err := s.manager.ProfileWallet(asset, profile, in.Passphrase, in.Seed)
		if err != nil {
			return result, fmt.Errorf("could not enable %s. Check Wallets and use Add assets to resume", asset)
		}
		members = append(members, w)
		if i == 0 {
			result = summarizeWallet(w)
		}
	}
	if addEVM {
		if err := s.vault(profile.ID).Create(in.Passphrase, in.Seed, true); err != nil {
			return result, errors.New("could not enable EVM. Use Add assets to retry")
		}
	}
	if in.Sync && in.Seed != "" {
		if addEVM && (s.manager.IsPrivacyModeOn() || s.discoverEVM(profile.ID) != nil) {
			result.SyncWarning = "Wallet saved. Open your EVM networks to refresh balances and activity."
		}
		for _, member := range members {
			if s.manager.IsPrivacyModeOn() || startManualWalletSync(member, in.Passphrase) != nil {
				result.SyncWarning = "Wallet saved. Open Wallets to start sync for any offline assets."
			}
		}
	}
	return result, nil
}
