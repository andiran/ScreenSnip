#!/usr/bin/env bash
# Exercise the push and PR comparisons in a disposable repository.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/classify.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.name Test
git config user.email test@example.invalid
mkdir -p Mac docs .github/workflows
touch Mac/old.swift
git add .
git commit -qm base
export BASE HEAD_SHA
BASE=$(git rev-parse HEAD)
check() {
  local result
  HEAD_SHA=$(git rev-parse HEAD)
  result=$(GITHUB_EVENT_NAME="$1" bash "$script")
  [[ "$result" == "$(printf 'docs=%s\nci=%s\nswift=%s\nactions=%s' "$2" "$3" "$4" "$5")" ]] ||
    { echo "Unexpected $1 result: $result" >&2; exit 1; }
  BASE=$HEAD_SHA
}
change() {
  touch "$@"
  git add .
  git commit -qm fixture
}
change README.md docs/example.png
check pull_request true false false false
change Mac/app.swift
check push false true true false
change .github/workflows/retry.yml
check pull_request false false false true
change .github/workflows/codeql.yml
check push false false true true
change .github/workflows/ci.yml
check push true true false true
change docs/notes.md Mac/new.swift .github/workflows/other.yml
check pull_request true true true true
git mv Mac/old.swift docs/renamed.md
git commit -qm rename
check push true true true false
change docs/new.md Mac/mixed.swift
check push true true true false
change unknown
check pull_request true true true true
check schedule true true true true
check workflow_dispatch true true true true
BASE=0000000000000000000000000000000000000000
check push true true true true
echo 'PASS: workflow path selection'
