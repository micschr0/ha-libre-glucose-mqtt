# syntax=docker/dockerfile:1.29@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
FROM ghcr.io/micschr0/gluco-hub:2026.1206.0@sha256:65c3046b66834f5c29462e8d24209bd24e68e51db309f13f3ac7829f5bc05d2c AS upstream
FROM docker.io/library/nginx:1.31.10-trixie@sha256:a786635fd3c7b9a57ea089ab1c0713e510f3b548b65fe699ce3d59e4a926b37e AS proxy
FROM ghcr.io/home-assistant/base-debian:trixie-2026.11.1@sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e AS runtime

# Debian DSA-6682-1 and DSA-6661-1 are newer than this base image.
RUN sed -i 's|^URIs: http://deb.debian.org/|URIs: https://deb.debian.org/|' \
      /etc/apt/sources.list.d/debian.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
      libssl3t64=3.5.10-1~deb13u1 \
      openssl=3.5.10-1~deb13u1 \
      openssl-provider-legacy=3.5.10-1~deb13u1 \
      login.defs=1:4.17.4-2+deb13u1 \
      passwd=1:4.17.4-2+deb13u1 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=upstream /usr/local/bin/gluco-hub /usr/local/bin/gluco-hub
COPY --from=proxy /usr/sbin/nginx /usr/sbin/nginx
COPY --from=proxy /usr/share/doc/nginx/copyright /usr/share/doc/nginx/copyright
COPY --chmod=755 run.sh /run.sh
COPY --chmod=755 ingress-run /etc/services.d/ingress/run
COPY config.jq /etc/gluco-hub/config.jq
COPY nginx.conf /etc/nginx/nginx.conf

ARG BUILD_ARCH
ARG BUILD_VERSION
LABEL io.hass.type="app" \
      io.hass.arch="${BUILD_ARCH}" \
      io.hass.version="${BUILD_VERSION}" \
      io.hass.name="Libre Glucose MQTT Bridge" \
      io.hass.description="Bridges LibreLink Up to MQTT" \
      io.hass.url="https://github.com/micschr0/ha-libre-glucose-mqtt" \
      org.opencontainers.image.source="https://github.com/micschr0/ha-libre-glucose-mqtt" \
      org.opencontainers.image.licenses="AGPL-3.0-or-later"

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD ["/bin/sh", "-c", \
         "curl -fsS --noproxy '*' --max-time 2 http://127.0.0.1:8081/healthz >/dev/null && test \"$(curl -sS --noproxy '*' --max-time 2 -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/healthz)\" = 403"]
CMD ["/run.sh"]
