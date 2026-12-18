#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage="$(mktemp -d /tmp/screensnip-tests.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
# Compile the real layout logic without starting the application or taking screenshots.
sed -n '1,/^final class ImageCanvas:/{ /^final class ImageCanvas:/!p; }' Mac/main.swift > "$stage/CanvasScale.swift"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -warnings-as-errors -module-cache-path "${SCREENSNIP_CACHE:-$stage}/cache-$(uname -m)" \
    Mac/Language.swift Shared/RedactionImage.swift "$stage/CanvasScale.swift" Tests/main.swift -o "$stage/check"
"$stage/check"
