#!/usr/bin/env bash
# Only skip known documentation. Unknown paths and missing history get full checks.
set -euo pipefail
ci=false swift=false actions=false
case "$GITHUB_EVENT_NAME" in
  pull_request) range="$BASE...$HEAD_SHA" ;;
  push) range="$BASE..$HEAD_SHA" ;;
  *) range='' ;;
esac

paths=$(mktemp)
trap 'rm -f "$paths"' EXIT
if [[ -z "$range" || -z "${BASE:-}" || "$BASE" =~ ^0+$ ]] ||
   ! git diff --no-renames --name-only -z "$range" -- > "$paths"; then
  ci=true swift=true actions=true
else
  while IFS= read -r -d '' path; do
    case "$path" in
      README.md|README.zh-TW.md|CHANGELOG.md|SECURITY.md|docs/*.md|docs/*.png) ;;
      .github/workflows/ci.yml) ci=true actions=true ;;
      .github/workflows/codeql.yml) swift=true actions=true ;;
      .github/workflows/retry.yml|.github/actions/*) actions=true ;;
      Mac/*|Shared/*|Tests/*|LICENSE) ci=true swift=true ;;
      *) ci=true swift=true actions=true ;;
    esac
  done < "$paths"
fi
printf 'ci=%s\nswift=%s\nactions=%s\n' "$ci" "$swift" "$actions"
