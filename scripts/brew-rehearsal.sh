#!/bin/bash
# Exercise our real Formula in a disposable runner before the first release exists.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_OS:-} == macOS ]]
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_INSTALL_CLEANUP=1
cd "$(dirname "$0")/.."
version=$(cat VERSION)
work=$(mktemp -d "$RUNNER_TEMP/yique.XXXXXX")
bash scripts/source.sh "$work/source"
mkdir -p "$work/old" "$work/tap/Formula"
tar xzf "$work/source/yique-$version.tar.gz" -C "$work/old" --strip-components=1
echo 0.0.0 > "$work/old/VERSION"
tar czf "$work/source/yique-0.0.0.tar.gz" -C "$work" old
render() {
  local file="$work/source/yique-$1.tar.gz"
  local digest
  digest=$(shasum -a 256 "$file" | cut -d' ' -f1)
  bash scripts/formula.sh "$1" "$digest" | sed "s|^  url .*|  url \"file://$file\"|" > "$2/Formula/yique.rb"
}
render 0.0.0 "$work/tap"
git -C "$work/tap" init -b main
git -C "$work/tap" add Formula/yique.rb
git -C "$work/tap" -c user.name=CI -c user.email=ci@example.invalid commit -m fixture
tap=jasondu/yique-rehearsal
formula=$tap/yique
brew tap "$tap" "file://$work/tap"
brew install --build-from-source "$formula"
brew test "$formula"
app="$(brew --prefix)/opt/yique/Yique.app"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = 0.0.0
"$app/Contents/MacOS/Yique" --smoke-test
defaults write com.github.jasondu.yique RehearsalMarker -string preserve
render "$version" "$(brew --repo "$tap")"
brew upgrade --build-from-source "$formula"
brew test "$formula"
bash scripts/smoke.sh "$app"
test "$(defaults read com.github.jasondu.yique RehearsalMarker)" = preserve
brew uninstall --force "$formula"
test ! -e "$app"
test ! -d "$(brew --cellar)/yique"
brew untap "$tap"
