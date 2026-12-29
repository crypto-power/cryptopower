# Dreacot Wallet (formerly Cryptopower)

The regular entry point uses the Go AssetsManager in this repository. Android
and iOS call the same versioned JSON service through gomobile and a serial
platform channel. Desktop uses a local child process over stdin and stdout.
Never log bridge payloads. They may include passphrases, seeds or addresses.
Use the [isolated preview](GIO_PARITY.md) for screenshots.

## Mobile updates

With **Check for Update API** enabled and privacy mode off, the wallet
checks Google Play or the App Store when opening the wallet and returning
to the overview from the background. **Update Now** opens the store update
flow. **Later** postpones reminders for three hours. **Skip** hides that
release. Use **Check latest release** in Settings to check again manually.
An unavailable store never blocks wallet access.

Shorebird builds can also show a reminder to reopen the app when a patch
has already downloaded. The reminder reads local patch information.
Shorebird's existing automatic downloads are configured separately.

## Mobile wallet passcode

New and restored spending wallets use one six-digit wallet passcode on
this device. Enter it twice on first setup. In **Settings → General**, you can
change the passcode or enable Face ID, Touch ID or Android biometrics when
available. The switch requires an enrolled biometric supported by the device.
Transaction alerts are optional. The startup password and DCRDEX credentials remain separate.
Existing wallets accept **Use wallet password**. In a BTC, LTC or DCR
wallet's settings, **Switch to wallet passcode** changes that member only.
Existing EVM vaults retain their original password.

Keep your recovery phrase offline. Removing the device passcode or losing
the installation can require a full restore. The wallet passcode alone
cannot recover a wallet on another device.

Both platforms delay retries after five failed attempts, increasing the delay
up to an hour. Changing the passcode preserves the wallet credential.
On iOS the device-only Keychain record requires a device passcode.
On Android, set a screen lock before setup. A Keystore HMAC key and the
six digits protect a random wallet credential. Optional biometric unlock
uses a separate Keystore key and Android's strong biometric prompt for each
operation. If enrollment changes, use the wallet passcode and turn biometric
unlock off and on again.

## Multi-asset wallets

With existing wallets, open **Wallets → Manage assets**. Choose the networks
and tokens for your new profile, then back up its 24 words. Selecting a token
includes its fee network. Existing standalone wallets retain their own backups.
Use **Restore multi-asset wallet** in the picker to restore selected assets.

On a fresh install, choose **Add wallet → Create multi-asset wallet**, select a first native
asset and save the 24 English BIP39 words offline. Verify them once, then
choose the other assets. **Add assets to a profile** uses a verified
member's spending password. It never asks for another phrase. If setup
stops partway through, check Wallets and add the remaining assets there.

Each profile has its own recovery phrase. Each BTC, LTC, DCR and EVM wallet
keeps an encrypted copy so a member can be removed independently. Changing
one wallet's password only changes that wallet. A compromised phrase or
decrypted copy exposes **every asset in the profile**. Keep separate
phrases for production and test networks.

Leaving the app clears unfinished recovery input, including words entered
before the password step. Backup verification must finish saving before
the app treats the wallet as backed up.

Native wallets use a fresh 16-byte random salt for each encrypted phrase
record. Older records upgrade when you successfully read or verify the
phrase or change the spending password. A failed upgrade leaves the old
record available for retry. **Older builds cannot read upgraded records.**
Keep your offline phrase before changing versions.

An unreadable EVM account is marked unavailable. Other accounts remain
accessible. The app reserves the damaged file, but cannot check its address
for duplicates. Avoid restoring that account twice.

The full restore on a fresh install recreates BTC, LTC, DCR and supported EVM
accounts. Mainnet first-address paths are `m/84'/0'/0'/0/0`,
`m/84'/2'/0'/0/0`, `m/44'/42'/0'/0/0` and `m/44'/60'/0'/0/0`,
respectively. Native discovery runs during sync. EVM discovery asks the
configured providers for balances, built-in tokens and recent activity.
Open a network for older pages. Reimport custom token contracts manually.
Privacy mode suppresses automatic discovery. If offline, start sync or
refresh the network after reconnecting.

Use standalone restore for previously independent wallets, especially
Litecoin wallets using coin type 0. Creating a profile leaves their keys
and funds in place. Moving funds requires a separate, user-approved
transaction. Removing the last native member leaves an enabled EVM vault
accessible in the network wallet list.

