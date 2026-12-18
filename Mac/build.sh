#!/bin/zsh
set -eu

root="${0:A:h:h}"
if (( $# != 1 )); then
    print -u2 'Usage: zsh Mac/build.sh /absolute/path/ScreenSnip-Mac.zip'
    exit 2
fi
archive="${1:A}"
stage="$(mktemp -d /tmp/screensnip-build.XXXXXX)"
trap 'rm -rf "$stage"' EXIT

app="$stage/截圖遮蔽.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
for arch in arm64 x86_64; do
    xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -module-cache-path "${SCREENSNIP_CACHE:-$stage}/cache-$arch" -target "$arch-apple-macos13" -O \
        "$root/Shared/RedactionImage.swift" "$root/Mac/RegionCapture.swift" "$root/Mac/Language.swift" "$root/Mac/main.swift" -o "$stage/$arch"
done
lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/ScreenSnip"
chmod 755 "$app/Contents/MacOS/ScreenSnip"
cp -X "$root/Mac/Info.plist" "$app/Contents/Info.plist"
cp -X "$root/Mac/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
cp -X "$root/LICENSE" "$app/Contents/Resources/LICENSE"
codesign --force --sign - --entitlements "$root/Mac/ScreenSnip.entitlements" "$app"
codesign --verify --strict --verbose=2 "$app"
lipo -archs "$app/Contents/MacOS/ScreenSnip"
ditto --norsrc -c -k --keepParent "$app" "$archive"
unzip -tq "$archive"
(
    cd "${archive:h}"
    shasum -a 256 "${archive:t}" > "${archive:t}.sha256"
    shasum -a 256 -c "${archive:t}.sha256"
)
