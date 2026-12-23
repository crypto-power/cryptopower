package flutterbridge

import (
	"encoding/json"
	"strconv"

	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
)

func (s *Service) evmSelection(id string) []string {
	if id == "" {
		return nil
	}
	var raw string
	s.manager.ReadAppConfigValue("profile/"+id+"/evmAssets", &raw)
	if raw == "" {
		return nil
	}
	var ids []string
	if json.Unmarshal([]byte(raw), &ids) != nil {
		return []string{}
	}
	return ids
}

// Nil preserves accounts created before individual selection was available.
// Use the network and contract together, as tickers repeat across networks.
func selectedNetworks(catalog []evm.Network, ids []string) []evm.Network {
	if ids == nil {
		return catalog
	}
	wanted := make(map[string]bool, len(ids))
	for _, id := range ids {
		wanted[id] = true
	}
	result := []evm.Network{}
	for _, n := range catalog {
		key := strconv.FormatInt(n.ID, 10)
		if !wanted[key] {
			continue
		}
		tokens := []evm.Token{}
		for _, t := range n.Tokens {
			if t.Custom || wanted[key+"/"+t.Contract] {
				tokens = append(tokens, t)
			}
		}
		n.Tokens = tokens
		result = append(result, n)
	}
	return result
}

func validSelection(catalog []evm.Network, ids []string) bool {
	count := 0
	for _, n := range selectedNetworks(catalog, ids) {
		count += 1 + len(n.Tokens)
	}
	return count == len(ids)
}

func (s *Service) usdtEnabled(id, chain string) bool {
	var hidden bool
	s.manager.ReadAppConfigValue("profile/"+id+"/"+chain+"/hideUSDT", &hidden)
	return !hidden
}
