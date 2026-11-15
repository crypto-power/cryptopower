# Cryptopower Flutter

This is the Flutter UI migration for Cryptopower. The existing Go application
at the repository root remains the reference implementation and wallet backend.
The Flutter app is an early migration slice with welcome, create, restore, and
watch-only wallet setup flows.

## Run and validate

Install Flutter and the platform-specific prerequisites, then run these commands
from this directory for the Flutter-only UI:

```shell
flutter pub get
flutter run
flutter analyze
flutter test
```

Flutter platform build prerequisites are documented at
[docs.flutter.dev/platform-integration](https://docs.flutter.dev/platform-integration).

## Go wallet bridge

The Go API in `../flutterbridge` is shared by the Android binding and desktop
sidecar. It exposes JSON operations for status, opening wallets, creating,
restoring, and importing watch-only wallets, and explicit seed retrieval. Seed
values are returned only by the `getSeed` operation; never log bridge request
or response payloads.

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
2. Build the Flutter design system and navigation, then migrate screens as
   tested end-to-end flows. The first UI slice is the welcome screen and its
   add-wallet choices.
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
- The welcome screen reads network and wallet status from the Go bridge.
- Create, restore, and watch-only setup flows are connected to the bridge;
  widget tests cover their Flutter interactions.
- The Go bridge API and Windows sidecar are implemented. The Windows build and
  live sidecar integration were verified; Go protocol tests cover wallet
  lifecycle, persistence, and watch-only import.
- Android host-channel wiring exists, but gomobile AAR/APK builds are not yet
  verified. iOS, macOS, and Linux transports still need their own integrations.
- The wallet screen after setup is a placeholder; transaction, account,
  synchronization, unlock, and settings screens remain to be migrated.
- Release deployment must retain the existing app identifiers, signing, and
  data locations to preserve access to installed wallet data.