## Build and test

Run Flutter commands at the repository root. The Go module lives in
`backend/`. The commands below use `go -C backend` to run Go from there.

Use the Go version in backend/go.mod, Flutter, and the target platform toolchain.
From the repository root, prepare a development checkout and run the wallet tests.

```sh
flutter pub get
test -f backend/libwallet/instantswap/instant.json || cp backend/libwallet/instantswap/instant_example.json backend/libwallet/instantswap/instant.json
bash tool/build_bridge.sh desktop
export CRYPTOPOWER_GO_BRIDGE="$PWD/build/tools/cryptopower-flutter-bridge"
go -C backend test ./flutterbridge ./libwallet/instantswap
flutter analyze
flutter test
```

The environment variable enables the disposable testnet wallet integration
test. The installed app looks for the helper beside the executable. The
example config provides no production credentials. Go embeds the config at
build time. Never commit it or distribute a build containing private secrets.

Rebuild the native binding after changing Go. Use a clean application sandbox
for testing. The regular app defaults to mainnet. Set the Dart define explicitly
for testnet. Android needs the SDK and NDK. iOS needs Xcode and iOS 15 or newer.

```sh
bash tool/build_bridge.sh android
flutter build apk --debug --dart-define=CRYPTOPOWER_NETWORK=testnet

bash tool/build_bridge.sh ios
flutter build ios --debug --no-codesign --dart-define=CRYPTOPOWER_NETWORK=testnet

bash tool/build_desktop.sh --dart-define=CRYPTOPOWER_NETWORK=testnet
```

For shorter local builds pass android/arm64 or ios/arm64 as the second argument
to build_bridge.sh and use a matching device. The desktop script creates a
local debug package for Linux or macOS. On Windows use PowerShell to run
`./tool/build_windows.ps1` for debug or `./tool/build_windows.ps1 -Release`
for an optimized build. Launch `Cryptopower.exe` in
`build/windows/x64/runner/Release` (or `Debug`). Keep the DLLs and the
`data` and `backend` folders beside it. The app starts the Go bridge automatically.
Use `./tool/build_android.ps1` for Android. Release distribution requires signing,
verification of identifiers and data paths, and migration tests on existing
installations. Never open a desktop wallet directory in two apps at once.

### Build locally for Apple Silicon and Intel Macs

One command on a Mac builds **both** testnet apps. You need Xcode with the
macOS SDK, Flutter with macOS desktop support, CocoaPods and the Go version
listed in `backend/go.mod`. Open Xcode once to finish setup. Run
`flutter doctor -v` to check the macOS toolchain.

From the repository root, run

```sh
bash tool/build_macos.sh
```

The script installs Flutter dependencies, builds the Flutter app and bundles
a matching Go wallet backend for each processor. It uses the example exchange
configuration only if `backend/libwallet/instantswap/instant.json` is missing.
The example contains placeholder API keys.

Open `build/macos/local/` in Finder and extract the ZIP for your Mac.

| Mac | Testnet package |
| --- | --- |
| Apple Silicon (ARM64) | `dreacot-wallet-macos-arm64-testnet.zip` |
| Intel (AMD64 / x86_64) | `dreacot-wallet-macos-amd64-testnet.zip` |

Launch **Dreacot Wallet.app** from the extracted ZIP. The intermediate Flutter
app in `Products/Release` lacks the Go backend. Both ZIPs contain an app with
the same name, so extract them into separate folders if testing both. Quit
one copy before opening the other. Running the Intel copy on Apple Silicon
requires Rosetta.

These builds use local ad-hoc signatures and require no Apple developer
account. They are for local testing only and are not notarized.

## Connected operations

- Startup protection, wallet creation, recovery, watch-only imports, accounts,
  receive addresses, balances, transactions, message signing and seed backup.
- Sync progress, peers, rescan, auto-sync and per-API privacy preferences.
  On Android, allow notifications to see **Wallet sync** during an active
  sync or rescan. This channel is independent of transaction alerts. Press
  Home to leave a sync running and tap the notification to return. Progress
  covers all syncing wallets and clears when the last one finishes or stops.
  Removing the app from Recents or reaching an Android service timeout can
  end background updates. Reopen the app to resume.
- Sending with optional extra destinations or selected spendable outputs.
  Send Max requires one destination and automatic input selection. Review
  expires after five minutes. A new draft invalidates the previous one.
  BTC and LTC accept a per-draft rate in Sat/kvB and Lit/kvB respectively.
  Leave it blank for the wallet default. Review shows the estimated virtual
  size and the actual fee of the prepared transaction.
