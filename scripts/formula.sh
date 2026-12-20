#!/bin/bash
set -euo pipefail
version=$1
digest=$2
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $digest =~ ^[0-9a-f]{64}$ ]]
sed -e "s/@VERSION@/$version/g" -e "s/@SHA256@/$digest/g" Formula/yique.rb.in
