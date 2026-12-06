#!/usr/bin/env bash
set -Eeuo pipefail
trap 'printf "QA assertion failed at line %s\n" "$LINENO" >&2' ERR
umask 077

store=https://github.com/micschr0/ha-libre-glucose-mqtt
app=f617d9ba_libre-glucose
baseline=6e4ed9267c06899c44cffbecfec3cc6b79660eb6
candidate=c4b6297b5df44271d8108646be6d302f65418f0d
version=2026.1206.0
image=ghcr.io/micschr0/libre-glucose
old="$image:2026.622.0"
new="$image:$version"
dev=ghcr.io/home-assistant/devcontainer:6-apps@sha256:9c08de75a4d91938dab76d44846a2d297d4ce92bf80024ff15a4f6dff766855e
supervisor=ghcr.io/home-assistant/amd64-hassio-supervisor:2026.12.0
mosquitto=ghcr.io/home-assistant/app-mosquitto:7.1.3
registry=docker.io/library/registry:3.1.3@sha256:29172d09b5bc18e830ee72cb587f969766f6305b479daacab52575e1bbc27469
scratch=$(mktemp -d)
lab=
cleanup() {
    local status=$?
    if [[ -n "$lab" ]]; then
    if ((status)); then
            docker exec "$lab" tail -n 40 /tmp/supervisor-qa.log || true
            docker exec "$lab" docker ps -a --format '{{.Names}} {{.Image}} {{.Status}}' || true
            docker exec "$lab" docker inspect -f '{{json .State.Health}}' "app_$app" || true
            docker exec "$lab" docker logs "app_$app" 2>&1 |
                grep -Ei 'fatal:|error|nginx|mqtt connected|s6-' | tail -35 || true
            sudo journalctl -k --no-pager -g "profile=\"$app\"" -n 30 || true
        fi
        docker rm -fv "$lab" >/dev/null || true
    fi
    rm -rf -- "$scratch"
}
trap cleanup EXIT

