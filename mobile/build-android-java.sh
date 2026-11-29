#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
sdk=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}
if [ -z "$sdk" ]; then
    echo "Set ANDROID_SDK_ROOT or ANDROID_HOME to your Android SDK." >&2
    exit 1
fi

android_jar=
latest=33
for platform in "$sdk"/platforms/android-*; do
    api=${platform##*-}
    case "$api" in *[!0-9]*|'') continue ;; esac
    if [ "$api" -gt "$latest" ] && [ -f "$platform/android.jar" ]; then
        latest=$api
        android_jar=$platform/android.jar
    fi
done
if [ -z "$android_jar" ]; then
    echo "Install Android SDK Platform 34 or newer." >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes"
javac --release 8 -classpath "$android_jar" -d "$work/classes" \
    "$root/device/device_android.java" "$root/device/WalletSyncService.java"
jar cf "$root/device/device_android.jar" -C "$work/classes" .
