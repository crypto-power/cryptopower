package dcr

import (
	"testing"

	vspd "github.com/decred/vspd/types/v2"
)

func TestVSPDirectoryVerification(t *testing.T) {
	directory := &VSP{Host: "https://vsp.test", VspInfoResponse: &vspd.VspInfoResponse{Network: "testnet", FeePercentage: 0.69}}
	live := vspd.VspInfoResponse{Network: "testnet3", PubKey: make([]byte, 32), FeePercentage: 0.69}
	if err := checkProvider(directory, &live, "testnet3"); err != nil {
		t.Fatal(err)
	}
	for _, change := range []string{"fee", "network", "closed", "missing key", "key change"} {
		bad := live
		switch change {
		case "fee":
			bad.FeePercentage++
		case "network":
			bad.Network = "mainnet"
		case "closed":
			bad.VspClosed = true
		case "missing key":
			bad.PubKey = nil
		case "key change":
			directory.PubKey = make([]byte, 32)
			directory.PubKey[0] = 1
		}
		if checkProvider(directory, &bad, "testnet3") == nil {
			t.Fatal(change)
		}
	}
}
