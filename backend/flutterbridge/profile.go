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

	"github.com/crypto-power/cryptopower/libwallet/assets/chains"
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

type profileVault struct {
	id         string
	address    common.Address
	unreadable bool
}

// Reserve unreadable entries without preventing access to other accounts.
// Include vaults even when the last native member has been removed.
func (s *Service) profileVaults() ([]profileVault, error) {
	entries, err := os.ReadDir(filepath.Join(filepath.Dir(s.vault("").File), "profiles"))
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	var vaults []profileVault
	for _, entry := range entries {
		if !entry.IsDir() || !profileID.MatchString(entry.Name()) {
			continue
		}
		addr, _, err := s.vault(entry.Name()).Account()
		if err != nil || addr != (common.Address{}) {
			vaults = append(vaults, profileVault{id: entry.Name(), address: addr, unreadable: err != nil})
		}
	}
	return vaults, nil
}

type profileInfo struct {
	EVMAssets      []string        `json:"evmAssets"`
	USDT           map[string]bool `json:"usdt"`
	EVMUnavailable bool            `json:"evmUnavailable,omitempty"`
	ID             string          `json:"id"`
	Name           string          `json:"name"`
	WalletID       int             `json:"walletId"`
	Assets         []string        `json:"assets"`
	Verified       bool            `json:"verified"`
}

