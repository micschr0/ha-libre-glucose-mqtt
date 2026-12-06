#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
python3 - <<'PY'
import json
import subprocess
import tomllib

options = {
    "llu_email": "saved@example.test", "llu_password": "saved-password",
    "llu_region": "EU", "llu_timezone": "Europe/Berlin",
    "poll_interval_secs": 60, "client_id": "saved-id",
    "topic_prefix": "gluco-hub/saved", "glucose_unit": "mmol",
}
password = 'synthetic "quoted" \\ value\nwith café and 🔑\x7f'
account = {"name": "test-account", "email": "sample@example.test",
           "password": password, "region": "US", "timezone": "UTC", "patient_id": ""}
mqtt = {"host": "broker", "port": 1883,
        "username": "synthetic-user", "password": password}

def render(values, expected_status=0):
    result = subprocess.run(
        ["jq", "-ers", "-f", "libre-glucose/config.jq"],
        input=json.dumps(values) + "\n" + json.dumps(mqtt),
        capture_output=True, text=True, check=False,
    )
    assert (result.returncode == 0) == (expected_status == 0)
    if expected_status:
        assert password not in result.stderr
        if expected_status != 1:
            assert result.returncode == expected_status
            assert result.stderr == ""
        return None
    return tomllib.loads(result.stdout)

legacy = render(options)
assert legacy["source"]["llu"]["email"] == options["llu_email"]
assert legacy["source"]["llu"]["timezone"] == "Europe/Berlin"
assert legacy["state"]["dir"] == "/data/state"
assert legacy["sink"]["mqtt"]["client_id"] == "saved-id"
assert legacy["sink"]["mqtt"]["discovery_unit"] == "mmol"

for saved_fields in (options, options | {"llu_email": "", "llu_password": ""}):
    multi = render(saved_fields | {"llu_accounts": [account | {"name": ' "test-account"\t'}]})
    assert set(multi["source"]) == {"sources"}
    assert multi["source"]["sources"]["test-account"]["password"] == password
    assert "patient_id" not in multi["source"]["sources"]["test-account"]
    assert multi["sink"]["mqtt"]["password"] == password
    assert multi["sink"]["mqtt"]["broker_host"] == "broker"
    assert multi["sink"]["mqtt"]["broker_port"] == 1883
    assert multi["sink"]["mqtt"]["per_source"] is True
    assert multi["sink"]["mqtt"]["client_id"] == "saved-id"
    assert multi["sink"]["mqtt"]["discovery_unit"] == "mmol"

for saved_label in ('"test-account"', " 'test-account' ", " test-account "):
    render(options | {"llu_accounts": [account, account | {"name": saved_label}]}, expected_status=20)
for prefix in ("", "gluco-hub/+", "/gluco-hub", "gluco-hub/", "gluco\x00hub", "a" * 201):
    render(options | {"topic_prefix": prefix}, expected_status=21)
render(options | {"llu_accounts": [account | {"password": ""}]}, expected_status=1)
render(options | {"llu_accounts": [account | {"name": "bad/name"}]}, expected_status=1)
render(options | {"llu_email": "", "llu_password": ""}, expected_status=1)
print("OK: saved options, account selection, secret encoding and rejection")
PY
