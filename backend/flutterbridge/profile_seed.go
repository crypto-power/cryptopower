package flutterbridge

import (
	"errors"
	"hash/crc32"
	"os"
	"path/filepath"
	"strings"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	shared "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/ethereum/go-ethereum/common"
)

// A profile created alongside standalone wallets can own its encrypted
// backup independently. Only account.json enables an EVM account.
func (s *Service) seedVault(id string) evm.Vault {
	return evm.Vault{File: filepath.Join(filepath.Dir(s.vault(id).File), "seed.json")}
}

// Negative handles are reserved for profile operations. Native wallet IDs
// are nonnegative. Never resolve an ambiguous handle.
func profileHandle(id string) int {
	return -1 - int(crc32.ChecksumIEEE([]byte(id))&0x7fffffff)
}

func (s *Service) seedProfiles() ([]*profileInfo, error) {
	entries, err := os.ReadDir(filepath.Join(filepath.Dir(s.vault("").File), "profiles"))
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	var rows []*profileInfo
	seen := map[int]bool{}
	for _, entry := range entries {
		id := entry.Name()
		if !entry.IsDir() || !profileID.MatchString(id) {
			continue
		}
		addr, verified, err := s.seedVault(id).Account()
		if err != nil {
			continue
		}
		if addr == (common.Address{}) {
			continue
		}
		handle := profileHandle(id)
		if seen[handle] {
			return nil, errors.New("ambiguous profile identifier")
		}
		seen[handle] = true
		var name string
		s.manager.ReadAppConfigValue("profile/"+id+"/name", &name)
		if name == "" {
			name = "Wallet · " + id[:8]
		}
		rows = append(rows, &profileInfo{ID: id, Name: name, WalletID: handle, Verified: verified, Assets: []string{}})
	}
	return rows, nil
}

func (s *Service) seedProfile(handle int) (*profileInfo, error) {
	rows, err := s.seedProfiles()
	if err != nil {
		return nil, err
	}
	for _, row := range rows {
		if row.WalletID == handle {
			return row, nil
		}
	}
	return nil, errors.New("profile unavailable")
}

func (s *Service) createSeedProfile(profile shared.Profile, password, seed string) (walletResult, error) {
	var result walletResult
	rows, err := s.seedProfiles()
	if err != nil {
		return result, err
	}
	for _, row := range rows {
		if row.WalletID == profileHandle(profile.ID) || strings.EqualFold(row.Name, profile.Name) {
			return result, errors.New("profile name already in use")
		}
		addr, _, err := s.seedVault(row.ID).Account()
		if err != nil {
			return result, err
		}
		if seed != "" && evm.MatchesAddress(seed, addr) {
			return result, errors.New("this recovery phrase already has a profile")
		}
	}
	key := "profile/" + profile.ID + "/name"
	s.manager.SaveAppConfigValue(key, profile.Name)
	var saved string
	s.manager.ReadAppConfigValue(key, &saved)
	if saved != profile.Name {
		return result, errors.New("could not save profile name")
	}
	if err := s.seedVault(profile.ID).Create(password, seed, seed != ""); err != nil {
		return result, err
	}
	return walletResult{ID: profileHandle(profile.ID), Name: profile.Name, Asset: "PROFILE"}, nil
}

func (s *Service) profileSource(handle *int) (shared.Profile, func(string) (string, error), error) {
	if handle != nil && *handle < 0 {
		row, err := s.seedProfile(*handle)
		if err != nil {
			return shared.Profile{}, nil, err
		}
		if row.Verified {
			return shared.Profile{ID: row.ID, Name: row.Name}, s.seedVault(row.ID).Seed, nil
		}
	} else {
		w, err := s.getLoadedWallet(handle)
		if err != nil {
			return shared.Profile{}, nil, err
		}
		if profileID.MatchString(w.WalletProfile().ID) && w.IsWalletBackedUp() {
			return w.WalletProfile(), w.DecryptSeed, nil
		}
	}
	return shared.Profile{}, nil, errors.New("verify your profile backup first")
}

func (s *Service) verifiedProfiles() map[string]*profileInfo {
	out := map[string]*profileInfo{}
	for _, w := range s.manager.AllWallets() {
		p := w.WalletProfile()
		if p.ID != "" && w.IsWalletBackedUp() && out[p.ID] == nil {
			out[p.ID] = &profileInfo{ID: p.ID, Name: p.Name, WalletID: w.GetWalletID()}
		}
	}
	rows, _ := s.seedProfiles()
	for _, row := range rows {
		if row.Verified {
			out[row.ID] = row
		}
	}
	return out
}
