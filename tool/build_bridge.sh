#!/usr/bin/env bash
# Run before flutter build. Pass an optional gomobile target for local testing.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD"
cd "$app/backend"
mkdir -p "$app/build/tools"
export PATH="$app/build/tools:$PATH"
if [[ ! -f libwallet/instantswap/instant.json ]]; then
  echo "Supply backend/libwallet/instantswap/instant.json (use instant_example.json for local testing)" >&2
  exit 1
fi
case "${1:-}" in
  android|ios) go build -o "$app/build/tools/gobind" golang.org/x/mobile/cmd/gobind ;;
  desktop) go build -o "$app/build/tools/cryptopower-flutter-bridge" ./cmd/cryptopower-flutter-bridge; exit ;;
  *) echo "Usage: $0 android|ios|desktop [target]" >&2; exit 2 ;;
esac
if [[ $1 == android ]]; then
  mkdir -p "$app/android/app/generated"
  go tool gomobile bind -target="${2:-android}" -androidapi 23 -o "$app/android/app/generated/cryptopower.aar" ./flutterbridge
else
  go tool gomobile bind -target="${2:-ios,iossimulator}" -iosversion=15.0 -o "$app/ios/Flutterbridge.xcframework" ./flutterbridge
fi
