//go:build btcmixing

package btc

import (
	"context"
	"errors"
	"math"
	"sync"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/wire"
	"github.com/btcsuite/btcwallet/waddrmgr"
	"github.com/btcsuite/btcwallet/wallet"

	"github.com/crypto-power/cryptopower/libwallet/utils"
)

func (asset *Asset) startChainClient() error { return asset.chainClient.Start(asset.syncCtx) }

const (
	unmixedName = "CryptoPower BTC mixer input"
	mixedName   = "CryptoPower BTC mixer output"
)

type mixSession struct {
	mu     sync.Mutex
	cancel context.CancelFunc
	done   chan struct{}
	phase  string
}

func (asset *Asset) BitcoinMixerAvailable() bool {
	return asset.NetType() == utils.Simulation && asset.chainParams.Net == wire.SimNet && !asset.IsWatchingOnlyWallet()
}

func (asset *Asset) BitcoinMixerActivity() (bool, string) {
	asset.mix.mu.Lock()
	defer asset.mix.mu.Unlock()
	return asset.mix.cancel != nil, asset.mix.phase
}

func mixAccount(w *wallet.Wallet, name string, create bool) (uint32, error) {
	scope := waddrmgr.KeyScopeBIP0044
	id, err := w.AccountNumber(scope, name)
	if waddrmgr.IsError(err, waddrmgr.ErrAccountNotFound) {
		if !create {
			return 0, nil
		}
		return w.NextAccount(scope, name)
	}
	if err == nil && (id == 0 || id == waddrmgr.ImportedAddrAccount) {
		return 0, errors.New("BTC mixing requires dedicated accounts")
	}
	return id, err
}

// The fork only accepts legacy P2PKH. Never point it at the normal BIP84
// account, even when the numerical account indices happen to match.
func (asset *Asset) SetupBitcoinMixer(pass string) (string, error) {
	if !asset.BitcoinMixerAvailable() || !asset.IsSynced() {
		return "", errors.New("sync a Simnet Bitcoin wallet first")
	}
	asset.mix.mu.Lock()
	defer asset.mix.mu.Unlock()
	if asset.mix.cancel != nil {
		return "", errors.New("stop the Bitcoin mixer first")
	}
	if err := asset.UnlockWallet(pass); err != nil {
		return "", err
	}
	defer asset.LockWallet()
	w := asset.Internal().BTC
	input, err := mixAccount(w, unmixedName, true)
	if err != nil {
		return "", err
	}
	if _, err = mixAccount(w, mixedName, true); err != nil {
		return "", err
	}
	addr, err := w.CurrentAddress(input, waddrmgr.KeyScopeBIP0044)
	if err != nil {
		return "", err
	}
	return addr.EncodeAddress(), nil
}

// Read only outputs under the named legacy accounts. ListUnspent excludes
// locked inputs, so don't compute a progress percentage during a round.
func mixBalance(w *wallet.Wallet, name string, minConf int32) (btcutil.Amount, error) {
	rows, err := w.ListUnspent(minConf, math.MaxInt32, name)
	if err != nil {
		return 0, err
	}
	var total btcutil.Amount
	for _, row := range rows {
		addr, err := btcutil.DecodeAddress(row.Address, w.ChainParams())
		if err != nil {
			return 0, err
		}
		if _, ok := addr.(*btcutil.AddressPubKeyHash); !ok {
			continue
		}
		amount, err := btcutil.NewAmount(row.Amount)
		if err != nil {
			return 0, err
		}
		total += amount
	}
	return total, nil
}

func (asset *Asset) BitcoinMixerStatus() (map[string]any, error) {
	if !asset.BitcoinMixerAvailable() {
		return nil, errors.New("use Simnet for experimental Bitcoin mixing")
	}
	active, phase := asset.BitcoinMixerActivity()
	status := map[string]any{"active": active, "phase": phase, "synced": asset.IsSynced(), "configured": false}
	w := asset.Internal().BTC
	in, err := mixAccount(w, unmixedName, false)
	if err != nil || in == 0 {
		return status, err
	}
	out, err := mixAccount(w, mixedName, false)
	if err != nil || out == 0 {
		return status, err
	}
	status["configured"] = true
	for key, name := range map[string]string{"mixedBalance": mixedName, "unmixedBalance": unmixedName} {
		value, err := mixBalance(w, name, 0)
		if err != nil {
			return nil, err
		}
		status[key] = value.String()
	}
	return status, nil
}

