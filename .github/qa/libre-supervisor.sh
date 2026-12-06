#!/usr/bin/env bash
set -Eeuo pipefail
trap 'printf "QA assertion failed at line %s\n" "$LINENO" >&2' ERR
umask 077

store=https://github.com/micschr0/ha-libre-glucose-mqtt
app=f617d9ba_libre-glucose
candidate=c4b6297b5df44271d8108646be6d302f65418f0d
store_commit=${1:?pass the verified merge commit}
published_index=${2:?pass the verified index digest}
version=2026.1206.0
image=ghcr.io/micschr0/libre-glucose
new="$image:$version"
dev=ghcr.io/home-assistant/devcontainer:6-apps@sha256:9c08de75a4d91938dab76d44846a2d297d4ce92bf80024ff15a4f6dff766855e
supervisor=ghcr.io/home-assistant/amd64-hassio-supervisor:2026.12.0
mosquitto=ghcr.io/home-assistant/app-mosquitto:7.1.3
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

git merge-base --is-ancestor "$candidate" "$store_commit"
git show "$store_commit:libre-glucose/config.yaml" | grep -Fx "version: \"$version\""

lab=$(docker create --privileged --network bridge -e SUPERVISOR_CHANNEL=stable \
    --volume /var/lib/docker --volume /var/lib/containerd --volume /mnt/supervisor --tmpfs /tmp "$dev")
docker inspect "$lab" | jq -e '.[0] | (.HostConfig.PortBindings | length == 0) and all(.Mounts[]; .Type != "bind")' >/dev/null
docker start "$lab" >/dev/null
echo 'Waiting for the nested Docker daemon.'
retry docker exec "$lab" systemctl is-active --quiet docker
inner pull "$supervisor@sha256:be247623c9f3320e6586f1e018aea60ade924e07aaa5abdf09c7eafb633d5ebd"
inner tag "$supervisor@sha256:be247623c9f3320e6586f1e018aea60ade924e07aaa5abdf09c7eafb633d5ebd" "$supervisor"
docker exec -d "$lab" bash -c '/usr/bin/supervisor_run >/tmp/supervisor-qa.log 2>&1'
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
assert_store "$version" "$store_commit"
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
inner image inspect "$new" --format '{{json .RepoDigests}}' |
    jq -e --arg ref "$image@$published_index" 'index($ref) != null'
candidate_id=$(inner image inspect --format '{{.Id}}' "$new")
inner image inspect "$new" --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' | grep -Fx "$candidate"
ha apps info "$app" --raw-json |
    jq -e --arg version "$version" '.data | .version == $version and .version_latest == $version'

start_app() {
    api "addons/$app/start" --max-time 150 -X POST |
        jq -e 'if .result == "ok" then true else error(.message) end'
}
healthy() {
    test "$(inner inspect --format '{{.State.Health.Status}}' "app_$app")" = healthy
}
broker_connected() {
    inner logs "app_$app" 2>&1 | grep -F 'mqtt connected' >/dev/null
}
save_options <<'JSON'
{"llu_accounts":[{"name":" \"fixture\" ","email":"new@example.com","password":"synthetic-only","region":"EU","timezone":"UTC"}],"log_level":"debug"}
JSON
start_app
retry healthy
retry broker_connected
inner inspect --format '{{.Image}}' "app_$app" | grep -Fx "$candidate_id"
inner inspect --format '{{.AppArmorProfile}}' "app_$app" | grep -Fx "$app"
sudo grep -Fx "$app (enforce)" /sys/kernel/security/apparmor/profiles
app_ip=$(inner inspect -f '{{.NetworkSettings.Networks.hassio.IPAddress}}' "app_$app")
test "$(inner exec hassio_supervisor curl -fsS "http://$app_ip:8080/healthz" | jq -r .status)" = ok
inner exec hassio_supervisor curl -sSN -D - --max-time 25 "http://$app_ip:8080/clock/events" >"$scratch/events" ||
    [[ $? == 28 ]]
grep -qi '^content-type: text/event-stream' "$scratch/events"
grep -q '^:' "$scratch/events"
echo "PASS: public store $store_commit installed $app $version from $image@$published_index; AppArmor, MQTT and Ingress peer SSE passed."

docker exec -i "$lab" docker exec -i homeassistant python3 - "$app" <<'PY'
import asyncio
import sys

from aiohttp import ClientSession, ClientTimeout


async def check_ingress():
    app = sys.argv[1]
    # Core under Supervisor 2026.12 serves on port 80; 8123 is a legacy redirect.
    client_id = "http://127.0.0.1/"
    async with ClientSession(client_id, timeout=ClientTimeout(total=30)) as client:
        async with client.post("/api/onboarding/users", json={
            "name": "Disposable QA",
            "username": "libre-qa",
            "password": "synthetic-only",
            "client_id": client_id,
            "language": "en",
        }, raise_for_status=True) as response:
            code = (await response.json())["auth_code"]
        async with client.post("/auth/token", data={
            "grant_type": "authorization_code", "code": code, "client_id": client_id,
        }, raise_for_status=True) as response:
            token = (await response.json())["access_token"]

        async with client.ws_connect("/api/websocket") as ws:
            assert (await ws.receive_json())["type"] == "auth_required"
            await ws.send_json({"type": "auth", "access_token": token})
            assert (await ws.receive_json())["type"] == "auth_ok"
            for id_, action in enumerate(("info", "session"), start=1):
                await ws.send_json({"id": id_, "type": f"supervisor/ingress/{action}", "slug": app})
                result = await ws.receive_json()
                assert result["success"], (action, result.get("error", {}).get("code"))
                if action == "info":
                    path = result["result"]["ingress_url"].rstrip("/") + "/clock/events"
                else:
                    cookie = result["result"]["session"]

        assert path.startswith("/api/hassio_ingress/")
        async with client.get(path, allow_redirects=False) as response:
            assert response.status == 401, response.status
        # Send the browser cookie explicitly on this loopback test client.
        async with client.get(path, headers={"Cookie": f"ingress_session={cookie}"}, allow_redirects=False) as response:
            assert response.status == 200, response.status
            assert response.content_type == "text/event-stream", response.content_type
            assert (await response.content.readline()).startswith(b":")
    print("PASS: real Core sign-in and Supervisor ingress session returned SSE; no session returned 401.")


asyncio.run(check_ingress())
PY
