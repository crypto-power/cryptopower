//go:build !android && !ios

package device

import (
	"testing"

	"github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

type syncTestWallet struct {
	wallet.Asset
	id      int
	removed string
}

func (w *syncTestWallet) GetWalletID() int { return w.id }
func (w *syncTestWallet) RemoveSyncProgressListener(id string) {
	w.removed = id
}

func TestWalletSyncProgressTracksActiveWallets(t *testing.T) {
	first := &syncTestWallet{id: 1}
	second := &syncTestWallet{id: 2}
	firstJob := &walletSyncJob{wallet: first, listenerID: "first", progress: -1}
	secondJob := &walletSyncJob{wallet: second, listenerID: "second", progress: -1}
	d := &Device{walletSync: walletSyncMonitor{
		jobs: map[int]*walletSyncJob{1: firstJob, 2: secondJob},
	}}

	d.updateWalletSync(firstJob, &wallet.GeneralSyncProgress{TotalSyncProgress: 60})
	if got := d.walletSync.published; got != 30 {
		t.Fatalf("progress with one wallet connecting = %d, want 30", got)
	}
	d.finishWalletSync(secondJob, false)
	if got := d.walletSync.published; got != 60 {
		t.Fatalf("progress after cancellation = %d, want 60", got)
	}
	if second.removed != "second" {
		t.Fatalf("removed listener = %q, want second", second.removed)
	}

	d.updateWalletSync(firstJob, &wallet.GeneralSyncProgress{TotalSyncProgress: 100})
	if got := d.walletSync.published; got != 99 {
		t.Fatalf("progress before completion = %d, want 99", got)
	}
	d.finishWalletSync(firstJob, true)
	if len(d.walletSync.jobs) != 0 || first.removed != "first" {
		t.Fatal("completed wallet sync was not cleaned up")
	}
}
