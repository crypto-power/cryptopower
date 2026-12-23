package chains

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestHistoryEndpoints(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == "POST":
			fmt.Fprint(w, `{"result":[{"signature":"same","blockTime":123,"confirmationStatus":"confirmed","err":null}]}`)
		case strings.HasSuffix(r.URL.Path, "trc20"):
			fmt.Fprintf(w, `{"success":true,"data":[{"transaction_id":"abc","block_timestamp":456000,"token_info":{"address":"%s"},"type":"Transfer","to":"%s","value":"2500000"}]}`, tronUSDT, tronUSDT)
		default:
			fmt.Fprint(w, `{"success":true,"data":[]}`)
		}
	}))
	defer server.Close()
	c := Client{SOLURL: server.URL, TRXURL: server.URL}
	owner, _ := Address(example, SOL)
	solRows, err := c.History(t.Context(), SOL, owner)
	if err != nil || len(solRows) != 1 || solRows[0].Time != 123 {
		t.Fatal(solRows, err)
	}
	tronRows, err := c.History(t.Context(), TRX, tronUSDT)
	if err != nil || len(tronRows) != 1 || tronRows[0].Time != 456 || tronRows[0].Label != "2.5 USDT" || tronRows[0].Direction != "Received" {
		t.Fatal(tronRows, err)
	}
}
