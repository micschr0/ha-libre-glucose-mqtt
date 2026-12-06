#!/usr/bin/env bash
# Prepare the version and release notes on a PR branch. Publishing is separate.
set -euo pipefail

case "${1:---dry-run}" in
    --dry-run|--prepare|--rc) mode=${1:---dry-run} ;;
    *) echo "Usage: $0 [--dry-run|--prepare|--rc]" >&2; exit 2 ;;
esac
cd "$(git rev-parse --show-toplevel)"

config=libre-glucose/config.yaml
changelog=libre-glucose/CHANGELOG.md
read -r year month day < <(date -u '+%Y %-m %-d')
prefix="${year}.$((month * 100 + day))"
refs=$(git ls-remote --tags --refs origin)
tags=$(printf '%s\n' "$refs" | awk -F'refs/tags/v' 'NF == 2 { print $2 }')

patch=0
while grep -Eq "^${prefix//./\\.}\\.${patch}(-rc\\.[0-9]+)?$" <<< "$tags"; do
    ((patch += 1))
done
version="$prefix.$patch"
if [[ "$mode" == --rc ]]; then
    version="$version-rc.1"
fi

current=$(sed -nE 's/^version: "([^"]+)"$/\1/p' "$config")
if [[ "$current" == "$version" ]] || [[ "$(printf '%s\n%s\n' "${current%%-*}" "${version%%-*}" | sort -V | tail -1)" != "${version%%-*}" ]]; then
    echo "Candidate $version does not advance app version $current." >&2
    exit 1
fi
printf 'Current: %s\nCandidate: %s (tag v%s)\n' "$current" "$version" "$version"
[[ "$mode" != --dry-run ]] || exit 0

branch=$(git branch --show-current)
if [[ -z "$branch" || "$branch" == main || -n "$(git status --porcelain)" ]]; then
    echo "Prepare the release on a clean PR branch." >&2
    exit 1
fi
if ! grep -Fxq '## [Unreleased]' "$changelog" || grep -Fq "## [$version]" "$changelog"; then
    echo "Missing Unreleased section or duplicate release heading." >&2
    exit 1
fi
sed -i "s/^version: .*/version: \"$version\"/" "$config"
sed -i "/^## \\[Unreleased\\]$/a\\
\\n## [$version] - $year-$(printf '%02d-%02d' "$month" "$day")" "$changelog"
echo "Review and commit the manifest and changelog through a pull request."
