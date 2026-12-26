#!/bin/bash
set -euo pipefail
out="$PWD/build/mac"
if [[ ${1:-all} == compile || ${1:-all} == all ]]; then
  xcrun swiftc -D READER_TEST -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
    -whole-module-optimization -module-name ReaderTests macos/Sources/*.swift macos/Tests/*.swift -o "$out/Tests"
fi
if [[ ${1:-all} == exercise || ${1:-all} == all ]]; then
  python3 - <<'PY'
import subprocess, sys
with subprocess.Popen(["build/mac/Tests"]) as app:
    try:
        sys.exit(app.wait(timeout=75))
    except subprocess.TimeoutExpired:
        subprocess.run(["sample",str(app.pid),"1","-file","build/mac/trace.txt"],timeout=15)
        print(open("build/mac/trace.txt").read()[:6000])
        raise
    finally:
        if app.poll() is None:
            app.terminate()
PY
fi
if [[ ${1:-all} == launch || ${1:-all} == all ]]; then
  python3 scripts/test-desktop.py "$out/Prev Tabs.app/Contents/MacOS/prev"
fi
