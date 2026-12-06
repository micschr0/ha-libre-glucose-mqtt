#!/usr/bin/env bash
set -euo pipefail

tag=${1:?pass the version tag}
changelog=${2:-libre-glucose/CHANGELOG.md}
if [[ ! "$tag" =~ ^v[0-9]{4}\.[0-9]+\.[0-9]+(-rc\.[0-9]+)?$ ]]; then
    echo "Expected a release tag, such as v2026.1206.0." >&2
    exit 1
fi

notes=$(awk -v heading="## [${tag#v}]" '
    /^## \[/ {
        if (section) exit
        section = $0 == heading || index($0, heading " - ") == 1
        next
    }
    section { print }
' "$changelog")
if [[ ! "$notes" =~ [^[:space:]] ]]; then
    echo "Missing or empty changelog section for $tag." >&2
    exit 1
fi
printf '%s\n' "$notes"
