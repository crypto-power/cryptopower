package flutterbridge

import (
	"github.com/crypto-power/cryptopower/libwallet"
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
	out["marketEnabled"] = m.ExchangeRateFetchingEnabled()
	out["marketRefreshing"] = m.RateSource.Refreshing()
	out["privacy"] = m.IsPrivacyModeOn()
	if m.ExchangeRateFetchingEnabled() {
		for asset, market := range values.AssetExchangeMarketValue {
			if t := m.RateSource.GetTicker(market, true); t != nil && t.LastTradePrice > 0 {
				quotes[asset.String()] = object{"price": t.LastTradePrice, "change": t.PriceChangePercent}
			}
		}
		if updated := m.RateSource.LastUpdate(); !updated.IsZero() {
			out["updated"] = updated.Unix()
		}
	}
	if !m.IsPrivacyModeOn() && m.IsHTTPAPIPrivacyModeOff(utils.GovernanceHTTPAPI) && m.Politeia != nil && m.NetType() == utils.Mainnet {
		rows := []object{}
		proposals, err := m.Politeia.GetProposalsRaw(libwallet.ProposalCategoryAll, 0, 3, true, "")
		if err == nil {
			for _, p := range proposals {
				rows = append(rows, proposalRow(libwallet.Proposal{Proposal: p}))
			}
		}
		out["proposals"] = rows
	}
	return out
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
