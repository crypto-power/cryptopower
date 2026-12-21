package flutterbridge

import (
	"strings"
	"testing"
)

func TestCoinAmountDecimalOnly(t *testing.T) {
	for _, invalid := range []string{"", "0", "-1", "1/2", "0.000000001", "1e6", "0x42", "1_000", "1.234567890", "92233720368.54775808", "1e9999999"} {
		if _, err := parseCoinAmount(invalid); err == nil {
			t.Errorf("accepted %q", invalid)
		}
	}
	for input, want := range map[string]int64{"0.00000001": 1, "1": 100000000, "0.10000001": 10000001, "92233720368.54775807": 9223372036854775807} {
		if got, err := parseCoinAmount(input); err != nil || got != want {
			t.Fatalf("%s: %d %v", input, got, err)
		}
	}
}
func TestBroadcastRequiresTransactionID(t *testing.T) {
	for _, hash := range []string{"", "abc", strings.Repeat("0", 64), strings.Repeat("x", 64)} {
		if validTxID(hash) {
			t.Error("invalid transaction ID accepted")
		}
	}
	if !validTxID(strings.Repeat("a1", 32)) {
		t.Error("valid transaction ID rejected")
	}
}
