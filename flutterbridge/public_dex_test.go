//go:build integration

package flutterbridge

import (
	"encoding/json"
	"os"
	"testing"
	"time"
)

// TestPublicDEX uses a disposable database for a view-only connection. It
// never registers with the exchange, attaches wallets, posts bonds or trades.
func TestPublicDEX(t *testing.T) {
	network := os.Getenv("CP_PUBLIC_DEX")
	if network != "testnet" && network != "mainnet" {
		t.Skip("set CP_PUBLIC_DEX to testnet or mainnet for a read-only public market check")
	}
	s, err := NewService(t.TempDir(), network)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	run := func(name string, p object) object {
		t.Helper()
		b, err := json.Marshal(p)
		if err != nil {
			t.Fatal(err)
		}
		start := callForResult[object](t, s, "job", name, string(b))
		operation, ok := start["operation"].(float64)
		if !ok {
			t.Fatalf("missing %s operation", name)
		}
		params, _ := json.Marshal(object{"operation": operation})
		for i := 0; i < 400; i++ {
			time.Sleep(100 * time.Millisecond)
			result := callForResult[object](t, s, "poll", "operation", string(params))
			if result["done"] == true {
				return result["data"].(map[string]any)
			}
		}
		t.Fatal("timed out", name)
		return nil
	}
	if run("dexOpen", object{})["initialized"] == true {
		t.Fatal("expected a new database")
	}
	const password = "disposable local market test"
	user := run("dexInit", object{"password": password})
	if user["loggedIn"] != true {
		t.Fatal("initialization failed")
	}
	servers := user["servers"].([]any)
	if len(servers) == 0 {
		t.Fatal("no testnet DEX configured")
	}
	host := servers[0].(string)
	t.Log("Reading public configuration from", host)
	info := run("dexServer", object{"host": host})
	if len(info["bonds"].([]any)) == 0 {
		t.Fatal("missing bond configuration")
	}
	t.Logf("Read %d bond options from %s", len(info["bonds"].([]any)), info["host"])

	status := run("dexWatch", object{"host": host})
	if len(status["markets"].([]any)) == 0 {
		t.Fatal("no supported markets")
	}
	ex, err := s.manager.DexClient().Exchange(host)
	if err != nil {
		t.Fatal(err)
	}
	if !ex.ViewOnly {
		t.Fatal("expected a read-only connection")
	}
	var market string
	for name, m := range ex.Markets {
		if m.BaseID == 42 && m.QuoteID == 0 {
			market = name
			break
		}
	}
	if market == "" {
		t.Fatal("DCR/BTC unavailable")
	}
	params := object{"host": host, "market": market}
	stream := run("dexBook", params)["stream"]
	if stream == nil {
		t.Fatal("no book subscription")
	}
	params["stream"] = stream
	get := func(method string) object {
		b, err := json.Marshal(params)
		if err != nil {
			t.Fatal(err)
		}
		return callForResult[object](t, s, "feed", method, string(b))
	}
	defer get("dexBookClose")
	first := get("dexBookUpdates")
	if first["stream"] != stream {
		t.Fatal("no book snapshot")
	}
	t.Logf("%s initial epoch %v with %d order rows", market, first["epoch"], len(first["orders"].([]any)))
	for i := 0; i < 30; i++ {
		time.Sleep(time.Second)
		update := get("dexBookUpdates")
		if update["stream"] != stream {
			t.Fatal("feed closed")
		}
		// A quiet market may not receive any orders. Closed candles
		// are also delivered asynchronously through the book feed.
		if update["epoch"] != first["epoch"] || update["volume"] != nil {
			t.Log("Live epoch", update["epoch"], "24h volume available", update["volume"] != nil)
			return
		}
	}
	t.Fatal("no epoch change or candle history in 30s")
}