// Unlike StartAutoMixer, MixAccount accepts a caller-owned context. Drain
// notifications throughout each round so a slow peer cannot block wallet sync.
func (asset *Asset) StartBitcoinMixer(pass string, quote func() (btcutil.Amount, error), capRate btcutil.Amount) error {
	if !asset.BitcoinMixerAvailable() || !asset.IsSynced() || asset.IsRescanning() {
		return errors.New("sync the Bitcoin Simnet wallet first")
	}
	if quote == nil || capRate < MinFeeRatePerkvB {
		return errors.New("invalid mixer fee policy")
	}
	asset.mix.mu.Lock()
	defer asset.mix.mu.Unlock()
	if asset.mix.cancel != nil {
		return errors.New("the Bitcoin mixer is already running")
	}
	w := asset.Internal().BTC
	input, err := mixAccount(w, unmixedName, false)
	if err != nil {
		return err
	}
	output, err := mixAccount(w, mixedName, false)
	if err != nil {
		return err
	}
	if input == 0 || output == 0 || input == output {
		return errors.New("set up dedicated Bitcoin mixer accounts first")
	}
	if !w.ChainSynced() {
		return errors.New("waiting for Bitcoin transaction sync")
	}
	if err = asset.UnlockWallet(pass); err != nil {
		return err
	}
	asset.notificationListenersMu.RLock()
	ctx, cancel := context.WithCancel(asset.syncCtx)
	asset.notificationListenersMu.RUnlock()
	done := make(chan struct{})
	asset.mix.cancel, asset.mix.done, asset.mix.phase = cancel, done, "Waiting for a block"
	notifications := w.NtfnServer.TransactionNotifications()
	go func() {
		var round chan string
		defer func() {
			cancel()
			notifications.Done()
			if round != nil {
				<-round
			}
			w.Lock()
			asset.mix.mu.Lock()
			asset.mix.cancel = nil
			asset.mix.phase = "Stopped"
			close(done)
			asset.mix.mu.Unlock()
		}()
		setPhase := func(phase string) {
			asset.mix.mu.Lock()
			asset.mix.phase = phase
			asset.mix.mu.Unlock()
		}
		for {
			select {
			case <-ctx.Done():
				return
			case msg, ok := <-notifications.C:
				if !ok {
					return
				}
				if len(msg.AttachedBlocks) == 0 || round != nil || !w.ChainSynced() || ctx.Err() != nil {
					continue
				}
				round = make(chan string, 1)
				go func(result chan<- string) {
					rate, err := quote()
					if err != nil || rate < MinFeeRatePerkvB || rate > capRate {
						result <- "Waiting for an acceptable fee rate"
						return
					}
					funds, err := mixBalance(w, unmixedName, 2)
					if err != nil || funds == 0 {
						result <- "Waiting for confirmed inputs"
						return
					}
					if ctx.Err() != nil || w.Locked() {
						result <- "Wallet locked"
						cancel()
						return
					}
					setPhase("Mixing · waiting for peers")
					if err := w.MixAccount(ctx, input, output, 1, rate); err != nil {
						result <- "Round failed · retrying on the next block"
						return
					}
					result <- "Waiting for a block"
				}(round)
			case phase := <-round:
				round = nil
				setPhase(phase)
			}
		}
	}()
	return nil
}

func (asset *Asset) StopBitcoinMixer() {
	asset.mix.mu.Lock()
	cancel, done := asset.mix.cancel, asset.mix.done
	asset.mix.mu.Unlock()
	if cancel != nil {
		cancel()
		<-done
	}
}
