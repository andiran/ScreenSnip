#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage="$(mktemp -d /tmp/screensnip-tests.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
cat Mac/AppController.swift Tests/EditorCopy.inc > "$stage/AppController.swift"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -O -warnings-as-errors -module-cache-path "${SCREENSNIP_CACHE:-$stage}/cache-$(uname -m)" \
    "$stage/AppController.swift" Mac/CaptureHotKeys.swift Mac/ImageJobs.swift Mac/DocumentWorkspace.swift Mac/EditPreview.swift Mac/EditorPreferences.swift Mac/{Language,Recording,ExportDialog,PrivacyScan,DenseText,CaptureSettings,CaptureCountdown,PinnedImages,RegionCapture}.swift \
    Mac/{EditorTool,AnnotationBar,ImagePasteboard,ImageCanvas,EmptyState}.swift Shared/*.swift Tests/*.swift -o "$stage/check"
"$stage/check" "$@"
