package evm

import (
	"os"
	"testing"

	"github.com/ethereum/go-ethereum/common"
)

func TestPublicHistory(t *testing.T) {
	if os.Getenv("CP_EVM_READS") != "1" {
		t.Skip("opt-in public testnet history")
	}
	for _, n := range Networks("testnet") {
		t.Run(n.Name, func(t *testing.T) {
			t.Parallel()
			page, err := n.Activity(t.Context(), common.HexToAddress("0x000000000000000000000000000000000000dead"), nil)
			if err != nil {
				t.Fatal(err)
			}
			if page.Oldest == nil && n.Explorer == "" {
				t.Fatal("missing scan range")
			}
			if n.Explorer != "" && page.Next != nil {
				if _, err = n.Activity(t.Context(), common.HexToAddress("0x000000000000000000000000000000000000dead"), page.Next); err != nil {
					t.Fatal("second page", err)
				}
			}
		})
	}
}
