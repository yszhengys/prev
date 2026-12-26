#!/bin/bash
set -euo pipefail
app="$PWD/build/mac/Prev Tabs.app"
mkdir -p packages
raw="$RUNNER_TEMP/reader-raw.dmg"
dest="$PWD/packages/Prev-Tabs-macOS-universal.dmg"
volume=$(mktemp -d)
hdiutil create -size 450m -fs HFS+ -volname 'Prev Tabs' "$raw"
hdiutil attach -nobrowse -mountpoint "$volume" "$raw"
trap 'hdiutil detach "$volume"' EXIT
ditto "$app" "$volume/Prev Tabs.app"
ln -s /Applications "$volume/Applications"
hdiutil detach "$volume"
trap - EXIT
hdiutil convert "$raw" -format UDZO -o "$dest"
hdiutil verify "$dest"
hdiutil attach -nobrowse -readonly -mountpoint "$volume" "$dest"
trap 'hdiutil detach "$volume"' EXIT
installed="$volume/Prev Tabs.app"
codesign --verify --deep --strict "$installed"
for path in 'Contents/MacOS/prev' 'Contents/Helpers/Prev Tools.app/Contents/MacOS/prev'; do
  lipo "$installed/$path" -verify_arch arm64 x86_64
  cmp "$app/$path" "$installed/$path"
  "$installed/$path" --version
done
shasum -a 256 "$dest"
echo 'PASS verified the universal disk image and both executables'
