#!/bin/bash
set -euo pipefail
: "${CERTIFICATE_BASE64:?}" "${CERTIFICATE_PASSWORD:?}" "${SIGN_IDENTITY:?}" "${APPLE_ID:?}" "${APPLE_PASSWORD:?}" "${TEAM_ID:?}"
[[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]
temp=$(mktemp -d)
keychain="$temp/build.keychain-db"
password=$(openssl rand -hex 24)
trap 'security delete-keychain "$keychain" >/dev/null 2>&1 || true; rm -rf "$temp"' EXIT
printf '%s' "$CERTIFICATE_BASE64" | base64 -D > "$temp/cert.p12"
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$temp/cert.p12" -k "$keychain" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
sign() {
  codesign --force --timestamp --options runtime --keychain "$keychain" --sign "$SIGN_IDENTITY" "$1"
  codesign --verify --strict --deep "$1"
}
notarize() {
  xcrun notarytool submit "$1" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$TEAM_ID" --wait --output-format json > "$temp/status.json"
  test "$(plutil -extract status raw "$temp/status.json")" = Accepted
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}
mkdir "$temp/stage"
app="$temp/stage/Yique.app"
ditto dist/Yique.app "$app"
sign "$app"
ditto -c -k --keepParent "$app" "$temp/app.zip"
notarize "$temp/app.zip" "$app"
spctl -a -t exec -vv "$app"
ln -s /Applications "$temp/stage/Applications"
dmg="release/Yique-$(cat VERSION)-$(uname -m).dmg"
hdiutil create -volname Yique -srcfolder "$temp/stage" -format UDZO "$dmg"
sign "$dmg"
notarize "$dmg" "$dmg"
spctl -a -t open --context context:primary-signature -vv "$dmg"
