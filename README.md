<!-- doc-review: 2026-07-21 -->

# ha-libre-glucose-mqtt — Home Assistant app repository

> ⚠️ **Not affiliated with Abbott Laboratories.** Unofficial research and self-hosting tool. Use may violate Abbott's LibreLink Up Terms of Service. No warranty. Not for medical decisions, therapy, dosing, or diagnosis.

This repository ships a single Home Assistant Supervisor app: **Libre Glucose MQTT Bridge** — a thin Bash wrapper around [`gluco-hub-rs`](https://github.com/micschr0/gluco-hub-rs) that polls LibreLink Up glucose readings and publishes them to your MQTT broker with automatic sensor discovery.

## Quick start

1. In Home Assistant, open **Settings → Apps → Install app**.
2. Click the **⋮** menu (top right) → **Repositories**.
3. Add:
   ```
   https://github.com/micschr0/ha-libre-glucose-mqtt
   ```
4. Refresh the store; **Libre Glucose MQTT Bridge** appears in a new section.
5. Click it → **Install**. Configure, then **Start**.

## Requirements

- Home Assistant OS. Home Assistant Container does not run Supervisor apps.
- The official **Mosquitto broker** app with the MQTT integration configured.
- A LibreLink Up account with at least one active connection.

## Architecture

```text
LibreLink Up  ──►  Libre Glucose MQTT Bridge  ──►  Mosquitto  ──►  HA entities
                   (runs gluco-hub-rs)
```

`run.sh` reads Supervisor-validated options from `/data/options.json` and gets broker settings from the Supervisor MQTT service. It passes the generated configuration to the upstream binary through a private, unlinked file in RAM. The HTTP backend listens on loopback; nginx accepts Ingress requests only from the Supervisor.

## Supported platforms

The store offers `amd64` and `aarch64` images. 32-bit ARM (`armv7`, `armhf`) and `i386` are not supported.

The manifest declares Home Assistant Core `2024.1.0` as its minimum; that version has not been tested. Install and same-ID update were verified with Supervisor `2026.12.0` using [app release `2026.1206.0` on `amd64` with Core `2026.12.0`](https://github.com/micschr0/ha-libre-glucose-mqtt/actions/runs/47594738573) and an [unpublished test image on `aarch64`](https://github.com/micschr0/ha-libre-glucose-mqtt/actions/runs/47624975594/job/146004273872).

## Maintainer guide

### Updating gluco-hub

The tag and digest in `libre-glucose/Dockerfile` select the bundled gluco-hub image; Renovate tracks this pin. The app's own `config.yaml` version selects the Supervisor store image. Keep the two versions independent so a packaging fix can ship without a new upstream binary.

Refresh the exact Debian package pins in `libre-glucose/Dockerfile` when Debian Security supersedes them. An uncached build fails if a pinned revision is no longer in the signed repository.

For changes to app options, update `config.yaml`, `config.jq`, both translation files and the affected tests.

### Releasing

The app uses CalVer: `YYYY.MMDD.PATCH` (e.g. `2026.515.0`). Tags are prefixed `v`.

1. On a clean release branch, run `task release:dry`, then `task release` to prepare the version and changelog. Open a PR and wait for review, both platform smoke tests, and a disposable Supervisor install/upgrade check with synthetic settings and state.
2. Push an annotated `v<version>` tag for the reviewed PR head. The release workflow checks the tag against the manifest, exercises both architectures, signs and attests the image, and publishes the version to `ghcr.io/micschr0/libre-glucose`.
3. Before merging the PR, wait for **Published store image** to pass. If it ran before the image was published, rerun it against the same PR head. It verifies anonymous access, the signature, both platforms and the exact reviewed revision. Also verify the release provenance. Use a merge that retains the tagged commit; verify the default branch and store version after merging. Keep the repository URL and slug stable.

Changes to the store-check job or `scripts/verify-store-image.sh` need maintainer review of the verification logic: the check runs from the proposed merge, so its status alone cannot validate changes to the check itself.

Use `task release:rc` only on a preview branch. If a release fails before its version tag is published, diagnose it and retry the same commit; if that image tag already exists, verify it before proceeding, and use a new version for different bytes. Never overwrite an existing version.

## Support

- App-specific (manifest, install, run.sh): [ha-libre-glucose-mqtt issues](https://github.com/micschr0/ha-libre-glucose-mqtt/issues)
- Polling / MQTT / LibreLink Up logic: [gluco-hub-rs issues](https://github.com/micschr0/gluco-hub-rs/issues)

## Trademarks

LibreLink, LibreView, FreeStyle Libre, Libre 2, and Libre 3 are trademarks of Abbott. This project is not affiliated with Abbott Laboratories.

## Licence

AGPL-3.0-or-later — see `LICENSE`. Consistent with the upstream `gluco-hub-rs` licence.