- CSV export saves the complete history for the selected wallet or all open
  wallets. The confirmation explains that search, date and type filters
  do not restrict the export. Times are UTC. Keep saved files private.
- Foreground transaction alerts include secondary wallets. While the wallet
  is running in the background, Android and iOS can display a generic local
  notification with permission. There is no remote push service.
- Application and wallet logs show timestamped events in file order. Scroll
  up to read older entries and return to the bottom to follow new entries.
  Copy includes all retained entries up to the displayed end of the log.
  Wallets of the same asset share a log. Each network stores separate files.
  The oldest file rolls off after four 256 KiB segments. There is no time
  limit. Temporary storage failures can show a recent session-only buffer.
  Only reviewed messages and selected fields are recorded. Raw arguments,
  unrecognized messages and legacy plaintext files are excluded.
- Decred staking, VSP discovery, ticket purchases, automatic buyer, mixer
  accounts, proposals, agenda choices and treasury voting.
- Instant exchange quotes require mainnet, provider configuration and API
  permission. Creating an order does not fund it. Check the provider and
  deadline before a separate send. An opt-in foreground schedule creates up to three orders at 1, 6 or 24
  hour intervals. Each repeat requires provider confirmation of the previous
  completion and a new quote with identical accounts, amounts, provider and
  addresses, with no decrease in estimated output. An estimate is not a
  guaranteed fill. Leaving the screen or backgrounding the app ends the
  schedule. It never stores a spending password or transfers funds.
- DCRDEX supports public view-only books, explicit account discovery,
  wallet linking, bonds, optional capped renewals, maximum order sizes,
  limit and market orders, cancellation and settlement history. The active
  market reads a persistent Go feed once per second. Quote volume requires
  24 hours of completed server candles. Trading is unavailable on iOS.

## Isolated payments and public market data

After preparing the development checkout, run these commands at the repository
root with the Go toolchain. The local nodes use the module versions in backend/go.mod.

```sh
nodes=$(mktemp -d)
for coin in github.com/btcsuite/btcd github.com/ltcsuite/ltcd; do
  src=$(go -C backend list -m -f '{{.Dir}}' "$coin")
  (cd "$src" && GOWORK=off go build -mod=readonly -o "$nodes/${coin##*/}" .) || exit 1
done
CP_SIMNET_BTCD="$nodes/btcd" CP_SIMNET_LTCD="$nodes/ltcd" go -C backend test -count=1 -tags=simnet -run 'TestFunded|TestLocalDEXMatch' -v ./flutterbridge
```

The payment tests mine disposable simnet coins, spend two outputs and check
the reviewed fee, transaction, confirmed change and notification counts.
The matching test exercises DCRDEX locally without settlement.

For a funded Decred mix, install the FLINT, MPFR and GMP development
libraries so that cgo can build csppsolver. Run the following from the
repository root. The four temporary wallets connect only to the local
simnet node. Allow two ten-minute epoch boundaries plus signing time.

```sh
nodes=$(mktemp -d)
GOBIN="$nodes" go -C backend install github.com/decred/dcrd@v1.10.9
go -C backend build -o "$nodes/csppsolver" decred.org/cspp/v2/cmd/csppsolver
PATH="$nodes:$PATH" CP_SIMNET_DCRD="$nodes/dcrd" go -C backend test -timeout 30m -count=1 -tags=simnet -run '^TestFundedDecredSimnet$' -v ./flutterbridge
```

The test funds four unmixed accounts, checks mixer visibility on Overview,
mines the joint transaction and verifies automatic shutdown. It spends
a mixed output to the mining wallet and compares the confirmed payment
and fee with the review and transaction history.

Run the staking test separately with the same node and solver. A private
voting wallet keeps the chain advancing. A local HTTP server signs VSP
responses with a temporary key. The four app wallets buy tickets with a
mixed split, then check the staking summary before and after maturity.

```sh
PATH="$nodes:$PATH" CP_SIMNET_DCRD="$nodes/dcrd" go -C backend test -timeout 30m -count=1 -tags=simnet -run '^TestFundedStakingSimnet$' -v ./flutterbridge
```

For funded trading tests, put both `btcd` and `dcrd` from the commands
above in the same directory. These tests use fresh private chains and
temporary wallets. They can run without a mixing solver.

