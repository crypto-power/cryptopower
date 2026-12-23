# Building Cryptopower Wallet for mobile

On the `flutter` branch, open the repository root as the Flutter project.
The wallet uses the Go backend through a platform-specific native bridge.

Follow [Build and test](README.md#build-and-test) to install dependencies,
prepare the exchange configuration and build the bridge for your device.
Run the Flutter build from the same directory.

- For Android Studio, open `android/` for native development.
- For Xcode, open `ios/Runner.xcworkspace` after generating the Flutter settings and installing the pods.

See [Release configuration](README.md#release-configuration) for signing and upgrade checks.
