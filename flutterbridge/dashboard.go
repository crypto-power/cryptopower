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
	if !m.IsPrivacyModeOn() && m.IsHTTPAPIPrivacyModeOff(utils.GovernanceHTTPAPI) && m.Politeia != nil {
		rows := []object{}
		proposals, err := m.Politeia.GetProposalsRaw(libwallet.ProposalCategoryAll, 0, 3, true, "")
		if err == nil {
			for _, p := range proposals {
				status := map[int32]string{libwallet.ProposalCategoryApproved: "Approved", libwallet.ProposalCategoryRejected: "Rejected", libwallet.ProposalCategoryPre: "In Discussion", libwallet.ProposalCategoryActive: "Voting", libwallet.ProposalCategoryAbandoned: "Abandoned"}[p.Category]
				rows = append(rows, object{"name": p.Name, "author": p.Username, "version": p.Version, "status": status, "timestamp": p.Timestamp, "yes": p.YesVotes, "no": p.NoVotes, "pass": p.PassPercentage})
			}
		}
		out["proposals"] = rows
	}
	return out
}
