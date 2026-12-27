#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

case "${1:-}" in
  android|ios|both) target=$1 ;;
  *) echo "Usage: sh tool/codemagic_prebuild.sh android|ios|both" >&2; exit 2 ;;
esac

: "${CM_ENV:?Missing Codemagic environment file}"
: "${PROJECT_BUILD_NUMBER:?Missing Codemagic project build number}"
BUILD_NAME=$(awk '/^version:/ {split($2, v, /[+]/); print v[1]; exit}' pubspec.yaml)
: "${BUILD_NAME:?Missing version in pubspec.yaml}"
printf 'BUILD_NAME=%s\nBUILD_NUMBER=%s\n' "$BUILD_NAME" "$PROJECT_BUILD_NUMBER" >> "$CM_ENV"
echo "Resolved version: $BUILD_NAME+$PROJECT_BUILD_NUMBER"

if [ "$target" != ios ]; then
  printf '\nflutter.minSdkVersion=%s\nflutter.targetSdkVersion=%s\nflutter.compileSdkVersion=%s\n' \
    "${minSdkVersion:-}" "${targetSdkVersion:-}" "${compileSdkVersion:-}" >> android/local.properties
fi

python3 tool/configure_exchanges.py

flutter pub get
if [ "$target" != ios ]; then
  bash tool/build_bridge.sh android
fi
if [ "$target" != android ]; then
  # Use Flutter's --build-number in the CI checkout only.
  /usr/bin/plutil -replace CFBundleVersion -string '$(FLUTTER_BUILD_NUMBER)' ios/Runner/Info.plist
  bash tool/build_bridge.sh ios ios
  (cd ios && pod install)
fi
