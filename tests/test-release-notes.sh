#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
fixture=$(mktemp)
trap 'rm -f -- "$fixture"' EXIT

cat >"$fixture" <<'MD'
## [2026.1206.10]
Notes for a different version.
## [2026.1206.1] - 2026-12-06
Notes for the requested version.
## [2026.1206.2]

MD

test "$(bash scripts/release-notes.sh v2026.1206.1 "$fixture")" = 'Notes for the requested version.'
for tag in v2026.1206.2 v2026.1206.3; do
    if bash scripts/release-notes.sh "$tag" "$fixture" > /dev/null; then
        echo "Expected release notes validation to reject $tag." >&2
        exit 1
    fi
done
echo 'OK: exact release notes selected; empty and missing sections rejected'
