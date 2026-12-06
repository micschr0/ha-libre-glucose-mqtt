# Encode strings as TOML basic strings (JSON also escapes the other controls).
def toml:
  tojson | gsub("\u007f"; "\\u007f");

def nonempty_string:
  type == "string" and length > 0;

def source_label:
  # Older launchers inserted saved labels directly into TOML table names.
  gsub("\\A[ \t]+|[ \t]+\\z"; "")
  | sub("\\A(?<quote>[\"'])(?<label>[A-Za-z0-9_-]+)\\k<quote>\\z"; .label);

def fields:
  to_entries[] | select(.value != null and .value != "") | "\(.key) = \(.value | toml)";

def account:
  if (.email | nonempty_string) and (.password | nonempty_string) then
    {email, password, region, timezone, patient_id, version} | fields
  else
    error("missing LibreLink Up credentials")
  end;

.[0] as $options
| .[1] as $mqtt
| ($options.llu_accounts // []) as $saved_accounts
| if length != 2 or ($options | type) != "object" or ($mqtt | type) != "object" or
     ($saved_accounts | type) != "array" or ($mqtt.host | nonempty_string | not) or
     ($mqtt.port | type) != "number"
  then error("invalid options or MQTT service")
  elif ($options.topic_prefix | (nonempty_string and length <= 200 and
       (index("\u0000") == null) and
       (test("[+#]|\\A/|/\\z") | not)) | not)
  then "" | halt_error(21)
  else
    ($saved_accounts | map(.name |= if type == "string" then source_label else . end)) as $accounts
    | "[http]",
    "bind = \"127.0.0.1:8081\"",
    "[state]",
    "dir = \"/data/state\"",
    "[poller]",
    "interval_secs = \($options.poll_interval_secs | toml)",
    "[sink.mqtt]",
    ({
      broker_host: $mqtt.host, broker_port: $mqtt.port,
      username: $mqtt.username, password: $mqtt.password, tls: ($mqtt.ssl // false),
      client_id: $options.client_id, topic_prefix: $options.topic_prefix,
      discovery_enabled: true, discovery_prefix: "homeassistant",
      discovery_unit: $options.glucose_unit, device_name: $options.device_name,
      per_source: ($accounts | length > 0)
    } | fields),
    (if $accounts == [] then
      "[source.llu]",
      ({
        email: $options.llu_email, password: $options.llu_password,
        region: $options.llu_region, timezone: $options.llu_timezone,
        patient_id: $options.llu_patient_id, version: $options.llu_version
      } | account)
    elif any($accounts[]; (.name | type) != "string" or
         (.name | test("\\A[A-Za-z0-9_-]+\\z") | not))
    then error("account names must use letters, digits, underscores or hyphens")
    elif ([$accounts[].name] | unique | length) != ($accounts | length)
    then "" | halt_error(20)
    else
      ($accounts[] | "[source.sources.\(.name | toml)]", account)
    end)
  end