func (s *Service) profiles() (object, error) {
	rows, err := s.seedProfiles()
	if err != nil {
		return nil, err
	}
	if rows == nil {
		rows = []*profileInfo{}
	}
	byID := map[string]*profileInfo{}
	for _, row := range rows {
		byID[row.ID] = row
	}
	var standalone []string
	for _, w := range s.manager.AllWallets() {
		p := w.WalletProfile()
		if p.ID == "" {
			standalone = append(standalone, w.GetAssetType().String())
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
	for _, row := range rows {
		row.USDT = map[string]bool{}
		for _, chain := range s.profileChains(row.ID) {
			row.Assets = append(row.Assets, chain)
			row.USDT[chain] = s.usdtEnabled(row.ID, chain)
		}
	}
	vaults, err := s.profileVaults()
	if err != nil {
		return nil, err
	}
	for _, vault := range vaults {
		if row := byID[vault.id]; row != nil {
			row.EVMAssets = s.evmSelection(row.ID)
			row.EVMUnavailable = vault.unreadable
			row.Assets = append(row.Assets, "EVM")
		}
	}
	return object{"standalone": standalone, "profiles": rows, "network": s.manager.NetType(), "networks": evm.Networks(string(s.manager.NetType())), "mainnet": s.manager.NetType() == utils.Mainnet, "evm": len(evm.Networks(string(s.manager.NetType()))) > 0}, nil
}

type profileParams struct {
	Instant                        bool
	HideChains                     []string
	Name, Passphrase, Seed, Asset  string
	WalletID                       *int
	EVMAssets                      []string
	USDT                           map[string]bool
	Assets                         []string
	ConfirmMainnet, Sync, SeedOnly bool
}

// profileCall runs under the service lock. A verified member is the only
// source of recovery material for additions. Never return it to the UI.
func (s *Service) profileCall(req request) (walletResult, error) {
	var in profileParams
	var result walletResult
	if json.Unmarshal(req.Params, &in) != nil || len([]rune(strings.TrimSpace(in.Passphrase))) < 10 {
		return result, errors.New("use a spending password of at least 10 characters")
	}
	if in.Instant && s.manager.NetType() != utils.Mainnet {
		return result, errInstantNetwork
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
		if _, ok := s.chainClient(); ok {
			in.Assets = append(in.Assets, "SOL", "TRX")
		}
		if len(evm.Networks(string(s.manager.NetType()))) > 0 {
			in.Assets = append(in.Assets, "EVM")
		}
	case "addProfileAssets":
		source, decrypt, err := s.profileSource(in.WalletID)
		if err != nil {
			return result, err
		}
		profile = source
		in.Seed, err = decrypt(in.Passphrase)
		if err != nil {
			return result, errors.New("incorrect spending password")
		}
		result = walletResult{ID: *in.WalletID, Name: profile.Name, Asset: "PROFILE"}
		if *in.WalletID >= 0 {
			result = summarizeWallet(s.manager.WalletWithID(*in.WalletID))
		}
	default:
		return result, errors.New("unknown profile operation")
	}
	if profile.Name == "" || (len(in.Assets) == 0 && in.EVMAssets == nil && len(in.USDT) == 0 && len(in.HideChains) == 0) {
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
	if in.SeedOnly && req.Method != "addProfileAssets" {
		return s.createSeedProfile(profile, in.Passphrase, in.Seed)
	}
	for _, chain := range s.profileChains(profile.ID) {
		existing[chain] = true
	}
	addChains := make(map[string]string)
	var native []utils.AssetType
	addEVM := false
	for _, symbol := range in.Assets {
		if existing[symbol] {
			return result, errors.New("asset already enabled")
		}
		existing[symbol] = true
		if symbol == "SOL" || symbol == "TRX" {
			if _, ok := s.chainClient(); !ok || in.Seed == "" {
				return result, errors.New("network unavailable")
			}
			if s.manager.NetType() == utils.Mainnet && !in.ConfirmMainnet {
				return result, errors.New("confirm mainnet profile account creation")
			}
			address, err := chains.Address(in.Seed, symbol)
			if err != nil {
				return result, err
			}
			addChains[symbol] = address
			continue
		}
		if symbol == "EVM" {
			if in.Seed == "" || len(evm.Networks(string(s.manager.NetType()))) == 0 {
				return result, errors.New("EVM unavailable")
			}
			if s.manager.NetType() == utils.Mainnet && !in.ConfirmMainnet {
				return result, errors.New("confirm mainnet account creation")
			}
			vaults, err := s.profileVaults()
			if err != nil {
				return result, err
			}
			// Duplicate checks cover all readable accounts. A broken sibling
			// cannot claim an address, but its own path remains reserved.
			standalone, _, _ := s.vault("").Account()
			for _, vault := range append(vaults, profileVault{address: standalone}) {
				if vault.id == profile.ID && vault.unreadable {
					return result, errors.New("this profile's EVM account is unreadable and cannot be overwritten")
				}
				if vault.id == profile.ID || (vault.address != (common.Address{}) && evm.MatchesAddress(in.Seed, vault.address)) {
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
	if in.EVMAssets != nil || len(in.USDT) > 0 || len(in.HideChains) > 0 {
		if req.Method != "addProfileAssets" || (s.manager.NetType() == utils.Mainnet && !in.ConfirmMainnet) {
			return result, errors.New("confirm asset changes")
		}
		for _, chain := range in.HideChains {
			if (chain != "SOL" && chain != "TRX") || !existing[chain] || addChains[chain] != "" || in.USDT[chain] {
				return result, errors.New("invalid network selection")
			}
		}
		for chain := range in.USDT {
			if (chain != "SOL" && chain != "TRX") || (!existing[chain] && addChains[chain] == "") {
				return result, errors.New("enable the network first")
			}
		}
		if in.EVMAssets != nil {
			if !validSelection(evm.Networks(string(s.manager.NetType())), in.EVMAssets) || (addEVM && len(in.EVMAssets) == 0) {
				return result, errors.New("invalid network or token selection")
			}
			if !addEVM {
				addr, verified, err := s.vault(profile.ID).Account()
				if err != nil || !verified || !evm.MatchesAddress(in.Seed, addr) {
					return result, errors.New("profile account unavailable")
				}
			}
		}
	}
	// Avoid destructive rollback of a published wallet. Persist membership
	// with each member so Add assets can resume after an interrupted write.
	var members []shared.Asset
	for i, asset := range native {
		w, err := s.manager.ProfileWallet(asset, profile, in.Passphrase, in.Seed)
		if err != nil {
			return result, fmt.Errorf("could not enable %s. Check Wallets and use Add assets to resume", asset)
		}
		if err := configureInstant(w, in.Instant); err != nil {
			return result, err
		}
		members = append(members, w)
		if i == 0 {
			result = summarizeWallet(w)
		}
	}
	if in.EVMAssets != nil {
		raw, _ := json.Marshal(in.EVMAssets)
		key := "profile/" + profile.ID + "/evmAssets"
		s.manager.SaveAppConfigValue(key, string(raw))
		var saved string
		s.manager.ReadAppConfigValue(key, &saved)
		if saved != string(raw) {
			return result, errors.New("could not save network selection")
		}
	}
	for chain, on := range in.USDT {
		s.manager.SaveAppConfigValue("profile/"+profile.ID+"/"+chain+"/hideUSDT", !on)
		if s.usdtEnabled(profile.ID, chain) != on {
			return result, errors.New("could not save token selection")
		}
	}
	if addEVM {
		if err := s.vault(profile.ID).Create(in.Passphrase, in.Seed, true); err != nil {
			return result, errors.New("could not enable EVM. Use Add assets to retry")
		}
	}
	for chain, address := range addChains {
		key := "profile/" + profile.ID + "/" + chain
		s.savePublicAddress(key, address)
		s.manager.SaveAppConfigValue(key, true)
		var active bool
		s.manager.ReadAppConfigValue(key, &active)
		if !active {
			return result, fmt.Errorf("could not save %s. Use Add assets to retry", chain)
		}
	}
	// Hide only the network. Retain the backup, address and transaction history.
	for _, chain := range in.HideChains {
		key := "profile/" + profile.ID + "/" + chain
		s.manager.SaveAppConfigValue(key, false)
		var active bool
		s.manager.ReadAppConfigValue(key, &active)
		if active {
			return result, errors.New("could not hide network")
		}
	}
	s.balanceRevision.Add(1)
	if in.Sync && in.Seed != "" {
		if (addEVM || len(in.EVMAssets) > 0) && (s.manager.IsPrivacyModeOn() || s.discoverEVM(profile.ID) != nil) {
			result.SyncWarning = "Wallet saved. Open your EVM networks to refresh balances and activity."
		}
		for _, member := range members {
			if isInstant(member) {
				continue
			}
			if s.manager.IsPrivacyModeOn() || startManualWalletSync(member, in.Passphrase) != nil {
				result.SyncWarning = "Wallet saved. Open Wallets to start sync for any offline assets."
			}
		}
	}
	return result, nil
}
