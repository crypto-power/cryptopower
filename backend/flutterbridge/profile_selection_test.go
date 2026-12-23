package flutterbridge

import (
	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	"testing"
)

func TestNetworkSelection(t *testing.T) {
	catalog := evm.Networks("mainnet")
	id := "1/" + catalog[0].Tokens[0].Contract
	for _, bad := range [][]string{{id}, {"1", "1"}, {"1", "1/unknown"}, {"999999"}} {
		if validSelection(catalog, bad) {
			t.Errorf("accepted %v", bad)
		}
	}
	ids := []string{"1", id, "8453"}
	got := selectedNetworks(catalog, ids)
	if !validSelection(catalog, ids) || len(got) != 2 || len(got[0].Tokens) != 1 || got[1].ID != 8453 || len(got[1].Tokens) != 0 {
		t.Fatal("selection leaked across networks")
	}
	if len(selectedNetworks(catalog, nil)) != len(catalog) || len(selectedNetworks(catalog, []string{})) != 0 || len(catalog[0].Tokens) < 2 {
		t.Fatal("legacy or empty selection changed")
	}
}
