#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/compile-tests.sh
python3 Tests/mock.py
