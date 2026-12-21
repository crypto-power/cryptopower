package flutterbridge

import (
	"testing"
	"time"

	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

func TestSyncReport(t *testing.T) {
	var a activity
	a.report(&w.GeneralSyncProgress{TotalSyncProgress: 50, TotalTimeRemaining: 300 * time.Hour}, &w.HeadersFetchProgressReport{TotalHeadersToFetch: 2000000})
	if r := a.syncStatus(false, 1); r.units != 0 || r.remaining != 0 {
		t.Fatalf("provisional estimate: %+v", r)
	}
	g := &w.GeneralSyncProgress{TotalSyncProgress: 9, TotalTimeRemaining: 6 * time.Minute}
	a.report(g, &w.HeadersFetchProgressReport{TotalHeadersToFetch: 2000000, SessionFraction: 0.005})
	if r := a.syncStatus(false, 3); r.units != 500 || r.remaining != 0 {
		t.Fatalf("early estimate: %+v", r)
	}
	a.report(g, &w.HeadersFetchProgressReport{TotalHeadersToFetch: 2000000, SessionFraction: 0.0925})
	if r := a.syncStatus(false, 3); r.units != 9250 || r.remaining != 360 || r.target != 2000000 {
		t.Fatalf("unexpected report: %+v", r)
	}
	if r := a.syncStatus(false, 0); r.remaining != 0 || r.units != 9250 {
		t.Fatal("offline ETA")
	}
	a.syncReport.Store(&syncReport{units: 5000, remaining: 90, updated: time.Now().Add(-2 * time.Minute)})
	if a.syncStatus(false, 1).remaining != 0 {
		t.Fatal("stale ETA")
	}
	a.report(&w.GeneralSyncProgress{TotalSyncProgress: 100, TotalTimeRemaining: -time.Second}, nil)
	if r := a.syncStatus(false, 2); r.units != 99000 || r.remaining != 0 || r.target != 0 {
		t.Fatalf("unexpected phase change: %+v", r)
	}
	if r := a.syncStatus(true, 2); r.units != 100000 || r.remaining != 0 {
		t.Fatal("completion")
	}
}
