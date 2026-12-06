#!/usr/bin/env bash
set -euo pipefail

candidate=${1:?pass the tested PR revision}
test "$(uname -m)" = aarch64
[[ "$candidate" =~ ^[0-9a-f]{40}$ ]]
test "$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' libre-glucose:smoke)" = "$candidate"

# Adapt the previous same-ID disposable QA, pinned to its successful harness revision.
harness=$(mktemp)
trap 'rm -f -- "$harness"' EXIT
git show 23a813692cf6f5adadc6e050c2a6afe95a2c2c6e:.github/qa/libre-supervisor.sh >"$harness"
python3 - "$harness" "$candidate" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
text = path.read_text()
def replace(old, new):
    global text
    assert text.count(old) == 1, old
    text = text.replace(old, new)

replace("candidate=c4b6297b5df44271d8108646be6d302f65418f0d", f"candidate={sys.argv[2]}")
replace("home-assistant/amd64-hassio-supervisor", "home-assistant/aarch64-hassio-supervisor")
replace("sha256:be247623c9f3320e6586f1e018aea60ade924e07aaa5abdf09c7eafb633d5ebd",
        "sha256:1a567d5cbfa86851e502bf0b991a4f998c03167fce2413ae0c0075db443ce030")
text, count = re.subn(r'git archive "\$candidate" libre-glucose.*?(?=\necho "Candidate)',
                      'docker tag libre-glucose:smoke "$new"', text, flags=re.DOTALL)
assert count == 1
replace('.data.version == "2026.12.0"', '.data.version == "2026.12.0" and .data.arch == "aarch64"')
path.write_text(text)
PY
bash "$harness"
