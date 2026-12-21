package flutterbridge

import (
	"encoding/json"
	"testing"
	"time"
)

// Reject a changed rate before looking up a wallet, even if the calculated
// atomic fee for a small transaction could round to the same amount.
func TestRejectChangedFeeRate(t *testing.T) {
	for _, rate := range []string{"null", "1002"} {
		reviewed := int64(1001)
		s := &Service{draft: &sendDraft{
			plan: plan{FeeRate: &reviewed}, id: 1, expires: time.Now().Add(time.Minute),
		}}
		request := json.RawMessage("{\"draft\":1,\"passphrase\":\"fixture\",\"feeRate\":" + rate + "}")
		if _, err := s.sendBroadcast(request); err == nil || err.Error() != "review transaction again" || s.draft != nil {
			t.Errorf("rate %s: expected invalidated review, got %v", rate, err)
		}
	}
}
