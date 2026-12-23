package chains

import (
	"bytes"
	"os"
	"testing"
	"time"

	"github.com/tyler-smith/go-bip39"
)

// Optional read-only probe using public fixtures. Never signs or broadcasts.
func TestPublicRead(t *testing.T) {
	if os.Getenv("CP_CHAIN_READS") != "1" {
		t.Skip("set CP_CHAIN_READS=1 for mainnet reads")
	}
	client := Mainnet()
	other, _ := bip39.NewMnemonic(bytes.Repeat([]byte{7}, 32))
	for _, chain := range []string{SOL, TRX} {
		t.Run(chain, func(t *testing.T) {
			fixture, _ := bip39.NewMnemonic(bytes.Repeat([]byte{5}, 32))
			from, _ := Address(fixture, chain)
			to, _ := Address(other, chain)
			if _, err := client.Balances(t.Context(), chain, from); err != nil {
				t.Error("balance", err)
			}
			for _, asset := range []string{chain, USDT} {
				time.Sleep(2 * time.Second)
				if _, err := client.Prepare(t.Context(), chain, asset, from, to, "0.01"); err != nil {
					t.Error("review", asset, err)
				}
			}
		})
	}
}
