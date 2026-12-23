package flutterbridge

import (
	"sync"
	"sync/atomic"
	"testing"
)

type testTransactionSink struct{ n atomic.Int32 }

func (c *testTransactionSink) NotifyTransaction() { c.n.Add(1) }

func TestMobileTransactionAlerts(t *testing.T) {
	var s Service
	var sink testTransactionSink
	s.SetTransactionNotifier(&sink)
	var wg sync.WaitGroup
	for i := 0; i < 20; i++ {
		wg.Add(1)
		go func() { defer wg.Done(); s.alerts.publish(7, "tx") }()
	}
	wg.Wait()
	if sink.n.Load() != 1 {
		t.Fatal("duplicate mobile notification")
	}
	if !s.alerts.publish(9, "tx") || sink.n.Load() != 2 {
		t.Fatal("separate wallet suppressed")
	}
	s.SetTransactionNotifier(nil)
	if !s.alerts.publish(7, "next") || sink.n.Load() != 2 {
		t.Fatal("native listener not detached or foreground event lost")
	}
}
