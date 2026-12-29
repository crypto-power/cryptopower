#!/usr/bin/env bash
# Build local testnet apps for Apple Silicon and Intel from one Flutter build.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $(uname -s) != Darwin ]]; then
  echo "Run this script on macOS with Xcode installed." >&2
  exit 1
fi
for tool in flutter go pod xcodebuild; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done
xcodebuild -version
flutter pub get
config=backend/libwallet/instantswap
if [[ ! -f "$config/instant.json" ]]; then
  cp -n "$config/instant_example.json" "$config/instant.json"
fi

flutter build macos --release --no-pub --dart-define=CRYPTOPOWER_NETWORK=testnet
source_app="build/macos/Build/Products/Release/Dreacot Wallet.app"
output="$PWD/build/macos/local"
mkdir -p "$output"
stage=$(mktemp -d "$output/.staging.XXXXXX")
trap 'rm -rf "$stage"' EXIT

for arch in arm64 amd64; do
  cpu=$arch
  if [[ $arch == amd64 ]]; then cpu=x86_64; fi
  echo "Packaging $arch ($cpu)"
  app="$stage/$arch/Dreacot Wallet.app"
  mkdir -p "$stage/$arch"
  ditto --arch "$cpu" "$source_app" "$app"
  helper="$app/Contents/MacOS/cryptopower-flutter-bridge"
  GOOS=darwin GOARCH="$arch" CGO_ENABLED=1 CC="clang -arch $cpu" \
    MACOSX_DEPLOYMENT_TARGET=12.0 go -C backend build -trimpath -ldflags="-s -w" \
    -o "$helper" ./cmd/cryptopower-flutter-bridge

  # Sign from the inside out. Hardened runtime needs a real team identity
  # for library validation, so use ordinary ad-hoc signing for local builds.
  sign=(codesign --force --sign - --timestamp=none)
  for framework in "$app"/Contents/Frameworks/*.framework; do
    "${sign[@]}" "$framework"
  done
  "${sign[@]}" --entitlements macos/Runner/Sidecar.entitlements "$helper"
  "${sign[@]}" --entitlements macos/Runner/Release.entitlements "$app"
  codesign --verify --deep --strict "$app"
  while IFS= read -r -d '' binary; do
    if [[ $(file -b "$binary") == Mach-O* && $(lipo -archs "$binary") != "$cpu" ]]; then
      echo "Expected only $cpu in $binary" >&2
      exit 1
    fi
  done < <(find "$app" -type f -print0)

  zip="dreacot-wallet-macos-$arch-testnet.zip"
  ditto -c -k --keepParent --sequesterRsrc "$app" "$stage/$zip"
  unzip -tq "$stage/$zip"
done

mv "$stage"/*.zip "$output/"
echo "Both testnet packages are ready in $output"
