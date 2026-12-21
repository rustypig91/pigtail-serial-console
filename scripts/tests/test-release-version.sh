#!/usr/bin/env bash
# Simulate GitHub refs without writing any tags.
set -euo pipefail
version="$(grep -m1 '^version = ' Cargo.toml | cut -d '"' -f 2)"
check() {
  local result
  result=$(GITHUB_REF="$1" bash scripts/release-version.sh)
  [[ "$result" == "version=$version"$'\n'"publish=$2" ]]
}
check "refs/tags/v$version" true
check refs/tags/v-test-1 false
check "refs/tags/v-test-$version" false
for ref in refs/heads/v-test-1 refs/tags/v-test- refs/tags/vbad "refs/tags/v$version.1"; do
  if GITHUB_REF=$ref bash scripts/release-version.sh 2>/dev/null; then
    echo "Unexpectedly accepted $ref" >&2
    exit 1
  fi
done
