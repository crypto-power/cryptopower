package flutterbridge

import (
	"path/filepath"
	"testing"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/wallet/walletdata"
	"github.com/decred/dcrd/chaincfg/v3"
)

func TestTicketMaturityBoundary(t *testing.T) {
	for _, params := range []*chaincfg.Params{chaincfg.SimNetParams(), chaincfg.TestNet3Params(), chaincfg.MainNetParams()} {
		t.Run(params.Name, func(t *testing.T) {
			db, err := walletdata.Initialize(filepath.Join(t.TempDir(), "index.db"), &w.Transaction{})
			if err != nil {
				t.Fatal(err)
			}
			defer db.Close()
			m, e := int32(params.TicketMaturity), int32(params.TicketExpiry)
			db.SetTicketMaturity(m).SetTicketExpiry(e)
			const block int32 = 100000
			if _, err := db.SaveOrUpdate(&w.Transaction{}, &w.Transaction{Hash: "purchase", Type: dcr.TxTypeTicketPurchase, BlockHeight: block}); err != nil {
				t.Fatal(err)
			}
			for _, tc := range []struct {
				height, filter int32
				want           int
			}{
				{block + m - 1, dcr.TxFilterImmature, 1},
				{block + m - 1, dcr.TxFilterLive, 0},
				{block + m, dcr.TxFilterImmature, 0},
				{block + m, dcr.TxFilterLive, 1},
				{block + m + e - 1, dcr.TxFilterLive, 1},
				{block + m + e, dcr.TxFilterLive, 0},
				{block + m + e, dcr.TxFilterExpired, 1},
			} {
				got, err := db.Count(tc.filter, 1, tc.height, &w.Transaction{})
				if err != nil || got != tc.want {
					t.Errorf("height %d filter %d got %d, want %d (%v)", tc.height, tc.filter, got, tc.want, err)
				}
			}
		})
	}
}
