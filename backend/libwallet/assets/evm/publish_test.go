package evm

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestPublishNoReplace(t *testing.T) {
	file := filepath.Join(t.TempDir(), "account.json")
	results := make(chan error, 2)
	for _, s := range []string{"first", "second"} {
		go func() { results <- writeJSON(file, s, true) }()
	}
	a, b := <-results, <-results
	if a != nil {
		a, b = b, a
	}
	if a != nil || !errors.Is(b, os.ErrExist) {
		t.Fatalf("unexpected writers: %v %v", a, b)
	}
	info, err := os.Stat(file)
	if err != nil || info.Mode().Perm()&0077 != 0 {
		t.Fatal("account unavailable or public")
	}
}