```sh
CP_SIMNET_DCRD="$nodes/dcrd" CP_SIMNET_BTCD="$nodes/btcd" go -C backend test -count=1 -tags=simnet -run '^TestFunded(DEX|Exchange)Simnet$' -v ./flutterbridge
```

- The DCRDEX test takes a local order book match, funds both swap contracts
  and confirms both redemptions. The harness acts for the two traders and
  uses the mined BTC redemption to complete the DCR leg.
- The centralized exchange test uses a simulated provider for the quote
  and order status. It confirms the wallet's DCR payment before paying BTC
  to the destination wallet, then reopens the database and checks Flutter
  order history. Public exchange orders remain disabled on Simnet.

To check external services, run the opt-in tests below. They use temporary
app data and contact public services for Mainnet proposals, BTC Testnet fees,
Testnet voting providers, exchange rates and release metadata. They do not
spend funds or cast votes.

```sh
CP_CHECK_PUBLIC=1 go -C backend test -count=1 -run '^TestPublic(Services|Proposals)$' -v ./flutterbridge
```

Market Overview uses the source selected in **Fetch Exchange Rate**.
**None** disables price requests. **Exchange API** controls instant swaps
separately. On Testnet, **Browse Mainnet proposals** saves public summaries
locally, separate from the voting database. Overview shows the three latest
summaries, marked read-only, while the Governance API is enabled and privacy
mode is off. Refresh the list in Governance. Opening Overview does not
contact Politeia. Local consensus choices remain available offline.

To check the public book, use the following opt-in test with `testnet` or
`mainnet`. It opens a temporary view-only connection with no linked wallets,
bond, account registration or order submission. It needs a reachable server.

```sh
CP_PUBLIC_DEX=mainnet go -C backend test -count=1 -tags=integration -run '^TestPublicDEX$' -v ./flutterbridge
```

## Release checks

Exercise recovery and restart on disposable devices before testing with funds.
With a synced testnet wallet verify the reviewed outputs, fees, change, tx hash
and resulting balance. Test rejected passwords, offline retries and app
suspension. Test staking, votes, mixing and DEX on compatible test services.
Use a provider sandbox to validate exchange orders. Never retry an ambiguous
submission until its outcome has been reconciled. Automated tests do not
establish live provider availability or authorize spending.

## Device and migration tests

Run the following with a **fresh disposable device** and its matching native
binding. This test creates three testnet wallets and starts public SPV sync.
It checks their IDs and receive addresses after closing and reopening the
manager with startup protection. It leaves the test wallets in the sandbox.
Delete the disposable device after testing. Never run this against real data.

```sh
flutter run -d "$DEVICE_ID" -t tool/device_check.dart --debug --dart-define=EMPTY_DEVICE_TEST=true
```

Look for `CPQA PASS` in the Flutter log. This confirms the lifecycle checks.
Peer counts are snapshots. Wait for chain synchronization and verify a funded
round trip separately. The widget tests exercise pause and resume, retry
preferences, rate updates, timer limits and cancellation with test doubles.

`go -C backend test ./flutterbridge -run TestGioWalletUpgrade` creates testnet wallets
using the same AssetsManager entry point as Gio, shuts down, copies the data
into both desktop layouts and checks protected reopen through the bridge.
This covers the database contract. A signed in-place upgrade over a shipping
mobile binary is a separate test. Preserve the original app identifier, team,
signer and data directory. Check balances, accounts, history, current receive
addresses and sync state before and after on a disposable installation.

## Release configuration

For Android releases in the Codemagic Flutter workflow editor, enable
**Distribution → Android code signing** and configure the existing upload
keystore, alias and both passwords. Gradle reads `CM_KEYSTORE_PATH`,
`CM_KEYSTORE_PASSWORD`, `CM_KEY_ALIAS` and `CM_KEY_PASSWORD` as one set.

Local Android releases use `CP_KEYSTORE` (absolute path), `CP_STORE_PASSWORD`,
`CP_KEY_ALIAS` and `CP_KEY_PASSWORD`. If any Codemagic signing value is
supplied, the complete Codemagic set is required. Verify the signing
certificate against the registered upload key. Debug builds retain the
separate application ID suffix.

