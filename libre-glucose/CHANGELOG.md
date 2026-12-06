<!-- doc-review: 2026-07-16 -->

# Changelog

All notable changes to this app are documented here. App releases use
CalVer (`YYYY.MMDD.PATCH`); the linked [gluco-hub-rs](https://github.com/micschr0/gluco-hub-rs)
version is recorded separately in the Dockerfile.

## [Unreleased]

## [2026.1206.1] - 2026-12-06

### Security

- Install the Debian Security updates for OpenSSL (`DSA-6682-1`) and the Shadow account utilities (`DSA-6661-1`) on both supported architectures.
- Bundle [gluco-hub-rs `2026.1206.0`](https://github.com/micschr0/gluco-hub-rs/releases/tag/2026.1206.0), which removes patient readings from service logs and metrics.

### Fixed

- Keep readings and queued MQTT retries separate for each source. Wait for the broker's acknowledgement before confirming QoS 1 or 2 deliveries.
- Report duplicate account source names and invalid MQTT topic prefixes by field without logging saved option values.

### Updating

- Back up the app before updating. Keep the existing repository entry and update in place to retain the app ID, saved options and `/data/state`.

## [2026.1206.0] - 2026-12-06

### Security

- Accept Clock View and API traffic only from Home Assistant's Ingress proxy. The backend now listens on container loopback. Keep using the existing Home Assistant sidebar link.
- Render credentials into a private, unlinked file on tmpfs. Broker credentials are no longer cached or logged by the launcher.

### Fixed

- Restore the store version sequence with a separate app CalVer and a published image for both supported architectures. Keep the existing repository URL and update in place; no reinstall is needed.
- Start with only `llu_accounts` configured, ignoring any saved single-account credentials in multi-account mode. Preserve MQTT options, source labels and the `/data/state` directory.
- Use `broker_host` and `broker_port` for the MQTT sink in multi-account mode.

### Changed

- Use the same pinned Debian-based build inputs on both architectures for CI and releases. Keep a backup before updating from `2026.622.0`.

## [2026.622.0] - 2026-06-22

### Changed

- **Upstream pin bumped to `gluco-hub` `v2026.621.0`** (from `v2026.607.2`) —
  security and maintenance refresh from upstream, including the `libssh2`
  update addressing CVE-2026-55200. (#26)

## [2026.607.3] - 2026-06-08

### Fixed

- **HA Ingress blank screen (take 2)** — Der 308 Redirect von `/` → `/clock`
  funktioniert nicht durch den HA Ingress-Proxy: der Browser folgt
  `Location: /clock` außerhalb des Ingress-Kontexts (`/api/hassio_ingress/`),
  was zu einem 404 auf dem HA-Server führt. Stattdessen wird `clock.html`
  jetzt direkt unter `/` ausgeliefert, sodass die Antwort im Ingress-Proxy
  bleibt.

### Changed

- **Upstream pin bumped to `gluco-hub` `v2026.607.2`** — picks up
  direct serving of `clock.html` at `/` instead of the broken 308 redirect.

## [2026.607.2] - 2026-06-08

### Fixed

- **Upstream image tag** — `GLUCO_HUB_TAG` in `Dockerfile` und `build.yaml`
  hatte fälschlich ein `v`-Präfix (`v2026.607.1`). Das upstream-Repo publiziert
  seine Images ohne `v` (`2026.607.1`). Der Build scheiterte mit `not found`.

### Changed

- **Upstream pin bleibt auf `gluco-hub` `v2026.607.1`** — unverändert zum
  vorherigen Release; nur der Docker-Tag-Referenz-Fehler behoben.

## [2026.607.1] - 2026-06-07

### Fixed

- **AppArmor-Profil** — `/usr/share/ca-certificates/** r,` hinzugefügt, damit
  `rustls_platform_verifier` die CA-Zertifikate lesen kann (Symlinks in
  `/etc/ssl/certs/` zeigen auf `/usr/share/ca-certificates/`, AppArmor folgt
  ihnen). Behebt die "Permission denied"-Warnungen im Log bei jedem Start.

### Changed

- **Upstream pin bumped to `gluco-hub` `v2026.607.1`** — picks up
  `GET /` → `/clock` 308 redirect so the HA Ingress sidebar entry
  (which proxies to `/` on the add-on) shows the Clock View instead
  of a blank screen.

## [2026.607.0] - 2026-06-07

### Fixed

- **`run.sh`** — Multi-account TOML template used undefined `${MQTT_USER}` /
  `${MQTT_PW}` instead of `${MQTT_USERNAME}` / `${MQTT_PASSWORD}`.
  MQTT auth failed silently in multi-account mode. (#21)

### Changed

- **Upstream pin bumped to `gluco-hub` `v2026.606.0`** — picks up
  multi-source support, HTTP 429 retry, Clock View, HTTP Status API,
  Nightscout auth fix, schema fingerprint.

### Added

- Multi-account `llu_accounts` schema: named source blocks in config,
  per-source MQTT topics (`per_source = true`), TOML config generation
  for 2+ accounts. (#19)
- `llu_version` config option to pin upstream API version. (#18)
- Schema fingerprint logging on startup. (#18)

## [2026.516.2] - 2026-05-16

### Changed

- **Upstream pin bumped to `gluco-hub` `2026.516.2`** — picks up the
  new dedicated HA-discovery trend sensor entity (gluco-hub-rs PR #22).
  After this update, Home Assistant auto-creates a sibling
  `sensor.<device>_trend` next to the existing glucose entity, with
  `device_class: "enum"` and every `Trend` variant (`Flat`, `SingleUp`,
  `FortyFiveUp`, …) in `options`. Both entities also gain
  `has_entity_name: true` and an `origin:` block so HA renders them as
  `<Device Name> Glucose` / `<Device Name> Trend` and surfaces the
  upstream identity in the device picker. Backward-compatible: the
  glucose entity still publishes the full JSON body as attributes, so
  existing user templates reading `state_attr('sensor.<...>_glucose',
  'trend')` keep working. Directional arrow icons remain a dashboard
  concern (HA MQTT discovery does not support templated icons) — pair
  the new trend entity with a `template`/`mushroom` card mapping the
  state to an `mdi:arrow-*` icon.

## [2026.516.1] - 2026-05-16

### Changed

- **Upstream pin bumped to `gluco-hub` `2026.516.1`** — picks up the
  `http.enabled` toggle + liveness heartbeat file (gluco-hub-rs PR #20),
  the disclaimer JSON-field removal + banner unification (PRs #18, #19),
  and the upstream PVR security-reporting switch. The HA app does not
  expose the HTTP API (MQTT-only deployment), so `http.enabled = false`
  could be set at the app level in a future release to skip the unused
  TCP listener entirely.
- **Security reporting now goes through GitHub Private Vulnerability
  Reporting** — `SECURITY.md` no longer offers an email fallback;
  sensitive reports go through the in-platform [advisory form](https://github.com/micschr0/ha-libre-glucose-mqtt/security/advisories/new).
  `repository.yaml`'s `maintainer:` field also aligns with the
  privacy-friendly mailbox.org alias used in the upstream repo.

### Fixed

- **AppArmor profile: container still failed after the previous fix at
  `/run/s6/basedir/scripts/rc.init: 91: /run.sh: Permission denied`.**
  Same root cause as the prior fix: `/run.sh` is a
  `#!/usr/bin/with-contenv bashio` shebang script and lives at the
  filesystem root, which wasn't matched by any rule in the profile.
  Added `/run.sh rix,` so s6-overlay's `legacy-services` stage can read
  and exec it.

- **AppArmor profile: container failed to boot with `/bin/sh: 0: cannot
  open /init: Permission denied`.** The HA `*-base-debian:bookworm`
  images ship s6-overlay v3, whose `/init`, `/package/**`, `/command/**`
  and `/run/{s6,s6-rc*,service}/**` entries are `#!/bin/sh` *shebang
  scripts* rather than ELF binaries (as they were under s6-overlay v2).
  The Linux kernel must `open(O_RDONLY)` a script during `execve()` to
  read its shebang line, so AppArmor `ix` (execute + inherit, no read)
  produces `EACCES` and the boot failure above. Granted `r` on those
  paths (now `rix`) plus `/usr/lib/bashio/**` (sourced by `run.sh`,
  also a read). ELF paths under `/bin`, `/usr/bin`, `/usr/sbin`, and
  `/usr/local/bin` deliberately stay `ix` — ELF exec does not require
  a userspace `read()`, and granting `r` there would only widen the
  attack surface for no functional gain. Refs: AppArmor docs ("Read
  access is required for shell scripts and other interpreted content"),
  HA Supervisor #1748, s6-overlay v2→v3 base-image migration (HA dev
  blog, May 2022).

### Changed

- **Default `client_id` shortened from `gluco-hub-ha` to `ha`.** Upstream
  gluco-hub-rs builds the HA-discovery `object_id` as
  `gluco_hub_<client_id>_glucose`, so the previous default produced the
  doubled-up entity `sensor.gluco_hub_gluco_hub_ha_glucose`. Fresh
  installs now get `sensor.gluco_hub_ha_glucose`. Existing installations
  are unaffected — Supervisor persists the user's current `client_id` in
  `/data/options.json`, so their entity ID does not change on upgrade.

- **`init: false` comment in `config.yaml`** corrected: it is a
  Supervisor flag (disables the default `tini` wrapper), not an
  s6-overlay flag. The s6 `/init` from the base image still runs as
  the container ENTRYPOINT.

- **Disclaimer phrasing tightened**: shortened
  `"not affiliated with, endorsed by, or sponsored by Abbott Laboratories"`
  to `"not affiliated with Abbott Laboratories"` across all 5
  occurrences (short callouts + Trademarks sections + long-form
  Disclaimer paragraph in DOCS.md).
- **Disclaimer consistency**: every disclaimer section now closes
  with `Use at your own risk.` as its final sentence. Touched: the
  3rd paragraph in `libre-glucose/DOCS.md` (reordered so the bold
  `**No warranty.**` is the lead and `Use at your own risk.` is the
  closer) and the disclaimer paragraph in `SECURITY.md` (appended
  the closer). The two README short callouts already ended with the
  phrase.
- **DOCS.md disclaimer trimmed**: dropped the trailing
  `; the maintainers cannot assess … LibreView account` clause from
  the first long-form paragraph — the maintainer-liability point is
  already covered (more broadly) by the third paragraph.
- **Disclaimer wording (II)**: short callouts in both READMEs now
  open with the not-affiliated-with-Abbott clause as a bold first
  sentence, dropped the trailing `See DOCS.md → Disclaimer for full
  details` pointer (the callout is already self-contained), and the
  full long-form text in `DOCS.md` stays for readers who want it.
- **GitHub Pages**: new `_config.yml` enables Jekyll with the Cayman
  theme so the existing Markdown files render as a minimal static
  site at <https://micschr0.github.io/ha-libre-glucose-mqtt/>.
  Landing page is `README.md`; no separate build pipeline needed.
- **Disclaimer wording** across `README.md`, `libre-glucose/README.md`,
  `libre-glucose/DOCS.md`, and `SECURITY.md` now spells out three
  previously-implicit risks: (a) this app is unofficial and not
  affiliated with Abbott, (b) use may violate Abbott's LibreLink Up
  Terms of Service and the maintainers accept no liability for
  account suspension, (c) the software is provided "as is" — use at
  your own risk. The medical-device wording is retained and slightly
  broadened ("medical decisions" alongside "therapy, dosing,
  diagnosis").

### Added

- **Pre-built multi-arch GHCR image** — `.github/workflows/release.yml`
  now builds the addon for `linux/amd64` + `linux/arm64` natively
  (no QEMU), signs the manifest list with cosign (keyless OIDC),
  attaches a SLSA build-provenance attestation, and publishes to
  `ghcr.io/micschr0/libre-glucose`. Tag channels mirror upstream
  gluco-hub-rs: `:main`, `:develop`, `:testing` (pre-release), and on
  final tags `:X.Y.Z`, `:X.Y`, `:X`, `:latest`, `:stable`,
  `:sha-<short>`. HA Supervisor now pulls the pre-built image at
  install time instead of building locally — ~30 s vs ~60 s
  first-install, deterministic across users, verifiable provenance.
- **`config.yaml` `image:` field** points HA Supervisor at the new
  GHCR-published manifest. The local `Dockerfile` + `build.yaml` stay
  as a build-from-source fallback.
- **`Taskfile.yml` + `scripts/release.sh`** — same CalVer cadence as
  upstream gluco-hub-rs (`YYYY.MMDD.PATCH`, MMDD = month*100 + day).
  Tasks: `release`, `release:patch`, `release:rc`, `release:dry`.

### Changed

- **Upstream pin**: `gluco-hub` image tag bumped from rolling `:develop`
  to the first stable release `2026.515.0`. The app's own `version:`
  now mirrors the upstream CalVer exactly (was `0.2.0-dev`), so a
  running app version names the bundled binary release at a glance.

### Added

- **`glucose_unit` option** (`mgdl` | `mmol`, default `mgdl`) — surfaces
  the upstream `MqttSinkConfig::discovery_unit` field added in
  gluco-hub-rs PR #17. Pick `mmol` for EU/UK readouts; the HA discovery
  sensor entity then reports `mmol/L` directly instead of the
  US-default `mg/dL`. The MQTT JSON wire payload is unchanged — both
  `mgdl` and `mmol` fields are always emitted, so other subscribers
  see the same JSON they did before. Pinned to the upstream `:develop`
  channel until gluco-hub-rs cuts its first CalVer release; Renovate
  will switch us to a stable tag once one exists.

### Changed

- **Slug renamed** `ha-libre-glucose-mqtt` → `libre-glucose`. The repo
  folder, `config.yaml`'s `slug:`, and the AppArmor profile name all
  match the new value. Path nesting in the repo is now half as deep
  (`libre-glucose/config.yaml` instead of
  `ha-libre-glucose-mqtt/ha-libre-glucose-mqtt/config.yaml`).
  Risk-free because the repo is still private — no installed
  Supervisor has a `/data/options.json` keyed by the old slug.
- **Terminology** in user-facing prose (`README.md`, `DOCS.md`,
  `CHANGELOG.md`) switched from "add-on" to "app" to match HA
  developer docs' 2025 rename. Schema fields in `config.yaml`,
  CI action names (`frenck/action-addon-linter`), and references to
  HA's official `home-assistant/addons` repo intentionally keep the
  legacy "add-on" / "addon" naming — those have not been renamed
  upstream.

### Added

- `.gitignore` at repo root (OS / editor / Python cruft).
- `SECURITY.md` at repo root, routing security reports between this
  wrapper and the upstream `gluco-hub-rs` repo.
- Initial release: thin wrapper around `ghcr.io/micschr0/gluco-hub`,
  shipping a Dockerfile that lays the upstream binary onto a HA Debian
  base image, plus a `bashio` entrypoint that maps app options and
  the Mosquitto MQTT service info into `GLUCO_HUB__*` environment
  variables.
- Supported platforms: `amd64`, `aarch64`.
- MQTT auto-discovery enabled by default — sensor entity appears under
  the **Glucose Hub** device within ~10 seconds of starting.
- Persistent DLQ at `/data/state` survives app restarts and updates.
- Custom AppArmor profile (`apparmor.txt`) confines the app to
  outbound HTTPS + MQTT and `/data` writes; capabilities are dropped to
  the minimum needed. Earns +1 on the Supervisor security rating
  (target rating: 6/6).
- HA UI assets: `icon.png` (128×128), `logo.png` (250×100),
  English + German translation files for all options.
- Liveness probe via Supervisor watchdog
  (`tcp://[HOST]:[PORT:8080]`) — the app auto-restarts on socket
  hang.
- CI: `frenck/action-addon-linter`, `yamllint`, `hadolint`,
  `shellcheck` run on every PR.
- Renovate config tracks the upstream `gluco-hub` image tag and the HA
  Debian base images.

### Known limitations

- Sensor unit is hard-coded to mg/dL upstream; mmol/L users see the
  reading under the `mmol` JSON attribute. A future upstream patch
  (`MqttSinkConfig::discovery_unit`) will make this configurable.
- 32-bit platforms (`armv7`, `armhf`, `i386`) not supported — gluco-hub
  releases amd64/aarch64 manifests only today.
