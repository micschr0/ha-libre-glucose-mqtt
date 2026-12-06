#!/command/with-contenv bashio
# shellcheck shell=bash
set -euo pipefail

# Read the registered service without creating a Bashio cache of its credentials.
if ! mqtt=$(__BASHIO_LOG_LEVEL=0 bashio::api.supervisor GET /services/mqtt false 2>/dev/null); then
    bashio::exit.nok "MQTT service unavailable. Start the Mosquitto broker app first."
fi

umask 077
mkdir -p /data/state

# The binary needs a regular TOML file. Unlink it before writing any secrets
# and keep it open on tmpfs for the preflight and final exec.
config=$(mktemp /tmp/gluco-hub.XXXXXX)
exec 3<>"${config}"
rm -- "${config}"

if ! printf '%s\n' "${mqtt}" | jq -ers -f /etc/gluco-hub/config.jq /data/options.json - >&3 2>/dev/null; then
    bashio::exit.nok "Invalid app options or MQTT service configuration. Check credentials, account names and broker settings."
fi
unset mqtt SUPERVISOR_TOKEN HASSIO_TOKEN

export GLUCO_HUB_LOG_PRETTY=1
export RUST_LOG
RUST_LOG=$(jq -er '.log_level // "info"' /data/options.json)

if ! /usr/local/bin/gluco-hub --config /proc/self/fd/3 check-config >/dev/null 2>&1; then
    bashio::exit.nok "gluco-hub rejected the configuration. Check the app options and MQTT service."
fi
exec /usr/local/bin/gluco-hub --config /proc/self/fd/3 run
