#!/usr/bin/env bash
set -euo pipefail

config=${1:?pass the app config.yaml}
revision=${2:?pass the reviewed source commit}
version=$(sed -nE 's/^version: "([^"]+)"$/\1/p' "$config")
image=$(sed -nE 's/^image: ([^[:space:]]+)$/\1/p' "$config")
repository=micschr0/ha-libre-glucose-mqtt

if [[ ! "$version" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ||
    ! "$revision" =~ ^[0-9a-f]{40}$ || "$image" != ghcr.io/micschr0/libre-glucose ]]; then
    echo "Expected a stable App CalVer, full source SHA, and the Libre Glucose store image." >&2
    exit 1
fi

token=$(curl -fsS --get https://ghcr.io/token --data-urlencode service=ghcr.io \
    --data-urlencode 'scope=repository:micschr0/libre-glucose:pull' | jq -er .token)
manifest=$(mktemp)
trap 'rm -f -- "$manifest"' EXIT

curl -fsS -H "Authorization: Bearer $token" \
    -H 'Accept: application/vnd.oci.image.index.v1+json' \
    "https://ghcr.io/v2/micschr0/libre-glucose/manifests/$version" -o "$manifest"
jq -e --arg revision "$revision" --arg version "$version" '
    .mediaType == "application/vnd.oci.image.index.v1+json" and
    .annotations["org.opencontainers.image.revision"] == $revision and
    .annotations["org.opencontainers.image.version"] == $version and
    ([.manifests[] | select(.platform.os == "linux") | .platform.architecture] | sort == ["amd64","arm64"])
' "$manifest" >/dev/null

digest=$(sha256sum "$manifest")
signed_image="$image@sha256:${digest%% *}"
cosign verify \
    --certificate-identity "https://github.com/$repository/.github/workflows/release.yml@refs/tags/v$version" \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    --certificate-github-workflow-sha "$revision" "$signed_image" >/dev/null
printf 'Verified %s for %s (linux/amd64, linux/arm64).\n' "$signed_image" "$revision"
