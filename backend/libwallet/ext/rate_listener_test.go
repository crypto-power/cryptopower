package ext

import (
	"sync"
	"testing"
)

func TestRateListenerLifecycle(t *testing.T) {
	s := &CommonRateSource{ratesListeners: make(map[string]*RateListener)}
	calls := 0
	err := s.AddRateListener(&RateListener{OnRateUpdated: func() { calls++; s.RemoveRateListener("test") }}, "test")
	if err != nil {
		t.Fatal(err)
	}
	s.pushlishRateUpdated()
	s.pushlishRateUpdated()
	if calls != 1 {
		t.Fatal("listener was not removed")
	}
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		for i := 0; i < 500; i++ {
			s.pushlishRateUpdated()
		}
	}()
	for i := 0; i < 500; i++ {
		if err := s.AddRateListener(&RateListener{}, "test"); err != nil {
			t.Fatal(err)
		}
		s.RemoveRateListener("test")
	}
	wg.Wait()
}
