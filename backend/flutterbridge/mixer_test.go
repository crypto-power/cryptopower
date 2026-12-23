package flutterbridge

import (
	"testing"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

func TestMixerBalances(t *testing.T) {
	account := func(number int32, total int64) *w.Account {
		return &w.Account{Number: number, Balance: &w.Balance{Total: dcr.Amount(total)}}
	}
	result := mixerBalances([]*w.Account{account(0, 120e8), account(1, 3e8), account(2, 1e8), account(2147483647, 1e8)}, 1, 2)
	if result["progress"] != .75 || result["walletBalance"] != "125 DCR" || result["mixedBalance"] != "3 DCR" || result["unmixedBalance"] != "1 DCR" || len(result["accounts"].([]object)) != 3 {
		t.Fatal("wrong wallet or mixer balances", result)
	}
	if v := mixerBalances(nil, 1, 2)["progress"]; v != float64(0) {
		t.Fatal("empty mixer", v)
	}
}

func TestMixerAssignmentGuards(t *testing.T) {
	var mixed, unmixed int32 = 3, 2
	p := featureParams{Account: &mixed, Other: &unmixed, Value: "1/2"}
	if validateMixerChange(p, 1, 2) == nil {
		t.Fatal("implicit reassignment allowed")
	}
	p.Choice = "reassign"
	if validateMixerChange(p, 1, 2) != nil {
		t.Fatal("unused account rejected")
	}
	if validateMixerChange(p, 4, 2) == nil {
		t.Fatal("stale review allowed")
	}
	for _, pair := range [][2]int32{{2, 1}, {1, 2}, {1, 1}, {3, 3}, {0, 2}, {2, 3}, {-1, 2}, {1, 2147483647}} {
		mixed, unmixed = pair[0], pair[1]
		if validateMixerChange(p, 1, 2) == nil {
			t.Fatal("invalid change allowed", pair)
		}
	}
}
