package flutterbridge

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/utils"
)

func TestBackgroundAPIIsolation(t *testing.T) {
	s, err := NewService(t.TempDir(), "testnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	for _, method := range []string{"feeRates", "checkUpdate", "refreshMarket"} {
		rejected(t, s, method, `{"name":"BTC"}`)
	}
	call(t, s, "1", "setPreference", `{"name":"Governance API(s)","enabled":true}`)
	handle, _ := s.launch("governance", func(ctx context.Context) (any, error) { <-ctx.Done(); return nil, ctx.Err() })
	job := s.operations[handle.(object)["operation"].(uint64)]
	call(t, s, "2", "settings", "{}")
	call(t, s, "3", "dashboard", "{}")
	call(t, s, "4", "setPreference", `{"name":"VSP API","enabled":true}`)
	call(t, s, "5", "setPreference", `{"name":"Governance API(s)","enabled":false}`)
	select {
	case <-job.done:
	case <-time.After(time.Second):
		t.Fatal("governance not canceled")
	}
	_, _ = s.start(func(context.Context) (any, error) { return object{"ok": true}, nil })
	<-s.job.done
	call(t, s, "6", "setPreference", `{"name":"dark","enabled":true}`)
	if s.job != nil {
		t.Fatal("abandoned poll still locks wallet")
	}
	call(t, s, "7", "operation", `{"operation":2}`)
	rejected(t, s, "operation", `{"operation":1}`)
}

func TestPublicServices(t *testing.T) {
	if os.Getenv("CP_CHECK_PUBLIC") != "1" {
		t.Skip("set CP_CHECK_PUBLIC=1 to contact public services")
	}
	s, err := NewService(t.TempDir(), "testnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	for _, k := range services {
		s.manager.SetHTTPAPIPrivacyMode(k, true)
	}
	invoke := func(t *testing.T, method string, p object) object {
		b, _ := json.Marshal(p)
		result := callForResult[object](t, s, "api", method, string(b))
		if result["operation"] == nil {
			return result
		}
		b, _ = json.Marshal(result)
		for {
			time.Sleep(100 * time.Millisecond)
			r := callForResult[object](t, s, "poll", "operation", string(b))
			if r["done"] == true {
				data, _ := r["data"].(map[string]any)
				return data
			}
		}
	}
	wallet := invoke(t, "createWallet", object{"name": "test", "passphrase": "disposable", "asset": "DCR", "seedWordCount": 12})
	p := object{"walletId": wallet["id"]}
	t.Run("governance", func(t *testing.T) {
		result := invoke(t, "governanceSync", object{"walletId": wallet["id"], "choice": "public"})
		item := result["proposals"].([]any)[0].(map[string]any)
		if item["active"] != false {
			t.Fatal("unsafe vote")
		}
		data := invoke(t, "proposalDescription", object{"walletId": wallet["id"], "token": item["token"]})
		if body, ok := data["body"].(string); !ok || body == "" {
			t.Fatal("missing proposal text")
		}
	})
	t.Run("fees", func(t *testing.T) {
		if invoke(t, "feeRates", object{"name": "BTC"})["rate"].(float64) < 1000 {
			t.Fatal("invalid rate")
		}
	})
	t.Run("release", func(t *testing.T) {
		if version, ok := invoke(t, "checkUpdate", object{})["version"].(string); !ok || version == "" {
			t.Fatal("missing release")
		}
	})
	t.Run("vsp", func(t *testing.T) {
		invoke(t, "vspRefresh", p)
		if len(invoke(t, "staking", p)["vsps"].([]any)) == 0 {
			t.Fatal("no providers")
		}
	})
	t.Run("market", func(t *testing.T) {
		invoke(t, "setPreference", object{"name": "exchange", "value": "binance"})
		invoke(t, "refreshMarket", object{})
		if len(invoke(t, "dashboard", p)["quotes"].(map[string]any)) != 3 {
			t.Fatal("missing prices")
		}
		invoke(t, "setPreference", object{"name": "privacy", "enabled": true})
		if s.manager.IsHTTPAPIPrivacyModeOff(utils.GovernanceHTTPAPI) || len(invoke(t, "dashboard", p)["quotes"].(map[string]any)) != 0 {
			t.Fatal("privacy")
		}
	})
}

func TestPublicProposals(t *testing.T) {
	if os.Getenv("CP_CHECK_PUBLIC") != "1" {
		t.Skip("set CP_CHECK_PUBLIC=1 to contact public services")
	}
	s, err := NewService(t.TempDir(), "mainnet")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	s.manager.SetHTTPAPIPrivacyMode(utils.GovernanceHTTPAPI, true)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	t.Run("agendas", func(t *testing.T) {
		if err := s.manager.ConsensusAgenda.Sync(ctx); err != nil {
			t.Fatal(err)
		}
		if last, err := s.manager.ConsensusAgenda.GetLastSyncedTimestamp(); err != nil || last == 0 {
			t.Fatal("missing agenda sync time", err)
		}
	})
	t.Run("litecoin fees", func(t *testing.T) {
		s.manager.SetHTTPAPIPrivacyMode(utils.FeeRateHTTPAPI, true)
		handle, err := s.publicAPI("feeRates", featureParams{Name: "LTC"})
		if err != nil {
			t.Fatal(err)
		}
		op := s.operations[handle.(object)["operation"].(uint64)]
		<-op.done
		if op.err != nil {
			t.Fatal(op.err)
		}
		if op.result.(object)["rate"].(int64) < 1000 {
			t.Fatal("invalid LTC rate")
		}
	})
	if err := s.manager.Politeia.SyncOnce(ctx); err != nil {
		t.Fatal(err)
	}
	if len(s.dashboard()["proposals"].([]object)) == 0 {
		t.Fatal("empty proposal list")
	}
}
