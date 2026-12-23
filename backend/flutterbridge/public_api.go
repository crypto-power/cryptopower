package flutterbridge

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math"
	"net"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	www "github.com/decred/politeia/politeiawww/api/www/v1"
)

func publicGet(ctx context.Context, url string, out any) error {
	return publicRequest(ctx, url, nil, out)
}

func publicRequest(ctx context.Context, url string, body []byte, out any) error {
	cfg := &utils.ReqConfig{Method: http.MethodGet, HTTPURL: url, Context: ctx, Timeout: 10 * time.Second, Headers: http.Header{"User-Agent": {"CryptoPower"}}}
	if body != nil {
		cfg.Method, cfg.Payload = http.MethodPost, body
		cfg.Headers.Set("Content-Type", "application/json")
	}
	_, err := utils.HTTPRequest(cfg, out)
	// The Politeia feed can time out on a cold connection. Only retry these
	// read-only requests, including the vote summary lookup, never a vote.
	var networkError net.Error
	if strings.HasPrefix(url, libwallet.PoliteiaMainnetHost+"/") && ctx.Err() == nil && errors.As(err, &networkError) && networkError.Timeout() {
		cfg.Timeout = 20 * time.Second
		_, err = utils.HTTPRequest(cfg, out)
	}
	if err != nil {
		return errors.New("service unavailable, try again later")
	}
	return ctx.Err()
}

func (s *Service) publicAPI(method string, p featureParams) (any, error) {
	m := s.manager
	if method == "checkUpdate" {
		if !m.IsHTTPAPIPrivacyModeOff(utils.UpdateAPI) {
			return nil, errors.New("enable Check for Update API in Settings")
		}
		return s.launch("release", func(ctx context.Context) (any, error) {
			var res struct {
				Tag string `json:"tag_name"`
			}
			if err := publicGet(ctx, "https://api.github.com/repos/crypto-power/cryptopower/releases/latest", &res); err != nil {
				return nil, err
			}
			if res.Tag == "" {
				return nil, errors.New("no published version available")
			}
			return object{"version": res.Tag}, nil
		})
	}
	if !m.IsHTTPAPIPrivacyModeOff(utils.FeeRateHTTPAPI) {
		return nil, errors.New("enable Fee Rates API in Settings")
	}
	network := m.NetType()
	if network != utils.Testnet && network != utils.Mainnet {
		return nil, errors.New("no fee service for this network")
	}
	path := ""
	if network == utils.Testnet {
		path = "/testnet"
	}
	if p.Name != "BTC" && p.Name != "LTC" {
		return nil, errors.New("unsupported fee asset")
	}
	return s.launch("fees", func(ctx context.Context) (any, error) {
		var rate float64
		if p.Name == "BTC" {
			var rates map[string]float64
			if err := publicGet(ctx, "https://blockstream.info"+path+"/api/fee-estimates", &rates); err != nil {
				return nil, err
			}
			rate = rates["6"]
		} else {
			var fees struct{ HourFee float64 }
			if err := publicGet(ctx, "https://litecoinspace.org"+path+"/api/v1/fees/recommended", &fees); err != nil {
				return nil, errors.New("fee estimates unavailable for Litecoin on this network. Use the wallet default or enter a manual rate")
			}
			rate = fees.HourFee
		}
		if !(rate > 0 && rate <= 1000000) {
			return nil, errors.New("invalid fee estimate")
		}
		return object{"rate": max(1000, int64(math.Ceil(rate*1000))), "asset": p.Name, "network": network}, nil
	})
}

func publicProposalRow(p www.ProposalRecord, summary www.VoteSummary) object {
	row := object{"name": p.Name, "token": p.CensorshipRecord.Token, "version": p.Version, "timestamp": p.Timestamp, "published": p.PublishedAt, "comments": p.NumComments, "author": p.Username, "active": false, "readOnly": true}
	switch {
	case p.Status == www.PropStatusAbandoned:
		row["status"] = "Abandoned"
	case summary.Status == www.PropVoteStatusStarted:
		row["status"] = "Voting"
	case summary.Status == www.PropVoteStatusFinished:
		row["status"] = "Rejected"
		if summary.Approved {
			row["status"] = "Approved"
		}
	case summary.Status == www.PropVoteStatusInvalid:
		row["status"] = "Vote data unavailable"
		return row
	default:
		row["status"] = "In Discussion"
		return row
	}
	var yes, no uint64
	for _, r := range summary.Results {
		switch r.Option.Id {
		case "yes":
			yes = r.VotesReceived
		case "no":
			no = r.VotesReceived
		}
	}
	row["yes"], row["no"] = yes, no
	row["eligible"], row["quorum"], row["pass"] = summary.EligibleTickets, summary.QuorumPercentage, summary.PassPercentage
	return row
}

