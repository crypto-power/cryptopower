package flutterbridge

import (
	"encoding/json"
	"testing"
)

// Restore into a fresh data directory with a different spending password.
// Compare account identity without logging seed words, addresses or public keys.
func TestRestoreAccountIdentity(t *testing.T) {
	for _, asset := range []string{"DCR", "BTC", "LTC"} {
		t.Run(asset, func(t *testing.T) {
			createService := func() *Service {
				s, err := NewService(t.TempDir(), "testnet")
				if err != nil {
					t.Fatal(err)
				}
				t.Cleanup(s.Close)
				return s
			}
			src := createService()
			in := walletParams{Name: "source", Asset: asset, Passphrase: "test-only-source", SeedWordCount: 12}
			raw, _ := json.Marshal(in)
			original, err := src.createWallet(raw)
			if err != nil {
				t.Fatal(err)
			}
			w := src.manager.WalletWithID(original.ID)
			pub, err := w.GetExtendedPubKey(0)
			if err != nil || pub == "" {
				t.Fatal("source account unavailable")
			}
			id := jsonNumber(original.ID)
			rejected(t, src, "getSeed", `{"passphrase":"test-only-source"}`)
			rejected(t, src, "getSeed", `{"walletId":`+id+`,"passphrase":"incorrect"}`)
			rejected(t, src, "sendPrepare", `{"walletId":`+id+`,"accountNumber":0,"amount":"1","address":"offline"}`)
			seed, err := src.getSeed([]byte(`{"walletId":` + id + `,"passphrase":"test-only-source"}`))
			if err != nil || seed == "" {
				t.Fatal("could not read temporary recovery phrase")
			}
			src.Close()
			dst := createService()
			in.Name = "recovered"
			in.Seed = seed
			in.Passphrase = "test-only-recovery"
			raw, _ = json.Marshal(in)
			recovered, err := dst.restoreWallet(raw)
			if err != nil {
				t.Fatal("recovery failed")
			}
			key, err := dst.manager.WalletWithID(recovered.ID).GetExtendedPubKey(0)
			if err != nil || key != pub {
				t.Fatal("restored wallet account identity mismatch")
			}
		})
	}
}
