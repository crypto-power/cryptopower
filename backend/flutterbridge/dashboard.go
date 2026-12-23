package flutterbridge

import (
	"strconv"

	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/assets/chains"
	"github.com/crypto-power/cryptopower/libwallet/assets/evm"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/crypto-power/cryptopower/ui/values"
)

// Read only local wallet and cached market and governance data. Opening the
// overview must not trigger a proposal sync or send any wallet data off device.
func (s *Service) dashboard() object {
	m := s.manager
	wallets := []walletOverview{}
	for _, wallet := range m.AllWallets() {
		if !wallet.WalletOpened() {
			continue
		}
		if item, err := s.walletOverviewFor(wallet.GetWalletID()); err == nil {
			wallets = append(wallets, item)
		}
	}
	quotes := object{}
	out := object{"wallets": wallets, "quotes": quotes}
	out["testnet"] = m.NetType() == utils.Testnet
	out["networkBalances"] = s.networkBalances()
	out["marketEnabled"] = m.ExchangeRateFetchingEnabled()
	out["marketRefreshing"] = m.RateSource.Refreshing()
	out["privacy"] = m.IsPrivacyModeOn()
	if m.ExchangeRateFetchingEnabled() {
		for asset, market := range values.AssetExchangeMarketValue {
			if t := m.RateSource.GetTicker(market, true); t != nil && t.LastTradePrice > 0 {
				quotes[asset.String()] = object{"price": t.LastTradePrice, "change": t.PriceChangePercent}
			}
		}
		for _, market := range values.EVMQuoteMarkets {
			if t := m.RateSource.GetTicker(market, true); t != nil && t.LastTradePrice > 0 {
				quotes[market.AssetString()] = object{"price": t.LastTradePrice, "change": t.PriceChangePercent}
			}
		}
		if updated := m.RateSource.LastUpdate(); !updated.IsZero() {
			out["updated"] = updated.Unix()
		}
	}
	if m.IsHTTPAPIPrivacyModeOff(utils.GovernanceHTTPAPI) {
		if rows, err := s.proposalRows(3, ""); err == nil {
			out["proposals"] = rows
		}
	}
	return out
}

// Both pages use the same source. Public Testnet browsing is read-only
// and never initiates a refresh from the dashboard.
func (s *Service) proposalRows(limit int32, query string) ([]object, error) {
	m := s.manager
	rows := []object{}
	if m.NetType() == utils.Testnet {
		if feed := s.publicFeed.Load(); feed != nil && m.IsHTTPAPIPrivacyModeOff(utils.GovernanceHTTPAPI) {
			rows = (*feed)[:min(int(limit), len(*feed))]
		}
		return rows, nil
	}
	if m.NetType() != utils.Mainnet || m.Politeia == nil {
		return rows, nil
	}
	proposals, err := m.Politeia.GetProposalsRaw(libwallet.ProposalCategoryAll, 0, limit, true, query)
	if err != nil {
		return nil, err
	}
	for _, p := range proposals {
		rows = append(rows, proposalRow(libwallet.Proposal{Proposal: p}))
	}
	return rows, nil
}

func proposalRow(p libwallet.Proposal) object {
	status := map[int32]string{
		libwallet.ProposalCategoryApproved: "Approved", libwallet.ProposalCategoryRejected: "Rejected",
		libwallet.ProposalCategoryPre: "In Discussion", libwallet.ProposalCategoryActive: "Voting",
		libwallet.ProposalCategoryAbandoned: "Abandoned",
	}[p.Category]
	return object{
		"token": p.Token, "name": p.Name, "author": p.Username, "category": p.Category,
		"active": p.Category == libwallet.ProposalCategoryActive, "version": p.Version,
		"status": status, "timestamp": p.Timestamp, "published": p.PublishedAt,
		"yes": p.YesVotes, "no": p.NoVotes, "pass": p.PassPercentage, "comments": p.NumComments,
		"quorum": p.QuorumPercentage, "eligible": p.EligibleTickets,
	}
}

// Value only catalog contracts. Never infer a holding from transfer history
// or give a user-imported token a market quote based on its ticker.
func (s *Service) networkBalances() map[string][]string {
	amounts := map[string][]string{}
	add := func(symbol, amount string) { amounts[symbol] = append(amounts[symbol], amount) }
	seen := map[string]bool{}
	for _, w := range s.manager.AllWallets() {
		id := w.WalletProfile().ID
		if id == "" || seen[id] || !w.IsWalletBackedUp() {
			continue
		}
		seen[id] = true
		for _, coin := range s.profileChains(id) {
			raw, _ := s.chainBalances.Load("profile/" + id + "/" + coin)
			b, _ := raw.(chains.Balance)
			add(coin, b.Native)
			if s.usdtEnabled(id, coin) {
				add("USDT", b.Token)
			}
		}
	}
	catalog := evm.Networks(string(s.manager.NetType()))
	if len(catalog) == 0 {
		return amounts
	}
	vaults, err := s.profileVaults()
	if err != nil {
		vaults = nil
	}
	for _, v := range append(vaults, profileVault{}) {
		if v.unreadable {
			continue
		}
		if _, verified, err := s.vault(v.id).Account(); err != nil || !verified {
			continue
		}
		for _, net := range selectedNetworks(catalog, s.evmSelection(v.id)) {
			prefix := v.id + "/" + strconv.FormatInt(net.ID, 10) + "/"
			read := func(symbol, key string) {
				raw, _ := s.evmBalances.Load(prefix + key)
				amount, _ := raw.(string)
				add(symbol, amount)
			}
			read(net.Symbol, net.Symbol)
			for _, token := range net.Tokens {
				read(token.Symbol, token.Contract)
			}
		}
	}
	return amounts
}
