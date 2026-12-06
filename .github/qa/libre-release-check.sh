#!/usr/bin/env bash
set -euo pipefail

arch=${1:?pass the architecture}
phase=${2:?pass candidate or published}
store_commit=${3:-}
index=${4:-}
candidate=8e249c8145b3bfd78a98bd91f2d2317277c3edde
baseline=19972d633c53a641766272147920a9c08e69d2ad
version=2026.1206.1
case "$arch" in
    amd64) host=x86_64; ha_arch=amd64 ;;
    arm64) host=aarch64; ha_arch=aarch64 ;;
    *) exit 2 ;;
esac
test "$(uname -m)" = "$host"
case "$phase" in
    candidate) test -z "$store_commit$index" ;;
    published)
        [[ "$store_commit" =~ ^[0-9a-f]{40}$ && "$index" =~ ^sha256:[0-9a-f]{64}$ ]]
        test "$(git ls-remote --heads origin main | cut -f1)" = "$store_commit"
        git merge-base --is-ancestor "$candidate" "$store_commit"
        git diff --exit-code "$candidate" "$store_commit" -- libre-glucose
        ;;
    *) exit 2 ;;
esac

# Adapt the exact same-ID QA harness used for the previous release.
harness=$(mktemp)
trap 'rm -f -- "$harness"' EXIT
git show 23a813692cf6f5adadc6e050c2a6afe95a2c2c6e:.github/qa/libre-supervisor.sh >"$harness"
python3 - "$harness" "$arch" "$ha_arch" "$phase" "$candidate" "$baseline" "$version" "$store_commit" "$index" <<'PY'
from pathlib import Path
import re
import sys

file, arch, ha_arch, phase, candidate, baseline, version, store_commit, index = sys.argv[1:]
path = Path(file)
text = path.read_text()

def replace(old, new, count=1):
    global text
    assert text.count(old) == count, old
    text = text.replace(old, new)

replace("baseline=6e4ed9267c06899c44cffbecfec3cc6b79660eb6", f"baseline={baseline}")
replace("candidate=c4b6297b5df44271d8108646be6d302f65418f0d", f"candidate={candidate}")
replace("version=2026.1206.0", f"version={version}")
replace("2026.622.0", "2026.1206.0", count=4)
replace("sha256:80fc7b1f93ad436d27934819155740923bcffb6bed1146af63e54ad3681b9ef8",
        "sha256:84ca7f4179aa706e247948d9882e91e6190f1ced3e46ea2cbc8b380571d93bbc")
replace("docker build --platform linux/amd64 --build-arg BUILD_ARCH=amd64",
        f"docker build --platform linux/{arch} --build-arg BUILD_ARCH={ha_arch}")
replace('.data.version == "2026.12.0"', f'.data.version == "2026.12.0" and .data.arch == "{ha_arch}"')
if arch == "arm64":
    replace("home-assistant/amd64-hassio-supervisor", "home-assistant/aarch64-hassio-supervisor")
    replace("sha256:be247623c9f3320e6586f1e018aea60ade924e07aaa5abdf09c7eafb633d5ebd",
            "sha256:1a567d5cbfa86851e502bf0b991a4f998c03167fce2413ae0c0075db443ce030", count=2)

replace('"topic_prefix":"gluco-hub/qa","log_level":"debug"', '"topic_prefix":"gluco-hub/qa","log_level":"info"')
replace('            docker exec "$lab" tail -n 40 /tmp/supervisor-qa.log || true\n', "")
text, count = re.subn(r'            docker exec "\$lab" docker logs "app_\$app" 2>&1 \|\n.*?\n', "", text)
assert count == 1
functions = re.search(r'^start_app\(\) \{.*?^broker_connected\(\) \{.*?^\}\n', text, flags=re.MULTILINE | re.DOTALL)
assert functions is not None
launch = functions.group()
replace(launch, 'start_app\n')
replace('ha apps install "$app" --no-progress\ninner image inspect "$old"', launch.replace('}\nstart_app\nhealthy()', '}\nhealthy()') +
        'ha apps install "$app" --no-progress\ninner image inspect "$old"')
