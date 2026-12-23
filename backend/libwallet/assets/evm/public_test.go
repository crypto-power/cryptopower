package evm

import (
	"os"
	"testing"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/core/types"
)

func TestPublicHistory(t *testing.T) {
	if os.Getenv("CP_EVM_READS") != "1" {
		t.Skip("opt-in public testnet and mainnet history")
	}
	for _, n := range append(Networks("testnet"), Networks("mainnet")...) {
		t.Run(n.Name, func(t *testing.T) {
			t.Parallel()
			if n.opStack() {
				if _, err := n.extraFee(t.Context(), types.NewTx(&types.LegacyTx{Gas: 21000})); err != nil {
					t.Fatal(err)
				}
			}
			page, err := n.Activity(t.Context(), common.HexToAddress("0x000000000000000000000000000000000000dead"), nil)
			if err != nil {
				t.Fatal(err)
			}
			if page.Oldest == nil && n.Explorer == "" {
				t.Fatal("missing scan range")
			}
			t.Logf("indexed=%t, listed only=%t", page.Oldest == nil, page.ListedOnly)
			if page.Next != nil {
				if _, err = n.Activity(t.Context(), common.HexToAddress("0x000000000000000000000000000000000000dead"), page.Next); err != nil {
					t.Fatal("second page", err)
				}
			}
		})
	}
}
