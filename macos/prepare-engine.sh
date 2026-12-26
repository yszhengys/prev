#!/bin/bash
# Reuse the universal prev build from our first Mac release. Developers
# may also point PREV_ENGINE at a local build of the same application.
set -euo pipefail
mkdir -p build/mac
target="$PWD/build/mac/Prev Tools.app"
test ! -e "$target" || { echo 'Use a fresh build/mac directory.' >&2; exit 1; }
if [[ -n "${PREV_ENGINE:-}" ]]; then
  ditto "$PREV_ENGINE" "$target"
else
  image="$PWD/build/mac/prev.dmg"
  curl --fail --silent --show-error --location --retry 4 --retry-all-errors \
    'https://github.com/yszhengys/prev/releases/download/tabs-v2.5.0-beta.1/Prev-Tabs-macOS-arm64.dmg' -o "$image"
  echo "a1989e448156c415e186a7833eacbef8215d513b5d6cad6975c57533698c96c6  $image" | shasum -a 256 -c -
  volume=$(mktemp -d)
  hdiutil attach -readonly -nobrowse -mountpoint "$volume" "$image"
  trap 'hdiutil detach "$volume"' EXIT
  codesign --verify --deep --strict "$volume/Prev Tabs.app"
  ditto "$volume/Prev Tabs.app" "$target"
  hdiutil detach "$volume"
  trap - EXIT
fi
lipo "$target/Contents/MacOS/prev" -verify_arch arm64 x86_64
plist="$target/Contents/Info.plist"
cp "$plist" build/mac/Info.plist
plutil -replace CFBundleIdentifier -string com.github.yszhengys.prev-tabs.tools "$plist"
plutil -replace CFBundleName -string "Prev Tools" "$plist"
plutil -replace CFBundleDisplayName -string "Prev Tools" "$plist"
plutil -remove CFBundleDocumentTypes "$plist"
codesign --force --sign - "$target"
codesign --verify --strict --deep "$target"
"$target/Contents/MacOS/prev" --version
