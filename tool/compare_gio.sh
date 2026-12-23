#!/usr/bin/env bash
# Run from a checkout containing both the Gio and Flutter revisions.
set -euo pipefail
cd "$(dirname "$0")/.."
revision=8c4ca8b64d23d77a2503f7a79e72fe39442f87c2
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git archive "$revision" | tar -x -C "$tmp"
cp backend/tool/gio_reference/capture_test.go.txt "$tmp/ui/page/capture_test.go"
(
  cd "$tmp"
  cp libwallet/instantswap/instant_example.json libwallet/instantswap/instant.json
  mkdir refs
  go test -count=1 -run '^TestCapture$' ./ui/page
)
flutter test --no-pub --update-goldens tool/screens.dart
go -C backend run tool/gio_reference/compare.go "$tmp/refs" "$PWD/build/gio-screens" "$PWD/build/gio-comparison.html" "$@"
