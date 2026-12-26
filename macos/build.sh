#!/bin/bash
# Build from the repository root, after macos/prepare-engine.sh.
set -euo pipefail
out="$PWD/build/mac"
app="$out/Prev Tabs.app"
engine="$out/Prev Tools.app"
exe="$app/Contents/MacOS/prev"
mkdir -p "$app/Contents/"{MacOS,Resources,Helpers}
cp "$out/Info.plist" "$app/Contents/Info.plist"
plist="$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string prev "$plist"
plutil -replace CFBundleVersion -string 25003 "$plist"
plutil -replace LSMinimumSystemVersion -string 13.0 "$plist"
plutil -insert NSPrincipalClass -string NSApplication "$plist"
plutil -lint "$plist"
ditto "$engine" "$app/Contents/Helpers/Prev Tools.app"
cp "$engine/Contents/Resources/prev.icns" "$app/Contents/Resources/"
cp LICENSE docs/Prev-Tabs.md "$app/Contents/Resources/"
cp macos/README.md "$app/Contents/Resources/Mac-Guide.md"
sdk=$(xcrun --sdk macosx --show-sdk-path)
for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -sdk "$sdk" -target "$arch-apple-macos13.0" \
    -whole-module-optimization -O -module-name PrevTabs macos/Sources/*.swift -o "$out/reader-$arch"
done
lipo -create "$out/reader-arm64" "$out/reader-x86_64" -output "$exe"
chmod +x "$exe"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
lipo "$exe" -verify_arch arm64 x86_64
lipo "$exe" -archs
"$exe" --version
