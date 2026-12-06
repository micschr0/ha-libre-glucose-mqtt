# ha-libre-glucose-mqtt

Home Assistant add-on bridge wrapping gluco-hub-rs. Shell scripts + Docker, no Rust.

## Version alignment

- `libre-glucose/config.yaml` declares the app version and Supervisor pull tag. Publish the exact version before it reaches the default store branch.
- The upstream gluco-hub version and digest live in `libre-glucose/Dockerfile`. The app version is independent.

## Testing

- `bash tests/test-config-render.sh` verifies typed saved options, account selection and credential encoding.
- `bash tests/smoke-image.sh IMAGE` executes S6, Bashio, nginx and gluco-hub with synthetic options and an isolated MQTT service API fixture. Release CI runs it natively on each platform.

## Runtime

- Supervisor provides MQTT discovery and `/data/options.json`. Keep the persistent `/data/state` path and existing app slug.
- The launcher renders TOML with jq to an unlinked file in tmpfs and runs `gluco-hub check-config` before `exec`. Do not log options, MQTT service responses or raw preflight errors.
- Ingress listens on port 8080 and accepts only the Supervisor's network peer. The upstream HTTP server listens on loopback.

## Release

- CalVer: `YYYY.0M0D.PATCH` (e.g. 2026.607.0). Tag as `vYYYY.0M0D.PATCH`.
- CHANGELOG.md section header must match tag version or GitHub Release step fails
- Prepare the release on a PR branch and follow the review, synthetic Supervisor validation, tagging and store promotion steps in the README. Do not push directly to `main`.
- Release image tags: `:2026.607.0`, `:latest`, `:stable`, `:sha-<short>`
