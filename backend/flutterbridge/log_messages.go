package flutterbridge

import (
	"fmt"
	"math"

	"github.com/crypto-power/cryptopower/ui/values"
)

// Keys here match exact upstream messages. Values replace all arguments,
// including wallet names, transaction hashes, key paths and error text.
var diagnosticMessages = map[string]string{
	"db closed successfully":                                                         "Database closed",
	"Shutdown log rotator successfully":                                              "Log rotator stopped",
	"DB.Save error: %v":                                                              "Database write failed",
	"closing upstream db failed: %v":                                                 "Database close failed",
	"loading properties of wallet=%v at location=%v":                                 "Loading wallet properties",
	"Failed to close wallet: %v":                                                     "Failed to close wallet",
	"tx db closed with error: %v":                                                    "Transaction database close failed",
	"Set discovered accounts = true for wallet %d":                                   "Account discovery complete",
	"(%s) full network shutdown protocols completed.":                                "Network shutdown complete",
	"Undocumented file at %s moved to %s":                                            "Moved unrecognized wallet data",
	"error setting user config value for key: %s, error: %v":                         "Saving wallet settings failed",
	"error reading user config value for key: %s, error: %v":                         "Reading wallet settings failed",
	"error deleting user config value for key: %s, error: %v":                        "Deleting wallet settings failed",
	"Canceling sync. May take a while for sync to fully cancel.":                     "Canceling sync",
	"Cancelling sync. May take a while for sync to fully cancel.":                    "Canceling sync",
	"Stopping (%s) wallet and its neutrino interface":                                "Stopping wallet and Neutrino",
	"Synchronizing wallet (%s) with network...":                                      "Synchronizing wallet with network...",
	"(%v) SPV wallet closed":                                                         "SPV wallet closed",
	"Stopping chain client failed: %v":                                               "Stopping chain client failed",
	"couldn't start Neutrino client: %v":                                             "Starting Neutrino client failed",
	"subscribing to notifications failed: %v":                                        "Subscribing to notifications failed",
	"Step 1 of 3 - fetching fetchCFiltersStarted.":                                   "Step 1 of 3 - fetching compact filters.",
	"Account %d next child indexes: external:%d internal:%d":                         "Updated address discovery indexes",
	"Returning address (account=%v branch=%v child=%v)":                              "Returning wallet address",
	"Registered for transaction notifications for %v HD address(es)":                 "Registered for HD address notifications",
	"Registered for transaction notifications for %v imported address(es)":           "Registered for imported address notifications",
	"Set wallet birthday to block %d (%v).":                                          "Set wallet birthday",
	"RECOVERY MODE ENABLED -- rescanning for used addresses with recovery_window=%d": "Recovery enabled, rescanning for used addresses",
	"rescan job failed: %v":                                                          "Rescan failed",
	"Rescan for %d %s failed: %v":                                                    "Rescan failed",
	"Rescan canceled through context":                                                "Rescan canceled",
	"Tx Index Error: %v":                                                             "Transaction indexing failed",
	"[%d] Index tx replace tx err : %v":                                              "Updating transaction index failed",
	"[%d] Set tx index end block height error: ":                                     "Saving transaction index height failed",
	"[%d] Get tx indexing start point error: %v":                                     "Reading transaction index height failed",
	"[%d] Post-indexing tx count error :%v":                                          "Counting indexed transactions failed",
	"[%d] New Transaction %s":                                                        "New transaction",
	"[%d] Stopping cspp mixer":                                                       "Stopping mixer",
	"[%d] Error stopping cspp mixer: %v":                                             "Stopping mixer failed",
	"[%d] Running ticket buyer":                                                      "Running ticket buyer",
	"[%d] Purchased ticket %v at stake difficulty %v":                                "Purchased ticket",
	"fetching ticker canceled: %v":                                                   "Fetching ticker canceled",
	"zero-price returned from coinpaprika for asset with ticker %s":                  "Coinpaprika returned a zero price",
	"New valid peer %s (%s)":                                                         "Connected to a peer",
	"Lost peer %s":                                                                   "Disconnected from a peer",
}

