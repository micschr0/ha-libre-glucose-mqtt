#!/usr/bin/env bash
set -euo pipefail

image=${1:?usage: smoke-image.sh IMAGE}
name="libre-glucose-smoke-$$"
tmp=$(mktemp -d)
security=()
if [[ -n ${SMOKE_APPARMOR:-} ]]; then
    security=(--security-opt "apparmor=$SMOKE_APPARMOR")
fi
trap 'docker rm -f "$name-app" "$name-peer" >/dev/null 2>&1 || true
      docker network rm "$name" >/dev/null 2>&1 || true
      rm -rf "$tmp"' EXIT

# HA's documented proxy address is needed to exercise the shipped ACL.
# An internal network also prevents any requests to real LibreLink Up.
docker network create --internal --subnet 172.30.32.0/28 "$name" >/dev/null
cat >"$tmp/supervisor.conf" <<'NGINX'
user nobody nogroup;
daemon off;
pid /tmp/fixture.pid;
error_log stderr crit;
events {}
http {
    access_log off;
    client_body_temp_path /tmp/client;
    proxy_temp_path /tmp/proxy;
    fastcgi_temp_path /tmp/fastcgi;
    uwsgi_temp_path /tmp/uwsgi;
    scgi_temp_path /tmp/scgi;
    server {
        listen 80;
        location = /services/mqtt {
            alias /tmp/mqtt.json;
            default_type application/json;
        }
    }
}
NGINX
cat >"$tmp/mqtt.json" <<'JSON'
{"result":"ok","data":{"host":"172.30.32.2","port":1883,"ssl":false,"username":"synthetic-user","password":"synthetic \"quoted\" \\ password"}}
JSON
docker run -d --name "$name-peer" --network "$name" --ip 172.30.32.2 \
    --mount "type=bind,source=$tmp/supervisor.conf,target=/etc/nginx/nginx.conf,readonly" \
    --mount "type=bind,source=$tmp/mqtt.json,target=/tmp/mqtt.json,readonly" \
    --entrypoint /usr/sbin/nginx "$image" -e stderr -c /etc/nginx/nginx.conf >/dev/null

mkdir "$tmp/data" "$tmp/data/state"
printf 'saved-state\n' >"$tmp/data/state/upgrade-marker"
cat >"$tmp/data/options.json" <<'JSON'
{
  "llu_email": "saved@example.com", "llu_password": "synthetic-old-password",
  "llu_region": "EU", "llu_timezone": "Europe/Berlin",
  "client_id": "saved-id", "glucose_unit": "mmol", "poll_interval_secs": 60,
  "topic_prefix": "gluco-hub/saved", "log_level": "error"
}
JSON

launch() {
    docker run -d --name "$name-app" --network "$name" --ip 172.30.32.3 \
        --health-start-interval 1s \
        --tmpfs /tmp --mount "type=bind,source=$tmp/data,target=/data" \
        -e SUPERVISOR_API=http://172.30.32.2 -e SUPERVISOR_TOKEN=synthetic-token \
        "${security[@]}" \
        "$image" >/dev/null
}

start() {
    launch
    for _ in {1..30}; do
        if [[ $(docker inspect --format '{{.State.Health.Status}}' "$name-app") == healthy ]] &&
            docker exec "$name-peer" curl --noproxy '*' -fsS --max-time 1 \
            http://172.30.32.3:8080/healthz >/dev/null 2>&1; then
            return
        fi
        if [[ $(docker inspect --format '{{.State.Running}}' "$name-app") == false ]]; then
            break
        fi
        sleep 1
    done
    docker exec "$name-peer" curl --noproxy '*' -sS --max-time 2 \
        -o /dev/null -w 'Ingress health HTTP %{http_code}\n' http://172.30.32.3:8080/healthz >&2 || true
    docker logs "$name-peer" >&2
    docker logs "$name-app" >&2
    return 1
}

