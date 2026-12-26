#!/bin/bash
set -euo pipefail
out="$PWD/build/mac"
xcrun swiftc -D READER_TEST -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  -module-name ReaderTests macos/Sources/*.swift macos/Tests/*.swift -o "$out/Tests"
"$out/Tests"
python3 scripts/test-desktop.py "$out/Prev Tabs.app/Contents/MacOS/prev"