Run Flutter commands from the repository root and open
`ios/Runner.xcworkspace` in Xcode. All wallet
iOS configurations default to `com.dreacotdigital.cryptopower`. For a
separate test installation, override `CP_RELEASE_BUNDLE_ID` in the ignored
`ios/Flutter/Signing.xcconfig`. This applies to all
configurations, so remove the override before archiving for distribution.
Before submission verify both
the entitlements and the identifier on the signed archive. Test a clean
install and an upgrade, plus interruption during sync, app resume, offline
startup, recovery after network loss and an interrupted provider request.

### Verify candidate upgrades before installation

Run these read-only checks on two signed builds of the same app. The first
argument is the existing build and the second is the proposed update. For
Android, put the Android SDK build-tools directory on PATH. Use the installed
base APK and a candidate signed with the delivery certificate. When Google
Play manages signing, an upload-key APK may have a different certificate.
Use an internal Play track for final verification. For iOS, run on macOS with
the signed .app bundles from both archives.

```sh
python3 tool/check_upgrade.py previous.apk candidate.apk
python3 tool/check_upgrade.py previous.app candidate.app
```

The checks compare package or bundle IDs and version ordering. They also
compare exact APK signer certificates or the signed iOS application identifier.
They cannot verify store eligibility, signer rotation, the selected network,
data retention or wallet recovery. Confirm those separately on a disposable
installation. Never use the debug Testnet build to replace a shipping wallet.

## Experimental Bitcoin mixer on Simnet

