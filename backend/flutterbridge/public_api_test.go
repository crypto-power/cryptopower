package flutterbridge

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/utils"
	www "github.com/decred/politeia/politeiawww/api/www/v1"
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
		var haveVotes bool
		for _, v := range result["proposals"].([]any) {
			r := v.(map[string]any)
			y, _ := r["yes"].(float64)
			n, _ := r["no"].(float64)
			pass, _ := r["pass"].(float64)
			if y+n > 0 && pass > 0 && r["version"] != nil && r["version"] != "" {
				haveVotes = true
			}
		}
		recent := invoke(t, "dashboard", p)["proposals"].([]any)
		if len(recent) == 0 || len(recent) > 3 || recent[0].(map[string]any)["token"] != item["token"] {
			t.Fatal("overview feed differs from governance")
		}
		if !haveVotes {
			t.Fatal("missing public vote results")
		}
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
		quotes := invoke(t, "dashboard", p)["quotes"].(map[string]any)
		for _, asset := range []string{"BTC", "DCR", "LTC", "ETH", "BNB", "USDC", "USDT", "POL", "AVAX"} {
			if quotes[asset] == nil {
				t.Errorf("missing %s price", asset)
			}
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

func TestPublicProposalRow(t *testing.T) {
	p := www.ProposalRecord{Version: "2"}
	v := www.VoteSummary{Status: www.PropVoteStatusStarted, EligibleTickets: 100, QuorumPercentage: 20, PassPercentage: 60}
	row := publicProposalRow(p, v)
	if row["active"] != false || row["readOnly"] != true || row["status"] != "Voting" || row["version"] != "2" || row["yes"] != uint64(0) {
		t.Fatal(row)
	}
	v.Results = []www.VoteOptionResult{{Option: www.VoteOption{Id: "no"}, VotesReceived: 8}, {Option: www.VoteOption{Id: "yes"}, VotesReceived: 16}}
	v.Status = www.PropVoteStatusFinished
	if row := publicProposalRow(p, v); row["status"] != "Rejected" {
		t.Fatal(row)
	}
	v.Approved = true
	row = publicProposalRow(p, v)
	if row["status"] != "Approved" || row["yes"] != uint64(16) || row["no"] != uint64(8) || row["pass"] != uint32(60) || row["eligible"] != uint32(100) || row["quorum"] != uint32(20) {
		t.Fatal(row)
	}
	if row := publicProposalRow(p, www.VoteSummary{}); row["yes"] != nil || row["status"] != "Vote data unavailable" {
		t.Fatal(row)
	}
}

func TestOverviewPublicFeed(t *testing.T) {
	root := t.TempDir()
	open := func() *Service {
		s, err := NewService(root, "testnet")
		if err != nil {
			t.Fatal(err)
		}
		return s
	}
	s := open()
	s.manager.SetHTTPAPIPrivacyMode(utils.GovernanceHTTPAPI, true)
	if rows, _ := s.dashboard()["proposals"].([]object); len(rows) != 0 {
		t.Fatal("unexpected proposals before browsing")
	}
	rows := []object{}
	for _, token := range []string{"0123456789abcdef", "0123456789abcdee", "0123456789abcded", "0123456789abcdec"} {
		rows = append(rows, object{"name": "Example", "token": token, "active": false, "readOnly": true, "yes": 12, "no": 5, "pass": 60})
	}
	s.savePublicFeed(rows)
	if s.proposalRevision.Load() == 0 {
		t.Fatal("missing update")
	}
	check := func(s *Service) {
		recent := s.dashboard()["proposals"].([]object)
		all, err := s.proposalRows(100, "")
		if err != nil || len(recent) != 3 || len(all) != 4 || recent[0]["token"] != rows[0]["token"] || recent[2]["token"] != rows[2]["token"] || recent[0]["active"] != false || recent[0]["readOnly"] != true || recent[0]["yes"] == nil {
			t.Fatal("incorrect public feed", recent, err)
		}
	}
	check(s)
	s.Close()
	s = open()
	defer s.Close()
	check(s)
	s.manager.SetPrivacyMode(true)
	if _, ok := s.dashboard()["proposals"]; ok {
		t.Fatal("privacy mode exposed proposals")
	}
	s.manager.SetPrivacyMode(false)
	s.manager.SetHTTPAPIPrivacyMode(utils.GovernanceHTTPAPI, false)
	if _, ok := s.dashboard()["proposals"]; ok {
		t.Fatal("disabled governance exposed proposals")
	}
}
