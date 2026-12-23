package flutterbridge

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/crypto-power/cryptopower/libwallet"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

// Exercise the same manager entry point as Gio, then upgrade a copy, never
// the source database. Include the pre-driver-suffix directory layout.
func TestGioWalletUpgrade(t *testing.T) {
	root := t.TempDir()
	logs := filepath.Join(root, "logs")
	if err := os.MkdirAll(logs, 0700); err != nil {
		t.Fatal(err)
	}
	m, err := libwallet.NewAssetsManager(root, logs, utils.Testnet, "")
	if err != nil {
		t.Fatal(err)
	}
	const pass = "fixture-only"
	ids := map[int]string{}
	accountKeys := map[int]string{}
	var address string
	dir := filepath.Base(m.RootDir())
	func() {
		defer m.Shutdown()
		for name, create := range map[string]func(string, string, int32, w.WordSeedType) (w.Asset, error){"DCR": m.CreateNewDCRWallet, "BTC": m.CreateNewBTCWallet, "LTC": m.CreateNewLTCWallet} {
			a, e := create(name, pass, w.PassphraseTypePass, w.WordSeed12)
			if e != nil {
				t.Fatal(name, e)
			}
			ids[a.GetWalletID()] = name
			key, err := a.GetExtendedPubKey(0)
			if err != nil || key == "" {
				t.Fatal("missing source account", name)
			}
			accountKeys[a.GetWalletID()] = key
			if name == "DCR" {
				address, e = a.CurrentAddress(0)
				if e != nil || address == "" {
					t.Fatal("missing address")
				}
			}
		}
		if e := m.SetStartupPassphrase(pass, w.PassphraseTypePass); e != nil {
			t.Fatal(e)
		}
	}()
	for _, layout := range []string{dir, "testnet"} {
		t.Run(layout, func(t *testing.T) {
			copyRoot := t.TempDir()
			if err := os.CopyFS(filepath.Join(copyRoot, layout), os.DirFS(filepath.Join(root, dir))); err != nil {
				t.Fatal(err)
			}
			s, e := NewService(copyRoot, "testnet")
			if e != nil {
				t.Fatal(e)
			}
			defer s.Close()
			if !s.startupLocked {
				t.Fatal("wrong root or startup security lost")
			}
			rejected(t, s, "openWallets", `{"passphrase":"wrong"}`)
			call(t, s, "open", "openWallets", `{"passphrase":"fixture-only"}`)
			if len(s.manager.AllWallets()) != len(ids) {
				t.Fatal("wallet count changed")
			}
			for id, name := range ids {
				p := `{"walletId":` + jsonNumber(id) + `,"accountNumber":0}`
				overview := callForResult[walletOverview](t, s, "overview", "walletOverview", p)
				if !overview.Opened || overview.Asset != name || overview.Name != name {
					t.Fatal("wallet identity changed", name)
				}
				call(t, s, "accounts", "accounts", p)
				key, err := s.manager.WalletWithID(id).GetExtendedPubKey(0)
				if err != nil || key != accountKeys[id] {
					t.Fatal("account identity changed", name)
				}
				if name == "DCR" && callForResult[object](t, s, "addr", "receiveAddress", p)["address"] != address {
					t.Fatal("address changed")
				}
				state := callForResult[object](t, s, "resume", "resumeSync", p)
				if state["syncing"] != false || state["autoSync"] != false {
					t.Fatal("resume ignored sync preference")
				}
			}
		})
	}
}

func TestTradeQuantity(t *testing.T) {
	for _, tc := range []struct {
		request dexRequest
		want    uint64
	}{
		{dexRequest{Lots: 2, Rate: 25}, 200},
		{dexRequest{Lots: 2, Rate: 24}, 0},
		{dexRequest{Lots: ^uint64(0), Rate: 25}, 0},
		{dexRequest{MarketOrder: true, QuoteBudget: 230}, 230},
		{dexRequest{MarketOrder: true, Lots: 1, QuoteBudget: 230}, 0},
		{dexRequest{MarketOrder: true, Sell: true, Lots: 3}, 300},
		{dexRequest{MarketOrder: true, Sell: true, Lots: 3, Rate: 25}, 0},
	} {
		got, e := tc.request.quantity(100, 5)
		if got != tc.want || (e != nil) != (tc.want == 0) {
			t.Fatal("unexpected quantity", got, e)
		}
	}
}