inner() { docker exec "$lab" docker "$@"; }
ha() { docker exec "$lab" ha "$@"; }
api() {
    # shellcheck disable=SC2016
    docker exec -i "$lab" docker exec -i hassio_cli sh -ec '
        endpoint=$1
        shift
        curl -sS --max-time 60 -H "Authorization: Bearer $SUPERVISOR_TOKEN" \
            -H "Content-Type: application/json" "http://supervisor/$endpoint" "$@"
    ' sh "$@"
}
save_options() {
    local defaults
    defaults=$(ha apps info "$app" --raw-json | jq -ce '
        if .result == "ok" and (.data.options | type == "object")
        then .data.options else error(.message // "Missing options from Supervisor") end')
    jq -ce --argjson defaults "$defaults" '{options: ($defaults + .)}' |
        api "addons/$app/options" --data-binary @- |
        jq -e 'if .result == "ok" then true else error(.message) end'
}
retry() {
    for _ in {1..60}; do
        if "$@" >/dev/null 2>&1; then return; fi
        sleep 4
    done
    "$@"
}

git show "$baseline:libre-glucose/config.yaml" | grep -Fx 'version: "2026.622.0"'
git show "$candidate:libre-glucose/config.yaml" | grep -Fx "version: \"$version\""
git init -q --bare --initial-branch=main "$scratch/store.git"
git --git-dir="$scratch/store.git" fetch "$(pwd)" "$baseline:refs/heads/main" "$candidate:refs/heads/candidate"
git archive "$candidate" libre-glucose | tar -xf - -C "$scratch"
docker build --platform linux/amd64 --build-arg BUILD_ARCH=amd64 \
    --build-arg "BUILD_VERSION=$version" --label "org.opencontainers.image.revision=$candidate" \
    -t "$new" "$scratch/libre-glucose"
echo "Candidate $candidate, $new"

lab=$(docker create --privileged --network bridge -e SUPERVISOR_CHANNEL=stable \
    --volume /var/lib/docker --volume /var/lib/containerd --volume /mnt/supervisor --tmpfs /tmp "$dev")
docker inspect "$lab" | jq -e '.[0] | (.HostConfig.PortBindings | length == 0) and all(.Mounts[]; .Type != "bind")' >/dev/null
docker start "$lab" >/dev/null
echo 'Waiting for the nested Docker daemon.'
retry docker exec "$lab" systemctl is-active --quiet docker
inner pull "$supervisor@sha256:be247623c9f3320e6586f1e018aea60ade924e07aaa5abdf09c7eafb633d5ebd"
inner tag "$supervisor@sha256:be247623c9f3320e6586f1e018aea60ade924e07aaa5abdf09c7eafb633d5ebd" "$supervisor"
tar -cf - -C "$scratch" store.git | docker exec -i "$lab" tar -xf - -C /mnt/supervisor
test "$(docker exec "$lab" git --git-dir=/mnt/supervisor/store.git rev-parse HEAD)" = "$baseline"
docker cp "$lab:/usr/bin/supervisor_run" "$scratch/supervisor-run.sh"
python3 - "$scratch/supervisor-run.sh" "$store" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
anchor = "        -e SUPERVISOR_NAME=hassio_supervisor \\\n"
assert text.count(anchor) == 1
path.write_text(text.replace(anchor, anchor +
    "        -e GIT_CONFIG_COUNT=1 \\\n"
    "        -e GIT_CONFIG_KEY_0=url.file:///data/store.git.insteadOf \\\n"
    f"        -e GIT_CONFIG_VALUE_0={sys.argv[2]} \\\n"))
PY
docker exec -i "$lab" tee /tmp/supervisor-run.sh <"$scratch/supervisor-run.sh" >/dev/null
docker exec -d "$lab" bash -c 'bash /tmp/supervisor-run.sh >/tmp/supervisor-qa.log 2>&1'
echo 'Waiting for the pinned Supervisor.'
supervisor_ready() {
    ha supervisor info --raw-json | jq -e '.result == "ok" and .data.version == "2026.12.0"'
}
retry supervisor_ready
ha supervisor info --raw-json | jq -r '.data | "Supervisor " + .version + " (" + .arch + ")"'

api store/repositories --data-binary "{\"repository\":\"$store\"}" | jq -e '.result == "ok"'
assert_store() {
    api store | jq -e --arg store "$store" --arg app "$app" --arg version "$1" '
      .result == "ok" and any(.data.repositories[]; .source == $store and .slug == "f617d9ba")
      and any(.data.addons[]; .slug == $app and .version_latest == $version)'
    test "$(inner exec hassio_supervisor git -C /data/apps/git/f617d9ba rev-parse HEAD)" = "$2"
}
assert_store 2026.622.0 "$baseline"
ha apps install core_mosquitto --no-progress
inner image inspect "$mosquitto" --format '{{json .RepoDigests}}' |
    jq -e 'any(.[]; endswith("sha256:f126117ec9499f6b872f746255d68a7b44398ac1181dae47cc5ef39d2ffefcc1"))'
ha apps start core_mosquitto --no-progress
retry docker exec "$lab" bash -c ': </dev/tcp/127.0.0.1/1883'

# Keep registry access for the Supervisor itself; apps can only reach bridge peers.
test "$(inner network inspect -f '{{index .Options "com.docker.network.bridge.name"}}' hassio)" = hassio
supervisor_ipv4=$(inner inspect -f '{{.NetworkSettings.Networks.hassio.IPAddress}}' hassio_supervisor)
supervisor_ipv6=$(inner inspect -f '{{.NetworkSettings.Networks.hassio.GlobalIPv6Address}}' hassio_supervisor)
test "$supervisor_ipv4" = 172.30.32.2
docker exec "$lab" iptables -I DOCKER-USER -i hassio '!' -s "$supervisor_ipv4" '!' -o hassio -j REJECT
if [[ -n "$supervisor_ipv6" ]]; then
    docker exec "$lab" ip6tables -I DOCKER-USER -i hassio '!' -s "$supervisor_ipv6" '!' -o hassio -j REJECT
else
    docker exec "$lab" ip6tables -I DOCKER-USER -i hassio '!' -o hassio -j REJECT
fi
ha apps install "$app" --no-progress
inner image inspect "$old" --format '{{json .RepoDigests}}' |
    jq -e 'any(.[]; endswith("sha256:80fc7b1f93ad436d27934819155740923bcffb6bed1146af63e54ad3681b9ef8"))'

save_options <<'JSON'
{"llu_email":"fixture@example.com","llu_password":"synthetic-only","llu_region":"EU","llu_timezone":"Europe/Berlin","client_id":"test-upgrade","glucose_unit":"mmol","topic_prefix":"gluco-hub/qa","log_level":"debug"}
JSON
app_data="/mnt/supervisor/apps/data/$app"
docker exec "$lab" test -d "$app_data"
docker exec "$lab" bash -ec 'mkdir -p "$1/state"; printf "synthetic-persistence\n" >"$1/state/upgrade-marker"' bash "$app_data"
ha apps info "$app" --raw-json | jq -Se '.data.options | objects' >"$scratch/options-before.json"
ha backups new --name libre-qa-baseline --app "$app" --no-progress --raw-json |
    jq -e 'select(.result == "ok") | .data.slug | strings'

# Only the disposable lab's Docker daemon resolves GHCR to this private registry.
# The images and Store manifest keep their original names.
registry_ip=172.24.99.2
inner network create --internal --subnet 172.24.99.0/28 qa-registry
mkdir "$scratch/registry"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=ghcr.io \
    -addext "subjectAltName=DNS:ghcr.io,IP:$registry_ip" -keyout "$scratch/registry/key.pem" \
    -out "$scratch/registry/cert.pem" 2>/dev/null
tar -cf - -C "$scratch" registry | docker exec -i "$lab" tar -xf - -C /tmp
docker exec "$lab" install -D /tmp/registry/cert.pem /etc/docker/certs.d/ghcr.io/ca.crt
docker exec "$lab" install -D /tmp/registry/cert.pem "/etc/docker/certs.d/$registry_ip/ca.crt"
inner run -d --name qa-registry --network qa-registry --ip "$registry_ip" \
    -v /tmp/registry:/certs:ro -e REGISTRY_HTTP_ADDR=:443 \
    -e REGISTRY_HTTP_TLS_CERTIFICATE=/certs/cert.pem -e REGISTRY_HTTP_TLS_KEY=/certs/key.pem "$registry" >/dev/null
retry docker exec "$lab" curl --cacert /tmp/registry/cert.pem -fsS "https://$registry_ip/v2/"
docker save "$new" | docker exec -i "$lab" docker load
candidate_id=$(inner image inspect --format '{{.Id}}' "$new")
inner image inspect "$new" --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' | grep -Fx "$candidate"
echo "Candidate in the Supervisor daemon: $candidate_id"
fixture_image="$registry_ip/${new#ghcr.io/}"
inner tag "$new" "$fixture_image"
inner push "$fixture_image"
docker exec "$lab" bash -ec 'printf "%s ghcr.io\n" "$1" >>/etc/hosts' bash "$registry_ip"
test "$(docker exec "$lab" curl --cacert /tmp/registry/cert.pem -fsS -o /dev/null -w '%{remote_ip}' https://ghcr.io/v2/)" = "$registry_ip"
retry inner pull "$new"
inner image inspect "$new" --format '{{.Id}}' | grep -Fx "$candidate_id"

docker exec "$lab" git --git-dir=/mnt/supervisor/store.git update-ref refs/heads/main "$candidate"
ha store reload
assert_store "$version" "$candidate"
ha apps info "$app" --raw-json | jq -e --arg version "$version" '.data | .update_available and .version_latest == $version'
ha apps update "$app" --no-progress
start_app() {
    api "addons/$app/start" --max-time 150 -X POST |
        jq -e 'if .result == "ok" then true else error(.message) end'
}
start_app
healthy() {
    test "$(inner inspect --format '{{.State.Health.Status}}' "app_$app")" = healthy
}
broker_connected() {
    inner logs "app_$app" 2>&1 | grep -F 'mqtt connected' >/dev/null
}
retry healthy
retry broker_connected
inner inspect --format '{{.Image}}' "app_$app" | grep -Fx "$candidate_id"
inner inspect --format '{{.AppArmorProfile}}' "app_$app" | grep -Fx "$app"
sudo grep -Fx "$app (enforce)" /sys/kernel/security/apparmor/profiles
ha apps info "$app" --raw-json | jq -Se '.data.options | objects' >"$scratch/options-after.json"
cmp "$scratch/options-before.json" "$scratch/options-after.json"
test "$(inner exec "app_$app" cat /data/state/upgrade-marker)" = synthetic-persistence
echo "PASS: same-ID Supervisor upgrade from 2026.622.0 to $version with preserved options, state and exact candidate image."

# After recording the upgrade, re-install into an empty disposable app data directory.
ha apps uninstall "$app" --no-progress
ha apps install "$app" --no-progress
save_options <<'JSON'
{"llu_accounts":[{"name":" \"fixture\" ","email":"new@example.com","password":"synthetic-only","region":"EU","timezone":"UTC"}],"log_level":"debug"}
JSON
start_app
retry healthy
retry broker_connected
inner inspect --format '{{.Image}}' "app_$app" | grep -Fx "$candidate_id"
inner inspect --format '{{.AppArmorProfile}}' "app_$app" | grep -Fx "$app"
inner exec "app_$app" test ! -e /data/state/upgrade-marker
app_ip=$(inner inspect -f '{{.NetworkSettings.Networks.hassio.IPAddress}}' "app_$app")
test "$(inner exec hassio_supervisor curl -fsS "http://$app_ip:8080/healthz" | jq -r .status)" = ok
inner exec hassio_supervisor curl -sSN -D - --max-time 25 "http://$app_ip:8080/clock/events" >"$scratch/events" ||
    [[ $? == 28 ]]
grep -qi '^content-type: text/event-stream' "$scratch/events"
grep -q '^:' "$scratch/events"
echo "PASS: fresh Supervisor install, multi-account startup and Ingress peer reachability with $app."
