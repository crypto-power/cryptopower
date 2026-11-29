# Building Cryptopower Wallet for Mobile

This readme assumes you have a working Android or iOS environment.

## 1. Building for Android

1.  Go and a JDK
2.  [Android SDK with NDK bundle](https://developer.android.com/tools)
3.  `ANDROID_SDK_ROOT` set to the SDK root directory

Proceed to the [gioui Android doc](https://gioui.org/doc/install/android) for more info regarding gogio and other dependencies you will be needing.

From the CryptoPower root, use the mobile build script to generate an APK. It adds the foreground sync service and its permissions to the Android manifest.

#### mainnet
`sh mobile/build.sh android .`

#### testnet
`sh mobile/build.sh android . --network=testnet`

there should now be a cryptopower.apk file in the cryptopower root directory. You can send this file to your android device and install it.

or to send it to your device automatically, execute the command below:

`adb install cryptopower.apk`

After editing the Android Java sources, regenerate `device/device_android.jar` with `sh mobile/build-android-java.sh`. This requires Android SDK Platform 34 or newer.

## 2. Building for iOS

1. Go
2. [Xcode](https://developer.apple.com/xcode/) with the iOS 26 SDK for Live Activity support

Proceed to the [gioui iOS doc](https://gioui.org/doc/install/ios) for more info regarding gogio and other dependencies you will be needing.

From the CryptoPower root, use the mobile build script to generate a simulator app. It adds the background sync task identifier before packaging.

#### mainnet
`sh mobile/build.sh ios -o cryptopower.app .`

#### testnet
`sh mobile/build.sh ios -o cryptopower.app . --network=testnet`

there should now be a cryptopower.app file in the cryptopower root directory. You can send this file to your iOS simulator.

or to send it to your simulator automatically, execute the command below:

`xcrun simctl install booted cryptopower.app`

## Checking background sync

Start a sync on a device, minimize CryptoPower, and check that progress advances. On Android, allow notifications when prompted and check the notification shade. On iOS 26 or newer, tap **Sync** in the app and check the system Live Activity. The progress display should end when sync finishes or is canceled.
