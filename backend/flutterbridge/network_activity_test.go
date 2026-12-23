package flutterbridge

import (
	"github.com/crypto-power/cryptopower/libwallet/assets/chains"
	"testing"
)

func TestNetworkActivityCache(t *testing.T) {
	s, err := NewService(t.TempDir(), "mainnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	const key = "profile/example/SOL"
	s.rememberActivity(key, []chains.Activity{{Hash: "id", Time: 2, Direction: "Sent", Label: "4 SOL", State: "Submitted"}})
	rows := s.rememberActivity(key, []chains.Activity{{Hash: "id", Time: 3, Label: "Solana activity", State: "confirmed"}})
	if len(rows) != 1 || rows[0].Label != "4 SOL" || rows[0].State != "confirmed" || rows[0].Time != 3 {
		t.Fatal(rows)
	}
	if len(s.cachedActivity("profile/other/SOL")) != 0 || len(s.cachedActivity("profile/example/TRX")) != 0 {
		t.Fatal("network cache leaked")
	}
}
