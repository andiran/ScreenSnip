#!/bin/zsh
set -eu
setopt pipefail

if (( $# != 3 )); then
    print -u2 'Usage: zsh Mac/notarize.sh INPUT.zip OUTPUT.zip KEYCHAIN_PROFILE'
    exit 2
fi

input="${1:A}"
output="${2:A}"
profile="$3"
if [[ ! -f "$input" || -e "$output" || -L "$output" || ! -d "${output:h}" ]]; then
    print -u2 'Use an existing input ZIP and a new output path in an existing folder.'
    exit 2
fi

xcrun --find notarytool >/dev/null
xcrun --find stapler >/dev/null
identities=$(security find-identity -v -p codesigning |
    awk '/"Developer ID Application:/ {print $2}')
if [[ -z "$identities" ]]; then
    print -u2 'No valid Developer ID Application signing identity is available in Keychain.'
    exit 1
fi
identity="${SCREENSNIP_DEVELOPER_ID:-$identities}"
if [[ "$identity" == *$'\n'* ]] || ! print -r -- "$identities" | /usr/bin/grep -Fqx -- "$identity"; then
    print -u2 'Set SCREENSNIP_DEVELOPER_ID to the fingerprint of one valid Developer ID Application identity.'
    exit 1
fi

stage="$(mktemp -d /tmp/screensnip-notarize.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
ditto -x -k "$input" "$stage/extracted"
app="$stage/extracted/截圖遮蔽.app"
identifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")
if [[ "$identifier" != local.screensnip.redaction ]]; then
    print -u2 'The input ZIP does not contain the expected ScreenSnip Mac app.'
    exit 1
fi
codesign --verify --strict --verbose=2 "$app"
codesign --force --preserve-metadata=entitlements --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --strict --verbose=2 "$app"

submission="$stage/submission.zip"
ditto -c -k --keepParent "$app" "$submission"
response="$stage/notary-response.json"
if ! xcrun notarytool submit "$submission" --keychain-profile "$profile" --wait --output-format json > "$response"; then
    cat "$response" >&2
    exit 1
fi
submission_id=$(plutil -extract id raw -o - "$response")
print -r -- "Notarization submission: $submission_id"
if [[ "$(plutil -extract status raw -o - "$response")" != Accepted ]]; then
    xcrun notarytool log "$submission_id" --keychain-profile "$profile" >&2
    exit 1
fi

xcrun stapler staple "$app"
ditto -c -k --keepParent "$app" "$stage/release.zip"
ditto -x -k "$stage/release.zip" "$stage/verification"
release_app="$stage/verification/截圖遮蔽.app"
codesign --verify --strict --verbose=2 "$release_app"
xcrun stapler validate "$release_app"
if command -v syspolicy_check >/dev/null; then
    syspolicy_check distribution "$release_app"
else
    spctl --assess --type execute --verbose=2 "$release_app"
fi
cp -n "$stage/release.zip" "$output"
cmp -s "$stage/release.zip" "$output"
shasum -a 256 "$output"
