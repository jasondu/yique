#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(cat VERSION)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
bundle=dist/Yique.app/Contents
mkdir -p "$bundle/MacOS" "$bundle/Resources" .build
sed "s/@VERSION@/$version/g" Resources/Info.plist > "$bundle/Info.plist"
plutil -lint "$bundle/Info.plist"
swiftc -module-cache-path .build/modules scripts/icon.swift -o .build/icon
.build/icon "$bundle/Resources/Yique.icns"
swiftc -module-cache-path .build/modules -target "$(uname -m)-apple-macos15.0" -O -whole-module-optimization -warnings-as-errors Sources/*.swift -o "$bundle/MacOS/Yique"
codesign --force -s - dist/Yique.app
codesign --verify --strict --deep dist/Yique.app
