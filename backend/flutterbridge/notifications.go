package flutterbridge

import "sync"

// TransactionNotifier is implemented by the mobile host. No wallet names,
// transaction identifiers, balances or addresses cross this interface.
type TransactionNotifier interface {
	NotifyTransaction()
}

type alertKey struct {
	walletID int
	hash     string
}

type transactionAlerts struct {
	mu       sync.Mutex
	listener TransactionNotifier
	recent   [128]alertKey
	next     int
}

// SetTransactionNotifier installs a local mobile notification sink.
func (s *Service) SetTransactionNotifier(listener TransactionNotifier) {
	s.alerts.set(listener)
}

func (a *transactionAlerts) set(listener TransactionNotifier) {
	a.mu.Lock()
	a.listener = listener
	a.mu.Unlock()
}

// Wallet callbacks may run while another goroutine is inside Service.Call.
// Stay independent of the request lock and call the host outside our lock.
func (a *transactionAlerts) publish(walletID int, hash string) bool {
	a.mu.Lock()
	if hash != "" {
		key := alertKey{walletID, hash}
		for _, old := range a.recent {
			if old == key {
				a.mu.Unlock()
				return false
			}
		}
		a.recent[a.next] = key
		a.next = (a.next + 1) % len(a.recent)
	}
	listener := a.listener
	a.mu.Unlock()
	if listener != nil {
		listener.NotifyTransaction()
	}
	return true
}
