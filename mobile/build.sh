#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
case "${1:-}" in
    android|ios) target=$1; shift ;;
    *) echo "Usage: $0 android|ios [gogio flags] . [app arguments]" >&2; exit 2 ;;
esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Gio's executable packager creates the manifest and Info.plist itself. Add
# the sync declarations before it compiles resources or signs the bundle.
gogio_source=$(go env GOMODCACHE)/gioui.org/cmd@v0.7.1
if [ ! -d "$gogio_source" ]; then
    (cd "$work" && go mod download gioui.org/cmd@v0.7.1)
fi
cp -R "$gogio_source" "$work/gio-cmd"
chmod -R u+w "$work/gio-cmd"
patch -d "$work/gio-cmd" -p1 < "$root/mobile/gogio-background-sync.patch"
# The pinned gogio release uses a go/packages version built for Go 1.22.
# This toolchain selection applies only to the packager build.
(cd "$work/gio-cmd" && GOWORK=off GOTOOLCHAIN=go1.22.8 go build -o "$work/gogio" ./gogio)

cd "$root"
"$work/gogio" -target "$target" "$@"
