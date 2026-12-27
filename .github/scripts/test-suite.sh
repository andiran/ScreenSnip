#!/usr/bin/env bash
set -euo pipefail
case "${GITHUB_EVENT_NAME:-}" in
  pull_request) suite=standard ;;
  push) suite=extended ;;
  workflow_dispatch) suite="${REQUESTED_SUITE:-extended}" ;;
  *) echo 'Unsupported CI event' >&2; exit 1 ;;
esac
case "$suite" in
  standard) flags=() ;;
  extended) flags=(--recording --vision) ;;
  stress) flags=(--recording --vision --benchmark --stress --web-scroll) ;;
  *) echo 'Invalid suite' >&2; exit 1 ;;
esac
echo "Running $suite tests"
exec zsh Tests/run.sh ${flags[@]+"${flags[@]}"}
