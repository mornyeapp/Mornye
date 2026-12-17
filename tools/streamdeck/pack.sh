#!/bin/sh
# Stage the app icons alongside the plugin, keeping one source for each.
set -eu
cd "$(dirname "$0")/../.."
out="$PWD/build/streamdeck"
mkdir -p "$out"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
plugin=com.zarz.mornye.sdPlugin
cp -R "tools/streamdeck/$plugin" "$stage/"
icons=macos/Runner/Assets.xcassets/AppIcon.appiconset
cp "$icons/app_icon_256.png" "$stage/$plugin/icon.png"
cp "$icons/app_icon_512.png" "$stage/$plugin/icon@2x.png"
npx --yes @elgato/cli@1.10.7 pack "$stage/$plugin" --output "$out" --force
