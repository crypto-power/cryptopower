# Cryptopower Flutter

The regular entry point uses the Go AssetsManager in this repository. Android
and iOS call the same versioned JSON service through gomobile and a serial
platform channel. Desktop uses a local child process over stdin and stdout.
Never log bridge payloads. They may include passphrases, seeds or addresses.
Use the [isolated preview](GIO_PARITY.md) for screenshots.

## Build and test

Use the Go version in go.mod, Flutter, and the target platform toolchain.
From flutter_app, prepare a development checkout and run the wallet tests.

```sh
flutter pub get
test -f ../libwallet/instantswap/instant.json || cp ../libwallet/instantswap/instant_example.json ../libwallet/instantswap/instant.json
bash tool/build_bridge.sh desktop
export CRYPTOPOWER_GO_BRIDGE="$PWD/build/tools/cryptopower-flutter-bridge"
(cd .. && go test ./flutterbridge ./libwallet/instantswap)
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
local debug package for Linux or macOS. On Windows run tool/build_windows.ps1
or tool/build_android.ps1 in PowerShell. Release distribution requires signing,
verification of identifiers and data paths, and migration tests on existing
installations. Never open a desktop wallet directory in two apps at once.

## Connected operations

- Startup protection, wallet creation, recovery, watch-only imports, accounts,
  receive addresses, balances, transactions, message signing and seed backup.
- Sync progress, peers, rescan, auto-sync and per-API privacy preferences.
- Sending with optional extra destinations or selected spendable outputs.
  Send Max requires one destination and automatic input selection. Review
  expires after five minutes. A new draft invalidates the previous one.
- Decred staking, VSP discovery, ticket purchases, automatic buyer, mixer
  accounts, proposals, agenda choices and treasury voting.
- Instant exchange quotes require mainnet, provider configuration and API
  permission. Creating an order does not fund it. Check the provider and
  deadline before a separate send. No unattended exchange scheduler is enabled.
- DCRDEX setup, wallet registration, bonds, market books, limit orders and
  cancellation. Trading is unavailable on iOS.

## Release checks

Exercise recovery and restart on disposable devices before testing with funds.
With a synced testnet wallet verify the reviewed outputs, fees, change, tx hash
and resulting balance. Test rejected passwords, offline retries and app
suspension. Test staking, votes, mixing and DEX on compatible test services.
Use a provider sandbox to validate exchange orders. Never retry an ambiguous
submission until its outcome has been reconciled. Automated tests do not
establish live provider availability or authorize spending.
