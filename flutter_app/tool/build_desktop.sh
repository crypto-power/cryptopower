#!/usr/bin/env bash
# Local development packages only. Distributable builds need release signing.
set -euo pipefail
cd "$(dirname "$0")/.."
bash tool/build_bridge.sh desktop
helper=build/tools/cryptopower-flutter-bridge
case "$(uname -s)" in
  Linux)
    flutter build linux --debug "$@"
    case "$(uname -m)" in
      x86_64) arch=x64 ;;
      aarch64) arch=arm64 ;;
      *) echo 'Unsupported host architecture' >&2; exit 1 ;;
    esac
    install -m 755 "$helper" "build/linux/$arch/debug/bundle/"
    ;;
  Darwin)
    flutter build macos --debug "$@"
    app=build/macos/Build/Products/Debug/cryptopower_flutter.app
    target="$app/Contents/MacOS/cryptopower-flutter-bridge"
    install -m 755 "$helper" "$target"
    codesign --force --sign - --entitlements macos/Runner/Sidecar.entitlements "$target"
    codesign --force --sign - --entitlements macos/Runner/DebugProfile.entitlements "$app"
    codesign --verify --deep --strict "$app"
    ;;
  *) echo 'Use build_windows.ps1 for Windows.' >&2; exit 1 ;;
esac
