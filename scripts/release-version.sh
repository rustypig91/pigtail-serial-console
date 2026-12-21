#!/usr/bin/env bash
# Only an exact production tag may enable publishing. Rehearsals use the
# same Cargo version as production for every package.
set -euo pipefail
version=$(cargo metadata --locked --no-deps --format-version 1 |
  jq -er '.packages[] | select(.name == "pigtail") | .version')
case "$GITHUB_REF" in
  refs/tags/v-test-?*) publish=false ;;
  "refs/tags/v$version") publish=true ;;
  *) echo "Expected v$version or a v-test-<name> tag" >&2; exit 1 ;;
esac
echo "version=$version"
echo "publish=$publish"
