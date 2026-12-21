package flutterbridge

import "testing"

func TestLaunchRecordedBeforeWalletSetup(t *testing.T) {
	root := t.TempDir()
	for i := 0; i < 2; i++ {
		s, err := NewService(root, "testnet")
		if err != nil {
			t.Fatal(err)
		}
		result := callForResult[object](t, s, "first", "recordLaunch", "{}")
		s.Close()
		if result["firstLaunch"] != (i == 0) {
			t.Fatalf("launch %d returned %v", i, result)
		}
	}
}
