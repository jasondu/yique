#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle=.build/ReplacementFixture.app/Contents
mkdir -p "$bundle/MacOS"
cat > "$bundle/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ReplacementFixture</string>
<key>CFBundleIdentifier</key><string>com.github.jasondu.yique.replacement-fixture</string>
<key>CFBundleName</key><string>译雀隔离编辑器</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
plutil -lint "$bundle/Info.plist"
swiftc -module-cache-path .build/modules -target "$(uname -m)-apple-macos15.0" -warnings-as-errors \
  Tests/Fixture/main.swift -o "$bundle/MacOS/ReplacementFixture"
codesign --force -s - .build/ReplacementFixture.app
codesign --verify --strict .build/ReplacementFixture.app
