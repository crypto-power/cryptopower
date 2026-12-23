package politeia

import (
	"context"
	"errors"
	"sync"
	"testing"
)

func TestSyncOnceFailedInitialization(t *testing.T) {
	p := &Politeia{mu: new(sync.RWMutex), host: "://invalid"}
	for i := 0; i < 2; i++ {
		if err := p.SyncOnce(context.Background()); err == nil || p.client != nil || p.IsSyncing() {
			t.Fatal("failed initialization must release sync and discard the client")
		}
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if !errors.Is(p.Sync(ctx), context.Canceled) || p.IsSyncing() {
		t.Fatal("canceled sync should return immediately")
	}
}
