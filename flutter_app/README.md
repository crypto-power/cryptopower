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
  deadline before a separate send. An opt-in foreground schedule creates up to three orders at 1, 6 or 24
  hour intervals. Each repeat requires provider confirmation of the previous
  completion and a new quote with identical accounts, amounts, provider and
  addresses, with no decrease in estimated output. An estimate is not a
  guaranteed fill. Leaving the screen or backgrounding the app ends the
  schedule. It never stores a spending password or transfers funds.
- DCRDEX setup, wallet registration, bonds, market books, limit and market orders and
  cancellation. Trading is unavailable on iOS.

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

`go test ./flutterbridge -run TestGioWalletUpgrade` creates testnet wallets
using the same AssetsManager entry point as Gio, shuts down, copies the data
into both desktop layouts and checks protected reopen through the bridge.
This covers the database contract. A signed in-place upgrade over a shipping
mobile binary is a separate test. Preserve the original app identifier, team,
signer and data directory. Check balances, accounts, history, current receive
addresses and sync state before and after on a disposable installation.

## Release configuration

Android release builds require CP_KEYSTORE (absolute path), CP_KEY_ALIAS,
CP_STORE_PASSWORD and CP_KEY_PASSWORD in the local build environment. Use
the registered upload key and verify the signing certificate against the
shipping app. Debug builds retain the separate application ID suffix.

For iOS release builds, supply CP_RELEASE_BUNDLE_ID and DEVELOPMENT_TEAM
in the ignored ios/Flutter/Signing.xcconfig or via Xcode build settings.
Use the original App Store identifier and matching provisioning profile.
The debug identifier is for local tests only. Before submission verify both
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
