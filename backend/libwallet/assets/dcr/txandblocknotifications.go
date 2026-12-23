package dcr

import (
	"decred.org/dcrwallet/v5/errors"
	"decred.org/dcrwallet/v5/wallet"
	sharedW "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
)

func (asset *Asset) listenForTransactions() {
	asset.syncData.mu.Lock()
	defer asset.syncData.mu.Unlock()
	if asset.syncData.stopTransactions != nil || asset.syncData.syncCanceled == nil {
		return
	}
	done := make(chan struct{})
	stop := make(chan struct{})
	asset.syncData.stopTransactions = func() {
		close(stop)
		<-done
	}
	go func() {
		defer close(done)
		n := asset.Internal().DCR.NtfnServer.TransactionNotifications()
		processNotifications(n.C, stop, n.Done, asset.processTransactionNotification)
	}()
}

// dcrwallet can send on its unbuffered notification channel while holding
// the wallet lock. Both transaction decoding and mixer checks need that
// same lock. Keep receiving while a single worker processes events in order
// so an unmined transaction can never overwrite its later confirmation.
func processNotifications(in <-chan *wallet.TransactionNotifications, stop <-chan struct{}, unsubscribe func(), process func(*wallet.TransactionNotifications)) {
	work := make(chan *wallet.TransactionNotifications)
	done := make(chan struct{})
	go func() {
		defer close(done)
		for notification := range work {
			process(notification)
		}
	}()
	var pending []*wallet.TransactionNotifications
	defer func() {
		// Done starts draining the upstream channel. Release the producer
		// before waiting on any wallet reads in the consumer.
		unsubscribe()
		for _, v := range pending {
			work <- v
		}
		close(work)
		<-done
	}()
	for {
		var send chan<- *wallet.TransactionNotifications
		var next *wallet.TransactionNotifications
		if len(pending) > 0 {
			send, next = work, pending[0]
		}
		select {
		case <-stop:
			return
		case v, ok := <-in:
			if !ok {
				return
			}
			if v != nil {
				pending = append(pending, v)
			}
		case send <- next:
			pending[0] = nil
			pending = pending[1:]
		}
	}
}

func (asset *Asset) processTransactionNotification(v *wallet.TransactionNotifications) {
	for _, transaction := range v.UnminedTransactions {
		tempTransaction, err := asset.decodeTransactionWithTxSummary(&transaction, nil)
		if err != nil {
			log.Errorf("[%d] Error ntfn parse tx: %v", asset.ID, err)
			continue
		}

		overwritten, err := asset.GetWalletDataDb().SaveOrUpdate(&sharedW.Transaction{}, tempTransaction)
		if err != nil {
			log.Errorf("[%d] New Tx save err: %v", asset.ID, err)
			continue
		}

		if !overwritten {
			log.Infof("[%d] New Transaction %s", asset.ID, tempTransaction.Hash)
			asset.mempoolTransactionNotification(tempTransaction)
		}
	}

	for _, block := range v.AttachedBlocks {
		blockHash := block.Header.BlockHash()
		for _, transaction := range block.Transactions {
			tempTransaction, err := asset.decodeTransactionWithTxSummary(&transaction, &blockHash)
			if err != nil {
				log.Errorf("[%d] Error ntfn parse tx: %v", asset.ID, err)
				continue
			}

			_, err = asset.GetWalletDataDb().SaveOrUpdate(&sharedW.Transaction{}, tempTransaction)
			if err != nil {
				log.Errorf("[%d] Incoming block replace tx error :%v", asset.ID, err)
				continue
			}
			asset.publishTransactionConfirmed(transaction.Hash.String(), int32(block.Header.Height))
		}

		asset.publishBlockAttached(int32(block.Header.Height))
	}

	if len(v.AttachedBlocks) > 0 {
		asset.checkWalletMixers()
	}

}

// AddTxAndBlockNotificationListener registers a set of functions to be invoked
// when a transaction or block update is processed by the asset. If async is
// true, the provided callback methods will be called from separate goroutines,
// allowing notification senders to continue their operation without waiting
// for the listener to complete processing the notification. This asyncrhonous
// handling is especially important for cases where the wallet process that
// sends the notification temporarily prevents access to other wallet features
// until all notification handlers finish processing the notification. If a
// notification handler were to try to access such features, it would result
// in a deadlock.
func (asset *Asset) AddTxAndBlockNotificationListener(txAndBlockNotificationListener *sharedW.TxAndBlockNotificationListener, uniqueIdentifier string) error {
	asset.notificationListenersMu.Lock()
	defer asset.notificationListenersMu.Unlock()

	_, ok := asset.txAndBlockNotificationListeners[uniqueIdentifier]
	if ok {
		return errors.New(utils.ErrListenerAlreadyExist)
	}

	asset.txAndBlockNotificationListeners[uniqueIdentifier] = txAndBlockNotificationListener
	return nil
}

func (asset *Asset) RemoveTxAndBlockNotificationListener(uniqueIdentifier string) {
	asset.notificationListenersMu.Lock()
	defer asset.notificationListenersMu.Unlock()

	delete(asset.txAndBlockNotificationListeners, uniqueIdentifier)
}

func (asset *Asset) checkWalletMixers() {
	if asset.IsAccountMixerActive() {
		unmixedAccount := asset.ReadInt32ConfigValueForKey(sharedW.AccountMixerUnmixedAccount, -1)
		hasMixableOutput := asset.accountHasMixableOutput(unmixedAccount)
		if !hasMixableOutput {
			log.Infof("[%d] unmixed account does not have a mixable output, stopping account mixer", asset.ID)
			err := asset.StopAccountMixer()
			if err != nil {
				log.Errorf("Error stopping account mixer: %v", err)
			}
		}
	}
}

func (asset *Asset) mempoolTransactionNotification(transaction *sharedW.Transaction) {
	asset.notificationListenersMu.RLock()
	defer asset.notificationListenersMu.RUnlock()

	for _, txAndBlockNotificationListener := range asset.txAndBlockNotificationListeners {
		if txAndBlockNotificationListener.OnTransaction != nil {
			go txAndBlockNotificationListener.OnTransaction(asset.ID, transaction)
		}
	}
}

func (asset *Asset) publishTransactionConfirmed(transactionHash string, blockHeight int32) {
	asset.notificationListenersMu.RLock()
	defer asset.notificationListenersMu.RUnlock()

	for _, txAndBlockNotificationListener := range asset.txAndBlockNotificationListeners {
		if txAndBlockNotificationListener.OnTransactionConfirmed != nil {
			go txAndBlockNotificationListener.OnTransactionConfirmed(asset.ID, transactionHash, blockHeight)
		}
	}
}

func (asset *Asset) publishBlockAttached(blockHeight int32) {
	asset.notificationListenersMu.RLock()
	defer asset.notificationListenersMu.RUnlock()

	for _, txAndBlockNotificationListener := range asset.txAndBlockNotificationListeners {
		if txAndBlockNotificationListener.OnBlockAttached != nil {
			go txAndBlockNotificationListener.OnBlockAttached(asset.ID, blockHeight)
		}
	}
}

func (asset *Asset) IsNotificationListenerExist(uniqueIdentifier string) bool {
	_, ok := asset.txAndBlockNotificationListeners[uniqueIdentifier]
	return ok
}