start
docker exec "$name-peer" curl --noproxy '*' -fsS http://172.30.32.3:8080/ >"$tmp/clock.html"
grep -q -F 'clockUrl' "$tmp/clock.html"
docker exec "$name-peer" curl --noproxy '*' -fsS http://172.30.32.3:8080/clock/history >/dev/null
docker exec "$name-peer" curl --noproxy '*' -sN -D - --max-time 3 \
    http://172.30.32.3:8080/clock/events >"$tmp/sse" || [[ $? == 28 ]]
grep -qi '^content-type: text/event-stream' "$tmp/sse"
test "$(docker exec "$name-app" curl --noproxy '*' -s -o /dev/null -w '%{http_code}' \
    http://127.0.0.1:8080/)" = 403
if docker exec "$name-peer" curl --noproxy '*' -s --max-time 2 http://172.30.32.3:8081/healthz >/dev/null; then
    echo "The backend is reachable from outside the app" >&2
    exit 1
fi
docker exec "$name-app" curl --noproxy '*' -fsS http://127.0.0.1:8081/healthz >/dev/null
docker stop "$name-app" >/dev/null
docker logs "$name-app" >"$tmp/legacy.log" 2>&1
docker rm "$name-app" >/dev/null

# Retain the state but replace the options with a multi-account-only setup.
jq '.llu_email = "" | .llu_password = "" | .llu_accounts = [
    {name:"synthetic-home",email:"multi@example.com",password:"synthetic \"account\" \\ password",region:"EU",timezone:"UTC"}
]' "$tmp/data/options.json" >"$tmp/options.json"
mv "$tmp/options.json" "$tmp/data/options.json"
start
test "$(cat "$tmp/data/state/upgrade-marker")" = saved-state
find_runtime_config() {
    if [[ -z ${SMOKE_APPARMOR:-} ]]; then
        docker exec "$name-app" find /tmp -maxdepth 1 -name 'gluco-hub*' -print
    else
        # Inspect the live mount from the host without giving the app directory access.
        local pid
        pid=$(docker inspect --format '{{.State.Pid}}' "$name-app")
        sudo -n find "/proc/$pid/root/tmp" -maxdepth 1 -name 'gluco-hub*' -print
    fi
}
runtime_config=$(find_runtime_config)
if [[ -n "$runtime_config" ]]; then
    echo "Temporary gluco-hub configuration remained on disk" >&2
    exit 1
fi
docker exec "$name-app" touch /tmp/gluco-hub.smoke-fixture
runtime_config=$(find_runtime_config)
[[ "$runtime_config" == */gluco-hub.smoke-fixture ]]
docker exec "$name-app" rm /tmp/gluco-hub.smoke-fixture
docker logs "$name-app" >"$tmp/final.log" 2>&1
docker rm -f "$name-app" >/dev/null

expect_failure() {
    local message=$1 log=$2
    launch
    test "$(timeout 20 docker wait "$name-app")" = 1
    docker logs "$name-app" >"$tmp/$log.log" 2>&1
    grep -q -F "$message" "$tmp/$log.log"
    docker rm "$name-app" >/dev/null
}

jq '.topic_prefix = "synthetic-prefix\u0000value"' "$tmp/data/options.json" >"$tmp/options.json"
mv "$tmp/options.json" "$tmp/data/options.json"
expect_failure 'Invalid topic_prefix.' bad-prefix

jq '.topic_prefix = "gluco-hub/saved" | .llu_accounts += [.llu_accounts[0]]' \
    "$tmp/data/options.json" >"$tmp/options.json"
mv "$tmp/options.json" "$tmp/data/options.json"
expect_failure 'Duplicate source name in llu_accounts[].name.' duplicate

docker stop "$name-peer" >/dev/null
expect_failure 'MQTT service unavailable' no-mqtt
if grep -Eq 'synthetic-old-password|synthetic .*password|synthetic-token' "$tmp/"*.log; then
    echo "Synthetic credentials leaked into logs" >&2
    exit 1
fi
if grep -Eq 'synthetic-prefix|synthetic-home' "$tmp/bad-prefix.log" "$tmp/duplicate.log"; then
    echo "The option diagnostics logged synthetic option values" >&2
    exit 1
fi
echo "OK: full launcher, saved state, account modes, invalid options, missing MQTT, Ingress ACL, Clock View and SSE"
