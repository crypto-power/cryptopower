package flutterbridge

import (
	"context"
	"strconv"
	"time"

	"github.com/crypto-power/cryptopower/libwallet/assets/chains"
	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	"golang.org/x/sync/errgroup"
)

// Collect public addresses under the service lock. Startup never unlocks a
// wallet or starts a full history scan, and only fills missing cache entries.
func (s *Service) refreshMissingBalances() (any, error) {
	if !s.manager.ExchangeRateFetchingEnabled() {
		return object{}, nil
	}
	var reads []func(context.Context)
	vaults, err := s.profileVaults()
	if err != nil {
		return nil, err
	}
	for _, v := range append(vaults, profileVault{}) {
		if v.unreadable {
			continue
		}
		if state, _ := s.evmDiscovery.Load(v.id); state == "running" {
			continue
		}
		vault := s.vault(v.id)
		addr, verified, err := vault.Account()
		if err != nil || !verified {
			continue
		}
		networks := evm.Networks(string(s.manager.NetType()))
		if vault.LoadTokens(networks) != nil {
			continue
		}
		for _, net := range selectedNetworks(networks, s.evmSelection(v.id)) {
			prefix := v.id + "/" + strconv.FormatInt(net.ID, 10) + "/"
			assets := []string{net.Symbol}
			for _, token := range net.Tokens {
				assets = append(assets, token.Contract)
			}
			reads = append(reads, func(ctx context.Context) {
				for _, asset := range assets {
					key := prefix + asset
					if _, ok := s.evmBalances.Load(key); ok || ctx.Err() != nil {
						continue
					}
					if amount, err := net.Balance(ctx, addr, asset); err == nil && ctx.Err() == nil {
						if _, loaded := s.evmBalances.LoadOrStore(key, amount); !loaded {
							s.balanceRevision.Add(1)
						}
					}
				}
			})
		}
	}
	seen := map[string]bool{}
	for _, w := range s.manager.AllWallets() {
		id := w.WalletProfile().ID
		if id == "" || seen[id] || !w.IsWalletBackedUp() {
			continue
		}
		seen[id] = true
		for _, chain := range s.profileChains(id) {
			key := "profile/" + id + "/" + chain
			addr := s.publicAddress(key)
			if _, ok := s.chainBalances.Load(key); ok || addr == "" {
				continue
			}
			reads = append(reads, func(ctx context.Context) {
				if b, err := chains.Mainnet().Balances(ctx, chain, addr); err == nil && ctx.Err() == nil {
					if _, loaded := s.chainBalances.LoadOrStore(key, b); !loaded {
						s.balanceRevision.Add(1)
					}
				}
			})
		}
	}
	if len(reads) == 0 {
		return object{}, nil
	}
	return s.launch("startup-balances", func(parent context.Context) (any, error) {
		ctx, cancel := context.WithTimeout(parent, 25*time.Second)
		defer cancel()
		var group errgroup.Group
		group.SetLimit(8)
		for _, read := range reads {
			if ctx.Err() != nil {
				break
			}
			group.Go(func() error { read(ctx); return nil })
		}
		return object{}, group.Wait()
	})
}
