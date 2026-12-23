package ext

import (
	"context"
	"errors"
	"testing"

	"github.com/crypto-power/cryptopower/ui/values"
)

func TestMarketPrivacyAndOutage(t *testing.T) {
	s, err := NewCommonRateSource(context.Background(), binance, nil)
	if err != nil {
		t.Fatal(err)
	}
	original := sources
	sources = nil
	defer func() { sources = original }()
	s.getTicker = func(values.Market) (*Ticker, error) { return &Ticker{LastTradePrice: 5}, nil }
	s.Refresh(true)
	last := s.LastUpdate()
	if last.IsZero() || !s.Ready() {
		t.Fatal("no prices")
	}
	s.getTicker = func(values.Market) (*Ticker, error) { return nil, errors.New("offline") }
	s.Refresh(true)
	if s.Name() != binance || !s.LastUpdate().Equal(last) || !s.Ready() {
		t.Fatal("outage lost source or changed timestamp")
	}
	started, finish, done := make(chan struct{}), make(chan struct{}), make(chan struct{})
	s.getTicker = func(values.Market) (*Ticker, error) {
		close(started)
		<-finish
		return &Ticker{LastTradePrice: 10}, nil
	}
	go func() { s.Refresh(true); close(done) }()
	<-started
	s.ToggleStatus(true)
	close(finish)
	<-done
	if s.Ready() || s.GetTicker(values.DCRUSDTMarket, true) != nil {
		t.Fatal("old prices returned in privacy mode")
	}
	s.ToggleStatus(false)
	if err := s.ToggleSource(none); err != nil || s.Name() != none {
		t.Fatal("could not switch off prices")
	}
}
