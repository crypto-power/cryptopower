package dcr

import (
	"testing"
	"time"

	"decred.org/dcrwallet/v5/wallet"
)

// Simulate dcrwallet holding its lock across a second unbuffered send
// while the consumer of the first update needs that same lock.
func TestTransactionNotificationOrder(t *testing.T) {
	in := make(chan *wallet.TransactionNotifications)
	stop := make(chan struct{})
	started := make(chan struct{})
	released := make(chan struct{})
	unsubscribed := make(chan struct{})
	done := make(chan struct{})
	first, second := new(wallet.TransactionNotifications), new(wallet.TransactionNotifications)
	var seen []*wallet.TransactionNotifications
	go func() {
		defer close(done)
		processNotifications(in, stop, func() { close(unsubscribed) }, func(v *wallet.TransactionNotifications) {
			if v == first {
				close(started)
				<-released
			}
			seen = append(seen, v)
		})
	}()
	wait := func(c <-chan struct{}) {
		t.Helper()
		select {
		case <-c:
		case <-time.After(3 * time.Second):
			t.Fatal("notification worker blocked")
		}
	}
	in <- first
	wait(started)
	select {
	case in <- second:
	case <-time.After(3 * time.Second):
		close(released)
		close(stop)
		t.Fatal("second notification blocked while consumer waited on wallet")
	}
	close(stop)
	wait(unsubscribed)
	close(released)
	wait(done)
	if len(seen) != 2 || seen[0] != first || seen[1] != second {
		t.Fatal("lost or reordered notification")
	}
}
