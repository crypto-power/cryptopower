# Building Cryptopower Wallet for mobile

On the `flutter` branch, open the repository root as the Flutter project.
The wallet uses the Go backend through a platform-specific native bridge.

Follow [Build and test](README.md#build-and-test) to install dependencies,
prepare the exchange configuration and build the bridge for your device.
Run the Flutter build from the same directory.

- For Android Studio, open `android/` for native development.
- For Xcode, open `ios/Runner.xcworkspace` after generating the Flutter settings and installing the pods.

See [Release configuration](README.md#release-configuration) for signing and upgrade checks.

## Shorebird releases and patches

Use the Cryptopower app in Shorebird for mainnet releases. Android and iOS
share one app ID. Neither platform needs a `--flavor` argument. Keep testnet
builds on the regular Flutter workflow.

After configuring signing, run the pair of commands for your platform
from the repository root.

```sh
# Android
bash tool/build_bridge.sh android
shorebird release android

# iOS
bash tool/build_bridge.sh ios ios
shorebird release ios
```

Submit the resulting signed app bundle or IPA to the store. Only installs
built with Shorebird can receive patches. The default updater checks on
launch and applies downloaded patches on the next launch.

For a Dart-only fix, use the original release's native bridge, build flags
and exact version including the build number. Run the command for the
target platform, replacing `VERSION+BUILD` with that release's version.

```sh
shorebird patch android --release-version VERSION+BUILD
shorebird patch ios --release-version VERSION+BUILD
```

Ship changes to the Go backend, native plugins or platform code through a
new store release.

## Codemagic

Use the `flutter` branch in [Cryptopower settings](https://codemagic.io/app/65691ec8fbd9eb526bbfe5b0/settings).
Run `verify` manually to compile both testnet apps without distribution
credentials. The `prod` workflow runs on a pushed `release-vX.Y.Z` tag
matching the version in `pubspec.yaml`. Tag the tested Flutter commit.
A matching tag starts a real Google Play production release and App Store
review submission. Ordinary pushes and pull requests do not deploy.

The build number is the pubspec build suffix plus Codemagic's project build
number. Keep the suffix at least as high as the last manually shipped
build number. Use the resulting version and build number for Shorebird
patches. Both workflows use the example exchange settings without private
API credentials, matching the local checkout.

Use the existing `Codemagic` App Store Connect integration and save these
app-specific secrets in the `cryptopower` environment group.

- `CP_KEYSTORE_BASE64` holds the base64-encoded Android upload keystore.
  Set `CP_KEY_ALIAS`, `CP_STORE_PASSWORD` and `CP_KEY_PASSWORD` for that key.
- `CERTIFICATE_PRIVATE_KEY` holds the PEM private key used by the Codemagic
  CLI to fetch or create an Apple distribution certificate and profile.
- `GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS` holds the raw JSON for a service
  account with release access to the Cryptopower Play listing.
- `SHOREBIRD_TOKEN` authorizes CI releases for Cryptopower Wallet.

Restrict release tag creation to trusted maintainers. Verify the store
metadata, export compliance and signing identities before tagging.
