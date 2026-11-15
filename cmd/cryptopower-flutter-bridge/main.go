package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"

	"github.com/crypto-power/cryptopower/flutterbridge"
	"github.com/decred/dcrd/dcrutil/v4"
)

func main() {
	dataDir := flag.String("data-dir", dcrutil.AppDataDir("cryptopower", false), "wallet data directory")
	network := flag.String("network", "mainnet", "wallet network")
	flag.Parse()

	protocolOut := os.Stdout
	os.Stdout = os.Stderr

	service, err := flutterbridge.NewService(filepath.Clean(*dataDir), *network)
	if err != nil {
		writeResponse(protocolOut, map[string]any{"version": 1, "id": "0", "error": err.Error()})
		os.Exit(1)
	}
	defer service.Close()

	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 4096), 1024*1024)
	writer := bufio.NewWriter(protocolOut)
	for scanner.Scan() {
		payload := scanner.Text()
		fmt.Fprintln(writer, service.Call(payload))
		if err := writer.Flush(); err != nil {
			return
		}

		var req struct {
			Method string `json:"method"`
		}
		if json.Unmarshal([]byte(payload), &req) == nil && req.Method == "close" {
			return
		}
	}
	if err := scanner.Err(); err != nil {
		fmt.Fprintf(os.Stderr, "wallet bridge input error: %v\n", err)
	}
}

func writeResponse(out *os.File, value any) {
	_ = json.NewEncoder(out).Encode(value)
}
