#!/bin/bash
set -euo pipefail
app=${1:-dist/Yique.app}
codesign --verify --deep --strict "$app"
test -s "$app/Contents/Resources/Yique.icns"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$(cat VERSION)"
python3 - "$app" <<'PY'
import subprocess, sys
subprocess.run([sys.argv[1] + '/Contents/MacOS/Yique', '--smoke-test'], check=True, timeout=25)
PY
