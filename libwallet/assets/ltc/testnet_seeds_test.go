package ltc

import (
	"testing"

	"github.com/ltcsuite/ltcd/chaincfg"
)

func TestChainServiceParams(t *testing.T) {
	base := &chaincfg.TestNet4Params
	n := len(base.DNSSeeds)
	for i := 0; i < 2; i++ {
		params := chainServiceParams(base)
		if len(params.DNSSeeds) != n+1 || params.DNSSeeds[n].Host != "testnet-seed.ltc.xurious.com" || len(base.DNSSeeds) != n {
			t.Fatal("expected one extra testnet seed per service without changing global defaults")
		}
	}
	if len(chainServiceParams(&chaincfg.MainNetParams).DNSSeeds) != len(chaincfg.MainNetParams.DNSSeeds) {
		t.Fatal("unexpected mainnet seed")
	}
}
