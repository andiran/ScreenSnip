#!/usr/bin/env bash
# Run the actual inline workflow script with local API fixtures and a fake clock.
set -euo pipefail
cd "$(dirname "$0")/../workflows"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ruby -ryaml -e 'puts YAML.load_file("retry.yml").fetch("jobs").fetch("retry").fetch("steps").first.fetch("run")' > "$tmp/retry.sh"
for file in ci.yml codeql.yml; do
  grep -Fq "(github.run_attempt == 2 || github.run_attempt == 4) && 'macos-26-intel' || 'macos-latest'" "$file"
done
cat > "$tmp/gh" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$1" == api ]]
if [[ "$2" == --method ]]; then
  [[ "$3" == POST && "$4" == repos/local/test/actions/jobs/12/rerun ]]
  echo retry
  exit 0
fi
case "$2" in
  */42/attempts/"$ATTEMPT"/jobs) echo "$DATA" | jq -r "$4" ;;
  */check-runs/12/annotations) echo "$MESSAGE" ;;
  */runs/42) echo "$STATE" ;;
  */pulls/7) echo "$PR" | jq -r "$4" ;;
  */branches/main) echo "$BRANCH_SHA" ;;
  *) exit 99 ;;
esac
MOCK
printf '#!/bin/sh\necho wait-$1\n' > "$tmp/sleep"
chmod +x "$tmp/gh" "$tmp/sleep"
export PATH="$tmp:$PATH" GITHUB_REPOSITORY=local/test RUN_ID=42
export MESSAGE='The job was not acquired by Runner of type hosted even after multiple attempts'
export PR='{"state":"open","head":{"sha":"abc"}}' BRANCH_SHA=abc
export DATA='{"jobs":[{"id":12,"runner_name":"","steps":[],"name":"test","labels":["macos-latest"],"conclusion":"cancelled"}]}'
export STATE='{"event":"push","head_branch":"main","head_sha":"abc","run_attempt":1,"status":"completed","conclusion":"failure"}'
count=0
check() {
  local actual
  actual=$(ATTEMPT="$1" bash "$tmp/retry.sh")
  [[ "$actual" == "$2" ]] || { echo "Case $((count+1)): expected [$2], got [$actual]" >&2; exit 1; }
  count=$((count+1))
}
check 1 retry
DATA=$(jq '.jobs[0] |= (.name="Analyze (swift)" | .labels=["macos-26-intel"])' <<< "$DATA") \
  STATE=$(jq '.run_attempt=2' <<< "$STATE") check 2 $'wait-120\nretry'
STATE=$(jq '.run_attempt=3' <<< "$STATE") check 3 $'wait-300\nretry'
check 4 ''
check 5 ''
MESSAGE='Compiler failure' check 1 ''
DATA=$(jq '.jobs[0].steps=[{}]' <<< "$DATA") check 1 ''
DATA=$(jq '.jobs[0].runner_name="assigned"' <<< "$DATA") check 1 ''
DATA=$(jq '.jobs[0].labels=["ubuntu-latest"]' <<< "$DATA") check 1 ''
DATA=$(jq '.jobs[0].conclusion="success"' <<< "$DATA") check 1 ''
DATA=$(jq '.jobs[0].name="Analyze (actions)"' <<< "$DATA") check 1 ''
BRANCH_SHA=new check 1 ''
STATE=$(jq '.run_attempt=3' <<< "$STATE") check 2 wait-120
STATE=$(jq '.conclusion="cancelled"' <<< "$STATE") check 1 ''
STATE=$(jq '.event="pull_request" | .pull_requests=[{"number":7}]' <<< "$STATE")
check 1 retry
PR=$(jq '.state="closed"' <<< "$PR") check 1 ''
PR=$(jq '.head.sha="new"' <<< "$PR") check 1 ''
STATE=$(jq '.pull_requests=[]' <<< "$STATE") check 1 ''
echo "PASS: $count retry scenarios"
