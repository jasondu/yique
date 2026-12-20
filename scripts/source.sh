#!/bin/bash
set -euo pipefail
out=${1:?Provide an empty output directory}
version=$(cat VERSION)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
mkdir "$out"
name="yique-$version"
git archive --format=tar.gz --prefix="$name/" -o "$out/$name.tar.gz" HEAD
test "$(tar -xOf "$out/$name.tar.gz" "$name/VERSION")" = "$version"
echo "Commit $(git rev-parse HEAD) · $(uname -m) · macOS 15+" > "$out/BUILD.txt"
cat docs/KNOWN_ISSUES.md >> "$out/BUILD.txt"
digest=$(shasum -a 256 "$out/$name.tar.gz" | cut -d' ' -f1)
bash scripts/formula.sh "$version" "$digest" | ruby -c
