package flutterbridge

import (
	"fmt"
	"reflect"
	"testing"

	"github.com/crypto-power/cryptopower/libwallet/assets/dcr"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/txhelper"
)

// Seed only the local transaction index. No peers or chain activity are needed.
func TestTransactionCategoryPagination(t *testing.T) {
	s, err := NewService(t.TempDir(), "simulation")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	create := func(asset string) int {
		params := fmt.Sprintf(`{"asset":%q,"name":%q,"passphrase":"local-fixture","seedWordCount":12}`, asset, asset)
		return callForResult[walletResult](t, s, "test", "createWallet", params).ID
	}
	id := create("DCR")
	index := s.manager.WalletWithID(id).(*dcr.Asset).GetWalletDataDb()
	for i, kind := range []string{
		txhelper.TxTypeRegular, txhelper.TxTypeTicketPurchase,
		txhelper.TxTypeMixed, txhelper.TxTypeVote,
		txhelper.TxTypeCoinBase, txhelper.TxTypeRevocation,
	} {
		tx := &w.Transaction{Hash: fmt.Sprintf("%064x", i+1), Type: kind, Timestamp: int64(i + 1)}
		if _, err := index.SaveOrUpdate(&w.Transaction{}, tx); err != nil {
			t.Fatal(err)
		}
	}
	for _, tc := range []struct {
		extra    string
		expected []string
	}{
		{"", []string{"Coinbase", "Mixed"}},
		{`,"staking":true`, []string{"Revocation", "Vote"}},
		{`,"staking":true,"offset":2`, []string{"Ticket"}},
		{`,"staking":true,"newestFirst":false`, []string{"Ticket", "Vote"}},
	} {
		params := fmt.Sprintf(`{"walletId":%d,"limit":2%s}`, id, tc.extra)
		page := callForResult[struct {
			Transactions []transactionInfo
			HasMore      bool
		}](t, s, "query", "transactions", params)
		var types []string
		for _, tx := range page.Transactions {
			types = append(types, tx.Type)
		}
		if !reflect.DeepEqual(types, tc.expected) || page.HasMore != (len(tc.expected) == 2) {
			t.Fatalf("query %s: unexpected transactions %v, hasMore=%t", params, types, page.HasMore)
		}
	}
	rejected(t, s, "transactions", fmt.Sprintf(`{"walletId":%d,"limit":2,"staking":true}`, create("BTC")))
}
