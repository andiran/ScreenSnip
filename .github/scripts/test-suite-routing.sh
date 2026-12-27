#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cat > "$stage/zsh" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*"
MOCK
chmod +x "$stage/zsh"
export PATH="$stage:$PATH"
check() {
  local result
  result=$(GITHUB_EVENT_NAME="$1" REQUESTED_SUITE="$2" bash test-suite.sh | tail -1)
  [[ "$result" == "$3" ]] || { echo "Unexpected suite: $result"; exit 1; }
}
check pull_request stress 'Tests/run.sh'
check push standard 'Tests/run.sh --recording --vision'
check workflow_dispatch standard 'Tests/run.sh'
check workflow_dispatch extended 'Tests/run.sh --recording --vision'
check workflow_dispatch stress 'Tests/run.sh --recording --vision --benchmark --stress --web-scroll'
if GITHUB_EVENT_NAME=workflow_dispatch REQUESTED_SUITE=unknown bash test-suite.sh 2>/dev/null; then exit 1; fi
echo 'PASS: PR, main and manual suite routing'
