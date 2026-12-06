#!/usr/bin/env bash
set -euo pipefail

archive=${1:?pass the OCI archive}
sbom=${2:?pass the destination for the SPDX attestation}
image=${3:?pass the locally loaded smoke image}
platform=${4:?pass the target platform}
architecture=${platform#linux/}

read_blob() {
    local digest=$1
    [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]
    tar -xOf "$archive" "blobs/sha256/${digest#sha256:}"
}

index=$(tar -xOf "$archive" index.json)
root_index=$(jq -r '.manifests[] |
     select(.mediaType == "application/vnd.oci.image.index.v1+json") | .digest' <<<"$index")
if [[ -n "$root_index" ]]; then
    index=$(read_blob "$root_index")
fi
manifest=$(jq -er --arg arch "$architecture" '.manifests[] |
     select(.platform.os == "linux" and .platform.architecture == $arch) | .digest' <<<"$index")
attestation=$(jq -er --arg image "$manifest" '.manifests[] |
     select(.annotations["vnd.docker.reference.digest"] == $image) | .digest' <<<"$index")

config=$(read_blob "$manifest" | jq -er .config.digest)
layers=$(read_blob "$config" | jq -cer '.rootfs.diff_ids')
test "$(docker image inspect --format '{{json .RootFS.Layers}}' "$image")" = "$layers"
test "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image")" = "$platform"

predicate=$(read_blob "$attestation" | jq -er '.layers[] |
     select(.annotations["in-toto.io/predicate-type"] == "https://spdx.dev/Document") | .digest')
read_blob "$predicate" >"$sbom"
printf '%s  %s\n' "${predicate#sha256:}" "$sbom" | sha256sum --strict -c
jq -er --arg subject "$manifest" '
    select(.predicateType == "https://spdx.dev/Document" and
           any(.subject[]; .digest.sha256 == ($subject | sub("^sha256:"; "")))) |
    .predicate.packages[] | [.name, .versionInfo] | @tsv
' "$sbom" | awk -F '\t' '
    $1 ~ /^(libssl3t64|openssl|openssl-provider-legacy)$/ && $2 == "3.5.10-1~deb13u1" ||
    $1 ~ /^(login\.defs|passwd)$/ && $2 == "1:4.17.4-2+deb13u1" {
        verified[$1] = $2
    }
    END {
        if (length(verified) != 5) exit 1
        for (package in verified) print package, verified[package]
    }
'
printf 'Verified SPDX subject %s and matching %s smoke image layers.\n' "$manifest" "$platform"