// Plain messages are allowed only by exact equality. A formatted message is
// never passed to a formatter, even if it appears to be from a known caller.
func reviewedLogMessage(tag, template string, args []any) string {
	switch template {
	case "Creating Wallet", "Created Wallet", "Created Watching Only Wallet", "Deleting Wallet",
		"Opened wallet", "Shutting down libwallet", "Shutting down log rotator",
		"Network cancel callback missing", "Deleting bad wallet", "No wallets to clean were found",
		"Clean all deleted wallets", "DEX client has been initialized successfully...",
		"The wallet has been temporarily unlocked", "The wallet has been unlocked without a time limit",
		"The wallet has been locked", "The wallet has been locked due to timeout.",
		"The wallet has been locked due to an incorrect passphrase.",
		"Starting native BTC wallet sync...", "Starting native LTC wallet sync...",
		"Sync fully cancelled.", "Fetch headers completed.", "Step 2 of 3 - discovering used addresses.",
		"Address discovery complete.", "Step 3 of 3 - Scanning block headers.",
		"Discovering used accounts", "Updating DB with discovered addresses...", "Finished address discovery",
		"Loading active addresses and unspent outputs...", "Registered for transaction notifications for all relevant outputs",
		"Rescan complete", "Rescan canceled.", "Done catching up block hashes", "Block manager shutting down",
		"Running account mixer", "Consensus agenda sync: stopped", "Consensus Agenda sync: started",
		"Consensus Agenda sync: update complete", "Politeia sync: no new proposals found",
		"Order Scheduler: started", "Order Scheduler: stopped", "Order Scheduler: exited",
		"Order Scheduler: creating order", "Order Scheduler: getting exchange rate info",
		"fetching from other exchanges":
		return template
	}
	// Each argument-bearing event is scoped to its actual subsystem. Unknown
	// formats, argument types and arities never fall back to source locations.
	switch tag {
	case "EXT":
		return rateLogMessage(template, args)
	case "DLWL":
		if template == "Loaded %d wallets" && len(args) == 1 {
			if count, ok := logCount(args[0]); ok {
				return fmt.Sprintf("Loaded %d wallets", count)
			}
		}
	case "DCR":
		if msg := decredLogMessage(template, args); msg != "" {
			return msg
		}
	case "BTC", "LTC":
		if msg := spvLogMessage(template, args); msg != "" {
			return msg
		}
	}
	return diagnosticMessages[template]
}

// Only concrete built-in integer types used by the reviewed call sites.
// In particular, a named integer type can carry a String or Format method.
func logCount(v any) (uint64, bool) {
	var n uint64
	switch x := v.(type) {
	case int:
		n = uint64(x)
	case int32:
		n = uint64(x)
	case uint32:
		n = uint64(x)
	default:
		return 0, false
	}
	return n, n <= math.MaxInt32
}

func logRange(first, last any) (uint64, uint64, bool) {
	a, ok := logCount(first)
	b, valid := logCount(last)
	return a, b, ok && valid
}

func rateLogMessage(template string, args []any) string {
	source := func(v any) string {
		name, _ := v.(string)
		switch name {
		case values.BinanceExchange, values.BinanceUSExchange, values.Coinpaprika, values.Messari, values.KucoinExchange:
			return name
		}
		return ""
	}
	switch template {
	case "fetching %s rate from %v":
		if len(args) == 2 {
			// Convert the specific Market type directly. Never invoke its String method.
			market, _ := args[0].(values.Market)
			if s, ok := args[0].(string); ok {
				market = values.Market(s)
			}
			switch market {
			case values.BTCUSDTMarket, values.DCRUSDTMarket, values.LTCUSDTMarket, values.DCRBTCMarket, values.LTCBTCMarket:
				if src := source(args[1]); src != "" {
					return "fetching " + string(market) + " rate from " + src
				}
			}
		}
		return "Fetching exchange rate"
	case "%s is chosen":
		if len(args) == 1 {
			if src := source(args[0]); src != "" {
				return src + " is chosen"
			}
		}
	case "%s: %s: %v":
		if len(args) == 3 {
			if msg, _ := args[1].(string); msg == "Error fetching ticker" {
				if src := source(args[0]); src != "" {
					return src + ": Error fetching ticker"
				}
				return "Error fetching ticker"
			}
		}
	}
	return diagnosticMessages[template]
}

