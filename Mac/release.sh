#!/bin/zsh
# Build and notarize a release locally. Publication is a separate maintainer action.
set -euo pipefail
root="${0:A:h:h}"
if (( $# != 1 )); then
    print -u2 'Usage: zsh Mac/release.sh KEYCHAIN_PROFILE'
    exit 2
fi
version=$(plutil -extract CFBundleShortVersionString raw "$root/Mac/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$root/Mac/Info.plist")
out="$root/.build/releases/$version-$build"
mkdir -p "$out"
zsh "$root/Tests/run.sh"
zsh "$root/Mac/build.sh" "$out/local.zip"
zsh "$root/Mac/notarize.sh" "$out/local.zip" "$out/ScreenSnip-Mac.zip" "$1"
cd "$out"
shasum -a 256 ScreenSnip-Mac.zip > ScreenSnip-Mac.zip.sha256
print "Verified release assets for v$version in $out"
