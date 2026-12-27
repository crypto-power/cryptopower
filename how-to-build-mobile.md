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
