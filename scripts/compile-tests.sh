#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -D TESTING -module-cache-path .build/modules -target "$(uname -m)-apple-macos15.0" -warnings-as-errors Sources/*.swift Tests/Regression.swift -o .build/regression