Use disposable wallets in a separate checkout. Normal builds keep the
standard Bitcoin dependencies. Experimental builds pin the developer's
[btcwallet fork](https://github.com/itswisdomagain/btcwallet/tree/4f2cc01d05c1e9f0b65dfb2ae9abe66f7c7fb1a9)
and matching btcd and Neutrino forks. The preparation script adapts the
changed loader and chain client signatures in a temporary copy of DCRDEX.
It leaves the shared module cache and project module files unchanged.

Run from the repository root after initial setup. Building csppsolver needs
the same native libraries as the Decred mixer test. Allow two ten-minute
epoch boundaries and signing time for the joint transaction.

```sh
lab=$(mktemp -d)
python3 tool/btc_mixing.py "$lab"
go -C backend build -modfile="$lab/mix.mod" -o "$lab/btcd" github.com/btcsuite/btcd
go -C backend build -o "$lab/csppsolver" decred.org/cspp/v2/cmd/csppsolver
PATH="$lab:$PATH" CP_MIX_BTCD="$lab/btcd" go -C backend test -modfile="$lab/mix.mod" \
  -tags=btcmixing,simnet -timeout=30m -count=1 -run '^TestBitcoinMix(Cancel)?Simnet$' -v ./flutterbridge
GOFLAGS="-modfile=$lab/mix.mod -tags=btcmixing" bash tool/build_bridge.sh desktop
```

The tests launch their own local node. One test stops a pending round and
checks wallet locking. The other funds two wallets, mines a joint spend and
checks both mixed balances. These tests establish interoperability only.

To try the screen, launch Flutter with `--dart-define=CRYPTOPOWER_NETWORK=simulation`
and the experimental desktop bridge. Connect the BTC wallet to a separate
mixing-enabled Simnet node. Choose **Bitcoin mixer** and set up dedicated
legacy accounts. Fund the displayed address and wait for two confirmations.
A matching peer and at least one solver are required. Keep the app open.
The worker requests a rate on each block and uses 1 sat/vB for this local
chain. Change below a usable denomination can raise the actual fee.

The wallet stays unlocked while the worker runs. Stop cancels the pending
request and locks the wallet. It cannot reverse a signed or broadcast
transaction. The fork only mixes legacy P2PKH outputs. Regular Send uses
SegWit accounts and cannot spend these experimental outputs. Public networks
and watch-only wallets have no mixer. Rebuild the regular bridge before
returning to a normal wallet.

## Solana and TRON profiles

Choose **Wallets → Manage assets** to enable Solana or TRON. A new profile
created through this picker has its own encrypted backup. It can start with
either network alone. Earlier profiles use a verified native member for
access, so keep at least one BTC, LTC or DCR member for those profiles.
Open a network to receive, refresh balances or send.

| Network | First account | Assets |
| --- | --- | --- |
| Solana | `m/44'/501'/0'/0'` | SOL and USDT (SPL) |
| TRON | `m/44'/195'/0'/0/0` | TRX and USDT (TRC-20) |

Testnet uses [Solana Devnet](https://faucet.solana.com/) and [TRON Nile](https://nileex.io/join/getJoinPage).
Use a separate test phrase. Both test tokens use six decimals and have no monetary value.

- [Tidepool test USDT](https://www.usetidepool.tech/docs/guides/faucet) uses SPL mint `H9ERDhrU8KDeXkMna2Lw6hYJT3LSyhvypiktDc6zmoeJ`. Request a Solana chain drip to the public wallet address.
- The Nile faucet provides TRX and TRC-20 test USDT at `TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf`.

Mainnet tokens use the [Tether registry](https://tether.to/en/supported-protocols/).
Solana uses the associated USDT account. Enter the recipient's wallet
address. If the associated account is missing, the sender pays its rent.
TRON USDT transfers allow up to 40 TRX for energy plus bandwidth fees.
An inactive TRON address may need a TRX transfer for activation.

Balance refresh and review use the selected Solana RPC or TronGrid.
Privacy mode disables network calls. Review expires after 45 seconds.
Signing is local. Save the returned transaction ID and verify settlement
in a block explorer before retrying an uncertain submission. Refresh history to update cached transactions.

Run `go -C backend test ./libwallet/assets/chains ./flutterbridge` for offline transfer
fixtures and profile tests. Set `CP_CHAIN_READS=testnet` for read-only Devnet and Nile probes or `CP_CHAIN_READS=1` for mainnet probes with public fixtures.

## Ethereum, BNB Smart Chain and other EVM wallets

The regular app defaults to `--dart-define=CRYPTOPOWER_NETWORK=mainnet`.
**Mainnet sends move real funds.** Mainnet creation and restore require
explicit confirmation. Review the chain, recipient, amount, contract and
fee before confirming each send or replacement and entering your spending
password. Use a dedicated test phrase with `CRYPTOPOWER_NETWORK=testnet`
for public testnets or `CRYPTOPOWER_NETWORK=simulation` for local nodes.
Keep mainnet phrases out of test builds.

Open **Wallets** or the welcome screen and choose a network directly.
After backup verification each listed token also has its own entry.

Each profile has one independent encrypted account. A new account generates
24 English BIP39 words and requires backup verification before use. Restore
uses the first address at `m/44'/60'/0'/0/0` with no additional BIP39
passphrase. The spending password encrypts the phrase locally. The same
address is used across EVM networks within the profile. Funds remain on
their original chain. This account is separate from BTC, DCR and LTC.

| Network | Chain ID | Assets | Actions |
| --- | ---: | --- | --- |
| Ethereum | 1 | ETH, USDC, USDT | Receive and send |
| BNB Smart Chain | 56 | BNB | Receive and send |
| Polygon | 137 | POL, USDC | Receive and send |
| Avalanche C-Chain | 43114 | AVAX, USDC, USDT | Receive and send |
| Base | 8453 | ETH, USDC | Receive and send |
| Arbitrum One | 42161 | ETH, USDC | Receive and send |
| OP Mainnet | 10 | ETH, USDC | Receive and send |
| Unichain | 130 | ETH, USDC | Receive and send |
| World Chain | 480 | ETH, USDC | Receive and send |
| Ethereum Sepolia | 11155111 | ETH, USDC, test USDT | Receive and send |
| BNB Smart Chain Testnet | 97 | tBNB | Receive and send |
| Polygon Amoy | 80002 | POL, USDC | Receive and send |
| Avalanche Fuji | 43113 | AVAX, USDC | Receive and send |
| Base Sepolia | 84532 | ETH, USDC | Receive and send |
| Arbitrum Sepolia | 421614 | ETH, USDC | Receive and send |
| OP Sepolia | 11155420 | ETH, USDC | Receive and send |
| Unichain Sepolia | 1301 | ETH, USDC | Receive and send |
| World Chain Sepolia | 4801 | ETH, USDC | Receive and send |

USDC uses [Circle's contract list](https://developers.circle.com/stablecoins/usdc-contract-addresses).
Mainnet USDT contracts are listed by [Tether](https://tether.to/en/supported-protocols/).
Sepolia USDT is the six-decimal [Aave Sepolia test asset](https://github.com/bgd-labs/aave-address-book/blob/main/src/AaveV3Sepolia.sol).
Use **Add token** to check an ERC-20 contract on the selected chain.
Compare the contract address independently before confirming. A symbol alone
cannot establish authenticity. The wallet checks for bytecode, a short
ASCII symbol, 0–77 decimals and a readable balance. Token sends also simulate
the transfer. Removing a token hides it locally and keeps saved history.
The wallet list shows the last balance requested for each chain and asset
during the current session. Sending clears those snapshots. The opt-in
Market Overview feed includes ETH, BNB, POL, AVAX, USDC and USDT when quoted
by a provider. These prices describe public assets, not the value of test funds.

Review a send at the provider's suggested gas price, 20% above it or 50%
above it. Arbitrum includes posting costs in the gas estimate. For OP Stack
networks, the wallet queries GasPriceOracle for the L1 upper bound
and operator fee, and asks for another review if those costs increase.
Rollup fees are estimates. **Speed up** replaces a pending legacy transfer
using the original nonce and destination, amount and call data. It requires
a fresh review and spending password. Once either transaction is mined the
other cannot be mined on the same chain. A node may reject replacements.

No RPC calls are needed to create or recover an account or display its QR code. Explicit
balance, receipt and transfer requests use the selected network's provider.
Network Privacy disables those requests. A review binds the chain, recipient,
amount, gas price, gas limit and nonce for three minutes. A transaction hash
may be returned even if the provider times out. Check its receipt before
retrying. Mined means included in a block, not finality.

### Transaction history

**Refresh history** queries only the selected chain and shares the account
address with the providers shown in the wallet. Network Privacy blocks these
requests. OP Mainnet, Unichain and World Chain, plus the Sepolia networks
for Ethereum, Base, Unichain, OP and World Chain, use Blockscout-compatible indexes
for transactions, internal transfers and ERC-20 logs. **Load older activity**
pages through each feed. Provider indexing can lag or omit events.

Other chains and local nodes scan 16 blocks per page using JSON-RPC. A
failed initial indexed request also falls back to this mode. The scan reads
direct transactions and searches block receipts for ERC-20 events, including
contracts you have not imported. **Inspect unlisted token** opens a contract
review. No token is added automatically. If the provider does not support
block receipts, the scan requests Transfer logs by account. If the node
requires a contract filter, the wallet searches only listed contracts and
displays this limitation. You can fetch up to ten older pages at once and stop after
the current page.
Internal calls are unavailable without a trace index. Use **Scan a specific
block** to jump to a known height, then page backward. A refresh starts at the
latest block. To find older activity after importing a token, rescan its range.
Gas fees shown from receipts may exclude extra rollup costs.

Local sends and previously loaded activity persist across restarts without
a 50-row cap. The cache is local to this installation and may contain stale
entries after a reorganization or a local node reset. Restore the
account, add its custom contracts again and refresh to rebuild history.

### Local verification

Use an Anvil executable and the example exchange configuration from the
build instructions. The integration test uses disposable wallets and
starts two temporary Anvil instances on loopback ports 8545 and 8546.
These simulate Ethereum-compatible transactions, including chain ID and
nonce checks. They do not reproduce BNB consensus. The basic token test verifies mined call data. Set
`CP_SOLCJS` to a solcjs executable (tested with 0.8.30) to also compile and
deploy TestToken.sol, import the contract and check balances and events for
both parties on each chain. The native transfer test also pauses mining,
replaces a pending transaction and verifies a single payment.

```sh
# From the repository root
export CP_ANVIL="$(command -v anvil)"
go -C backend test -count=1 ./libwallet/assets/evm ./flutterbridge
bash tool/build_bridge.sh desktop
CRYPTOPOWER_GO_BRIDGE="$PWD/build/tools/cryptopower-flutter-bridge" flutter test test/evm_wallet_test.dart
```

To check public RPCs separately, run
`CP_EVM_READS=1 go -C backend test -count=1 -run TestPublic ./libwallet/assets/evm`
from the repository root. It uses only public dummy addresses for balance and history checks.

For interactive local testing, run these two nodes in separate terminals.
The Android USB routes are only needed when testing on a phone.

```sh
anvil --silent --host 127.0.0.1 --port 8545 --chain-id 31337
anvil --silent --host 127.0.0.1 --port 8546 --chain-id 31338
adb reverse --no-rebind tcp:8545 tcp:8545
adb reverse --no-rebind tcp:8546 tcp:8546
```

Use an isolated development device. Local Anvil control methods are
unauthenticated. Remove the routes after testing with
`adb reverse --remove tcp:8545` and `adb reverse --remove tcp:8546`.