func decredLogMessage(template string, args []any) string {
	switch template {
	case "Connected to %d peer on %s.", "Connected to %d peers on %s.":
		if len(args) == 2 {
			n, ok := logCount(args[0])
			network, _ := args[1].(string)
			if ok {
				switch network {
				case "mainnet", "testnet3", "simnet", "regnet":
					if n == 1 {
						return "Connected to 1 peer on " + network + "."
					}
					return fmt.Sprintf("Connected to %d peers on %s.", n, network)
				}
			}
		}
		return "Peer count updated"
	case "Step 1 of 3 - fetching %d block headers.":
		if len(args) == 1 {
			if n, ok := logCount(args[0]); ok {
				return fmt.Sprintf("Step 1 of 3 - fetching %d block headers.", n)
			}
		}
		return "Step 1 of 3 - fetching block headers."
	case "Discovering used addresses for %d account(s)":
		if len(args) == 1 {
			if n, ok := logCount(args[0]); ok {
				return fmt.Sprintf("Discovering used addresses for %d account(s)", n)
			}
		}
		return "Discovering used addresses"
	case "Syncing %d%%, %s remaining, discovering used addresses.":
		if len(args) == 2 {
			if n, ok := logCount(args[0]); ok && n <= 100 {
				return fmt.Sprintf("Syncing %d%%, discovering used addresses.", n)
			}
		}
		return "Discovering used addresses"
	case "Syncing %d%%, %s remaining, scanning %d of %d block headers.":
		if len(args) == 4 {
			pct, ok := logCount(args[0])
			if height, total, valid := logRange(args[2], args[3]); ok && valid && pct <= 100 {
				return fmt.Sprintf("Syncing %d%%, scanning %d of %d block headers.", pct, height, total)
			}
		}
		return "Scanning block headers"
	case "Rescanning block range [%v, %v]...", "Fetched cfilters for blocks %v-%v":
		if len(args) == 2 {
			if start, end, ok := logRange(args[0], args[1]); ok {
				if template == "Rescanning block range [%v, %v]..." {
					return fmt.Sprintf("Rescanning block range [%d, %d]...", start, end)
				}
				return fmt.Sprintf("Fetched cfilters for blocks %d-%d", start, end)
			}
		}
	case "[%d] Indexing transactions start height: %d, end height: %d":
		// args[0] on all index events is a private wallet identifier.
		if len(args) == 3 {
			if start, end, ok := logRange(args[1], args[2]); ok {
				return fmt.Sprintf("Indexing transactions start height: %d, end height: %d", start, end)
			}
		}
		return "Indexing transactions"
	case "[%d] Transaction index finished at %d, %d transaction(s) indexed in total":
		if len(args) == 3 {
			if height, count, ok := logRange(args[1], args[2]); ok {
				return fmt.Sprintf("Transaction index finished at %d, %d transaction(s) indexed in total", height, count)
			}
		}
		return "Transaction index complete"
	case "[%d] Index saved for transactions in block %d":
		if len(args) == 2 {
			if height, ok := logCount(args[1]); ok {
				return fmt.Sprintf("Index saved for transactions in block %d", height)
			}
		}
	}
	return ""
}

func spvLogMessage(template string, args []any) string {
	switch template {
	case "Current sync progress update is on block %v, target sync block is %v":
		if len(args) == 2 {
			if height, target, ok := logRange(args[0], args[1]); ok {
				return fmt.Sprintf("Current sync progress update is on block %d, target sync block is %d", height, target)
			}
		}
		return "Sync progress updated"
	case "Catching up block hashes to height %d, this might take a while":
		if len(args) == 1 {
			if height, ok := logCount(args[0]); ok {
				return fmt.Sprintf("Catching up block hashes to height %d, this might take a while", height)
			}
		}
	case "Scanning %d blocks for recoverable addresses":
		if len(args) == 1 {
			if count, ok := logCount(args[0]); ok {
				return fmt.Sprintf("Scanning %d blocks for recoverable addresses", count)
			}
		}
	case "Recovered addresses from blocks %d-%d":
		if len(args) == 2 {
			if start, end, ok := logRange(args[0], args[1]); ok {
				return fmt.Sprintf("Recovered addresses from blocks %d-%d", start, end)
			}
		}
	case "Rescanned through block %v (height %d)":
		if len(args) == 2 {
			if height, ok := logCount(args[1]); ok {
				return fmt.Sprintf("Rescanned through block height %d", height)
			}
		}
	case "Started rescan from block %v (height %d) for %d %s":
		if len(args) == 4 {
			if height, ok := logCount(args[1]); ok {
				return fmt.Sprintf("Started rescan from block height %d", height)
			}
		}
	case "Finished rescan for %d %s (synced to block %s, height %d)":
		if len(args) == 4 {
			if height, ok := logCount(args[3]); ok {
				return fmt.Sprintf("Finished rescan at block height %d", height)
			}
		}
	case "Fetching block height=%d hash=%v", "Syncing to block height %d from peer %s":
		if len(args) == 2 {
			if height, ok := logCount(args[0]); ok {
				if template == "Fetching block height=%d hash=%v" {
					return fmt.Sprintf("Fetching block height=%d", height)
				}
				return fmt.Sprintf("Syncing to block height %d", height)
			}
		}
	case "Downloading headers for blocks %d to %d from peer %s":
		if len(args) == 3 {
			if start, end, ok := logRange(args[0], args[1]); ok {
				return fmt.Sprintf("Downloading headers for blocks %d to %d", start, end)
			}
		}
	}
	return ""
}
