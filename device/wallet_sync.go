package device

import (
	"fmt"
	"sync"
	"sync/atomic"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/wallet"
)

type walletSyncJob struct {
	wallet     wallet.Asset
	listenerID string
	progress   int32
	result     atomic.Int32 // 0 while running, 1 on success, -1 on failure
}

type walletSyncMonitor struct {
	mu        sync.Mutex
	jobs      map[int]*walletSyncJob
	published int32
	failed    bool
}

// SyncWallet starts the wallet's usual SPV sync and reports catch-up progress
// independently of the window or page currently being displayed.
func (d *Device) SyncWallet(w wallet.Asset, userInitiated bool) error {
	if !supportsBackgroundSync || w.IsSyncing() || w.IsSynced() {
		return w.SpvSync()
	}

	job := &walletSyncJob{wallet: w, progress: -1}
	job.listenerID = fmt.Sprintf("device.backgroundSync.%p", job)
	listener := &wallet.SyncProgressListener{
		OnCFiltersFetchProgress: func(report *wallet.CFiltersFetchProgressReport) {
			d.updateWalletSync(job, report.GeneralSyncProgress)
		},
		OnHeadersFetchProgress: func(report *wallet.HeadersFetchProgressReport) {
			d.updateWalletSync(job, report.GeneralSyncProgress)
		},
		OnAddressDiscoveryProgress: func(report *wallet.AddressDiscoveryProgressReport) {
			d.updateWalletSync(job, report.GeneralSyncProgress)
		},
		OnHeadersRescanProgress: func(report *wallet.HeadersRescanProgressReport) {
			d.updateWalletSync(job, report.GeneralSyncProgress)
		},
		OnSyncCompleted: func() { job.result.CompareAndSwap(0, 1) },
		OnSyncCanceled: func(willRestart bool) {
			if !willRestart {
				job.result.CompareAndSwap(0, -1)
			}
		},
		OnSyncEndedWithError: func(error) { job.result.CompareAndSwap(0, -1) },
	}
	if err := w.AddSyncProgressListener(listener, job.listenerID); err != nil {
		return w.SpvSync()
	}
	monitor := &d.walletSync
	monitor.mu.Lock()
	if monitor.jobs == nil {
		monitor.jobs = make(map[int]*walletSyncJob)
	}
	if len(monitor.jobs) == 0 {
		monitor.published = -2
		monitor.failed = false
	}
	monitor.jobs[w.GetWalletID()] = job
	d.publishWalletSync(userInitiated)
	monitor.mu.Unlock()

	if err := w.SpvSync(); err != nil {
		d.finishWalletSync(job, false)
		return err
	}
	go d.waitForWalletSync(job)
	return nil
}

func (d *Device) waitForWalletSync(job *walletSyncJob) {
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()

	for range ticker.C {
		result := job.result.Load()
		if result != 0 || !job.wallet.IsSyncing() {
			d.finishWalletSync(job, result == 1 || (result == 0 && job.wallet.IsSynced()))
			return
		}
	}
}

func (d *Device) updateWalletSync(job *walletSyncJob, report *wallet.GeneralSyncProgress) {
	if report == nil {
		return
	}
	monitor := &d.walletSync
	monitor.mu.Lock()
	defer monitor.mu.Unlock()
	if monitor.jobs[job.wallet.GetWalletID()] == job {
		job.progress = max(0, min(report.TotalSyncProgress, 99))
		d.publishWalletSync(false)
	}
}

func (d *Device) finishWalletSync(job *walletSyncJob, success bool) {
	monitor := &d.walletSync
	monitor.mu.Lock()
	if monitor.jobs[job.wallet.GetWalletID()] == job {
		delete(monitor.jobs, job.wallet.GetWalletID())
		monitor.failed = monitor.failed || !success
		if len(monitor.jobs) == 0 {
			d.finishNativeWalletSync(!monitor.failed)
		} else {
			d.publishWalletSync(false)
		}
	}
	monitor.mu.Unlock()
	job.wallet.RemoveSyncProgressListener(job.listenerID)
}

// publishWalletSync is called with the monitor locked. A negative progress
// value means the wallet is still connecting or discovering its sync target.
func (d *Device) publishWalletSync(userInitiated bool) {
	monitor := &d.walletSync
	var total int32
	known := false
	for _, job := range monitor.jobs {
		if job.progress >= 0 {
			known = true
			total += job.progress
		}
	}
	progress := int32(-1)
	if known {
		progress = total / int32(len(monitor.jobs))
	}
	if progress == monitor.published && !userInitiated {
		return
	}
	monitor.published = progress
	d.setNativeWalletSync(progress, userInitiated)
}

func (d *Device) cancelWalletSync() {
	monitor := &d.walletSync
	monitor.mu.Lock()
	wallets := make([]wallet.Asset, 0, len(monitor.jobs))
	for _, job := range monitor.jobs {
		wallets = append(wallets, job.wallet)
	}
	monitor.mu.Unlock()

	for _, w := range wallets {
		if w.IsSyncing() && !w.IsSyncShuttingDown() {
			w.EnableSyncShuttingDown()
			go w.CancelSync()
		}
	}
}
