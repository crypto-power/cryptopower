package flutterbridge

import (
	"context"
	"encoding/base64"
	"errors"
	"math"
	"net/http"
	"regexp"
	"time"

	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	www "github.com/decred/politeia/politeiawww/api/www/v1"
)

func publicGet(ctx context.Context, url string, out any) error {
	_, err := utils.HTTPRequest(&utils.ReqConfig{Method: http.MethodGet, HTTPURL: url, Context: ctx, Timeout: 10 * time.Second, Headers: http.Header{"User-Agent": {"CryptoPower"}}}, out)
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
				return nil, errors.New("Litecoin fee estimates unavailable on this network. Use the wallet default or enter a manual rate.")
			}
			rate = fees.HourFee
		}
		if !(rate > 0 && rate <= 1000000) {
			return nil, errors.New("invalid fee estimate")
		}
		return object{"rate": max(1000, int64(math.Ceil(rate*1000))), "asset": p.Name, "network": network}, nil
	})
}

// Public records never enter the Testnet voting database. The only queries
// are for the latest page and details of a listed record, without wallet data.
func (s *Service) browseProposals(ctx context.Context) (any, error) {
	var feed www.GetAllVettedReply
	if err := publicGet(ctx, libwallet.PoliteiaMainnetHost+"/v1/proposals/vetted", &feed); err != nil {
		return nil, err
	}
	rows := make([]object, 0, len(feed.Proposals))
	for _, p := range feed.Proposals {
		token := p.CensorshipRecord.Token
		if !recordToken.MatchString(token) || p.Name == "" {
			continue
		}
		rows = append(rows, object{"name": p.Name, "token": token, "timestamp": p.Timestamp, "published": p.PublishedAt, "comments": p.NumComments, "author": p.Username, "active": false, "status": "Mainnet · Read only", "readOnly": true})
	}
	if len(rows) == 0 {
		return nil, errors.New("no public records available")
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	s.publicFeed.Store(&rows)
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