replace('retry broker_connected\n', '''retry broker_connected
inner logs "app_$app" >"$scratch/app.log" 2>&1
if grep -Eq 'synthetic-only|fixture@example.com|new@example.com' "$scratch/app.log"; then
    echo "Synthetic credentials appeared in app logs" >&2
    exit 1
fi
''', count=2)
replace('ha backups new --name libre-qa-baseline', '''docker exec "$lab" mkdir -p "$app_data/state/dlq"
docker exec -i "$lab" tee "$app_data/state/dlq/mqtt.jsonl" >/dev/null <<'JSON'
{"v":1,"reading":{"patient_id":"synthetic-patient","source_id":"llu","timestamp":"2026-12-01T10:00:00.123456Z","glucose":125.0,"trend":"Flat"}}
JSON
start_app
retry healthy
retry broker_connected
inner logs "app_$app" >"$scratch/old-app.log" 2>&1
grep -qF 'dlq: loaded persisted entries' "$scratch/old-app.log"
queue_before=$(inner exec "app_$app" sha256sum /data/state/dlq/mqtt.jsonl)
echo 'Published baseline started and loaded the synthetic legacy queue.'
ha apps stop "$app" --no-progress
ha backups new --name libre-qa-baseline''')
replace('test "$(inner exec "app_$app" cat /data/state/upgrade-marker)" = synthetic-persistence',
        '''test "$(inner exec "app_$app" cat /data/state/upgrade-marker)" = synthetic-persistence
grep -qF 'dlq: loaded persisted entries' "$scratch/app.log"
test "$(inner exec "app_$app" sha256sum /data/state/dlq/mqtt.jsonl)" = "$queue_before"
echo 'Candidate loaded the same legacy queue without changing it.' ''')

if phase == "candidate":
    replace('echo "Candidate $candidate, $new"', '''echo "Candidate $candidate, $new"
docker run --rm --network none --entrypoint /usr/bin/dpkg-query "$new" \\
    -W -f='${binary:Package}\\t${Version}\\n' libssl3t64 openssl openssl-provider-legacy login.defs passwd''')
else:
    text, count = re.subn(r'^registry=.*\n', '', text, flags=re.MULTILINE)
    assert count == 1
    text, count = re.subn(r'git archive "\$candidate" libre-glucose.*?(?=\nlab=)', '', text, flags=re.DOTALL)
    assert count == 1
    # Keep the temporary baseline rewrite on the lab's writable data volume.
    replace(r'''    "        -e GIT_CONFIG_COUNT=1 \\\n"
    "        -e GIT_CONFIG_KEY_0=url.file:///data/store.git.insteadOf \\\n"
    f"        -e GIT_CONFIG_VALUE_0={sys.argv[2]} \\\n"))''',
            r'''    "        -e GIT_CONFIG_GLOBAL=/data/qa-gitconfig \\\n"))''')
    replace('docker exec -i "$lab" tee /tmp/supervisor-run.sh',
            '''docker exec "$lab" git config --file /mnt/supervisor/qa-gitconfig url.file:///data/store.git.insteadOf "$store"
docker exec -i "$lab" tee /tmp/supervisor-run.sh''')
    text, count = re.subn(r'# Only the disposable lab.s Docker daemon.*?(?=\nha store reload)',
        '''docker exec "$lab" git config --file /mnt/supervisor/qa-gitconfig --unset url.file:///data/store.git.insteadOf
test "$(inner exec hassio_supervisor git -C /data/apps/git/f617d9ba remote get-url origin)" = "$store"
''', text, flags=re.DOTALL)
    assert count == 1
    replace('assert_store "$version" "$candidate"', f'assert_store "$version" "{store_commit}"')
    replace('ha apps update "$app" --no-progress', f'''ha apps update "$app" --no-progress
inner image inspect "$new" --format '{{{{json .RepoDigests}}}}' |
    jq -e --arg ref "$image@{index}" 'index($ref) != null'
candidate_id=$(inner image inspect --format '{{{{.Id}}}}' "$new")
inner image inspect "$new" --format '{{{{index .Config.Labels "org.opencontainers.image.revision"}}}}' | grep -Fx "$candidate"
echo "Public store {store_commit} pulled {index} for $candidate."''')

path.write_text(text)
PY
if [[ "$phase" == published ]]; then
    git show 0c4f8d2dd8cfb234ad72d612e9af4c6a52dbe3f0:.github/qa/libre-supervisor.sh |
        sed -n '/^docker exec -i "\$lab" docker exec -i homeassistant python3/,$p' >>"$harness"
fi
bash "$harness"
