#!/bin/zsh
# Explicitly installed per user. Keep update.sh in Application Support for launchd.
set -euo pipefail
label=local.screensnip.redaction.updater
domain="gui/$UID"
dir="$HOME/Library/Application Support/ScreenSnip"
plist="$HOME/Library/LaunchAgents/$label.plist"
case "${1:-}" in
    enable)
        mkdir -p "$dir" "${plist:h}"
        install -m 700 "${0:A:h}/update.sh" "$dir/update.sh"
        plutil -create xml1 "$plist"
        plutil -insert Label -string "$label" "$plist"
        plutil -insert ProgramArguments -array "$plist"
        plutil -insert ProgramArguments.0 -string /bin/zsh "$plist"
        plutil -insert ProgramArguments.1 -string "$dir/update.sh" "$plist"
        plutil -insert StartInterval -integer 86400 "$plist"
        plutil -lint "$plist"
        launchctl bootout "$domain/$label" 2>/dev/null || true
        launchctl bootstrap "$domain" "$plist"
        ;;
    disable)
        launchctl bootout "$domain/$label" 2>/dev/null || true
        rm -f "$plist" "$dir/update.sh"
        ;;
    *) print -u2 'Usage: zsh Mac/automatic-updates.sh enable|disable'; exit 2 ;;
esac