// Only public record tokens are sent for vote summaries. These records never
// enter the Testnet voting database, even while Mainnet voting is in progress.
func (s *Service) browseProposals(ctx context.Context) (any, error) {
	var feed www.GetAllVettedReply
	if err := publicGet(ctx, libwallet.PoliteiaMainnetHost+"/v1/proposals/vetted", &feed); err != nil {
		return nil, err
	}
	tokens := make([]string, 0, len(feed.Proposals))
	records := make([]www.ProposalRecord, 0, len(feed.Proposals))
	for _, p := range feed.Proposals {
		token := p.CensorshipRecord.Token
		if recordToken.MatchString(token) && p.Name != "" {
			tokens = append(tokens, token)
			records = append(records, p)
		}
	}
	if len(tokens) == 0 {
		return nil, errors.New("no public records available")
	}
	body, err := json.Marshal(www.BatchVoteSummary{Tokens: tokens})
	if err != nil {
		return nil, err
	}
	var reply www.BatchVoteSummaryReply
	url := libwallet.PoliteiaMainnetHost + www.PoliteiaWWWAPIRoute + www.RouteBatchVoteSummary
	if err := publicRequest(ctx, url, body, &reply); err != nil {
		if s.publicFeed.Load() != nil {
			return nil, errors.New("vote refresh failed. Showing previous proposals. Try syncing again")
		}
		// On first load, retain the proposal text and flag missing vote data.
		reply.Summaries = nil
	}
	rows := make([]object, 0, len(records))
	for _, p := range records {
		rows = append(rows, publicProposalRow(p, reply.Summaries[p.CensorshipRecord.Token]))
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	s.savePublicFeed(rows)
	return object{"proposals": rows}, nil
}

var recordToken = regexp.MustCompile("^(?:[0-9a-f]{16}|[0-9a-f]{64})$")

func (s *Service) browseDescription(token string) (any, error) {
	if feed := s.publicFeed.Load(); feed != nil {
		for _, p := range *feed {
			if p["token"] != token {
				continue
			}
			return s.launch("description", func(ctx context.Context) (any, error) {
				var reply www.ProposalDetailsReply
				if err := publicGet(ctx, libwallet.PoliteiaMainnetHost+"/v1/proposals/"+token, &reply); err != nil {
					return nil, err
				}
				if reply.Proposal.CensorshipRecord.Token == token {
					for _, file := range reply.Proposal.Files {
						if file.Name == "index.md" {
							body, err := base64.StdEncoding.DecodeString(file.Payload)
							if err == nil {
								return object{"body": string(body)}, nil
							}
						}
					}
				}
				return nil, errors.New("proposal text unavailable")
			})
		}
	}
	return nil, errors.New("refresh the public proposals list")
}

// Persist only the public summaries the user chose to browse, never wallet
// data, proposal files or voting eligibility. Keep them out of Politeia's DB.
const publicFeedKey = "testnet.publicProposalSummaries.v1"

func (s *Service) savePublicFeed(rows []object) {
	if b, err := json.Marshal(rows); err == nil {
		s.manager.SaveAppConfigValue(publicFeedKey, string(b))
	}
	s.publicFeed.Store(&rows)
	s.proposalRevision.Add(1)
}

func (s *Service) restorePublicFeed() {
	var encoded string
	s.manager.ReadAppConfigValue(publicFeedKey, &encoded)
	var rows []object
	if encoded == "" || json.Unmarshal([]byte(encoded), &rows) != nil || len(rows) == 0 {
		return
	}
	for _, row := range rows {
		token, _ := row["token"].(string)
		name, _ := row["name"].(string)
		if !recordToken.MatchString(token) || name == "" {
			return
		}
		row["readOnly"], row["active"] = true, false
	}
	s.publicFeed.Store(&rows)
}
