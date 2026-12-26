#!/bin/zsh
# Opt-in external updater for notarized releases. Never runs inside the editor.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
app="${1:-/Applications/截圖遮蔽.app}"
app="${app:a}"
[[ -d "$app" && ! -L "$app" && -w "${app:h}" ]] || { print -u2 'Expected a writable installation directory.'; exit 1; }
id=local.screensnip.redaction
team=$(codesign -dv --verbose=4 "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ '^[A-Z0-9]{10}$' ]] || { print -u2 'A Developer ID installation is required.'; exit 1; }
requirement="anchor apple generic and identifier \"$id\" and certificate leaf[subject.OU] = \"$team\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
verify_release() {
    codesign --verify --deep --strict -R="$requirement" "$1"
    spctl --assess --type execute "$1"
}
verify_release "$app"
pgrep -x ScreenSnip >/dev/null && exit 0
stage=$(mktemp -d "${app:h}/.screensnip-update.XXXXXXXX")
trap 'if [[ -d "$stage/previous.app" && ! -e "$app" ]]; then mv "$stage/previous.app" "$app"; fi; if [[ ! -d "$stage/previous.app" ]]; then rm -rf "$stage"; fi' EXIT
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --max-time 180 \
    https://github.com/andiran/ScreenSnip/releases/latest/download/ScreenSnip-Mac.zip -o "$stage/release.zip"
ditto -x -k "$stage/release.zip" "$stage/new"
candidate="$stage/new/截圖遮蔽.app"
[[ -d "$candidate" && ! -L "$candidate" ]]
verify_release "$candidate"
current=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
next=$(plutil -extract CFBundleVersion raw "$candidate/Contents/Info.plist")
[[ "$current" == <-> && "$next" == <-> ]]
(( next > current )) || exit 0
pgrep -x ScreenSnip >/dev/null && exit 0
mv "$app" "$stage/previous.app"
mv "$candidate" "$app"
mv "$stage/previous.app" "$stage/old.app"
print "Installed ScreenSnip build $next."
