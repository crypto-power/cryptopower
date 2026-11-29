# Cryptopower Flutter

This is the Flutter UI migration for Cryptopower. The Go wallet backend and
Flutter bridge live at the repository root; the legacy Gio desktop UI is not
part of this Flutter target. This early migration slice includes welcome,
wallet setup, recovery phrase backup, and a live wallet overview.

## Run and validate

Install Flutter and the platform-specific prerequisites, then run these commands
from this directory for the Flutter-only UI:

```shell
flutter pub get
flutter run
flutter analyze
flutter test
```

The desktop sidecar integration test is skipped unless `CRYPTOPOWER_GO_BRIDGE`
points to a built bridge executable.

Flutter platform build prerequisites are documented at
[docs.flutter.dev/platform-integration](https://docs.flutter.dev/platform-integration).

## Go wallet bridge

The Go API in `../flutterbridge` is shared by the Android binding and desktop
sidecar. It exposes JSON operations for status, opening and unlocking wallets,
account management, receive addresses, transactions, wallet settings,
creating, restoring, importing watch-only wallets, and explicit seed
retrieval. Seed values are returned only by the `getSeed` operation; never log
bridge request or response payloads.

On Windows, build the Flutter app and matching Go sidecar together:

```powershell
.\tool\build_windows.ps1
```

The bridge executable must remain next to the Flutter executable when packaging
the app. For Android, build the gomobile AAR and APK together:

```powershell
.\tool\build_android.ps1
```

The Android build uses the installed Android SDK and NDK. Accept the Android
SDK licenses with `flutter doctor --android-licenses` when prompted by Flutter.

## Migration approach

1. Keep the Go wallet implementation authoritative; do not duplicate wallet,
   seed, signing, or synchronization logic in Dart.
2. Migrate the UI as tested end-to-end flows. The current slice covers
   onboarding, wallet setup and recovery, wallet overview, transactions,
   accounts, receive addresses, and basic wallet settings; transaction
   sending and broader settings are still outstanding.
3. Keep the Go-to-Flutter API narrow, versioned, and explicit about errors and
   lifecycle. Android uses a gomobile AAR and MethodChannel; desktop uses a
   JSON-lines Go sidecar over stdin/stdout.
4. Preserve existing wallet data, network selection, startup/unlock behavior,
   and recovery flows. Never expose seeds or private keys through logs or
   insecure storage.
5. Add widget and flow tests as each screen is migrated, and keep the Go app
   buildable until required Flutter flows have reached parity.

## Current status

- Flutter project targets Android, iOS, Windows, macOS, and Linux.
- Desktop windows enforce a 360 dp minimum width, matching the Go app.
- The welcome screen reads network and wallet status from the Go bridge.
- The wallet dashboard reuses the Go app's original asset backgrounds, logos,
  and action icons, and reports live wallet backup and synchronization state.
- Wallet synchronization can be toggled from the dashboard, and wallet
  overview data can be refreshed.
- Existing wallets can be reopened and unlocked from the welcome screen.
- The wallet overview reads balance, sync, and peer status from the Go bridge,
  and supports refreshing the view.
- Account balances, account creation, receive addresses with QR codes, and
  basic wallet settings are connected to the Go bridge.
- Transaction history is loaded from the Go bridge in bounded, newest-first
  pages and can be refreshed.
- Create, restore, and watch-only setup flows are connected to the bridge;
  widget tests cover their Flutter interactions.
- The Go bridge API and Windows sidecar are implemented. The Windows build and
  live sidecar integration were verified; Go protocol tests cover wallet
  lifecycle, persistence, and watch-only import.
- Android host-channel wiring exists, but gomobile AAR/APK builds are not yet
  verified. iOS, macOS, and Linux transports still need their own integrations.
- The wallet overview, transaction list, account list and receive screen are
  migrated. Sending, account details, wallet passphrase changes, and wallet
  deletion are also available in the Flutter slice.
- Release deployment must retain the existing app identifiers, signing, and
  data locations to preserve access to installed wallet data.
