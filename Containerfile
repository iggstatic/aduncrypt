FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e

ARG AGH_VER=v1.0.3
ARG TARGETARCH
ARG TARGETVARIANT

# Install packages, create directories, download files, and set permissions
# AdGuard Home names its 32-bit arm files with a variant (armv7) and all others
# without (amd64, arm64). Podman sets v8 on arm64, so drop it unless on arm.
RUN apk --no-cache add ca-certificates tzdata tini unbound dnscrypt-proxy drill su-exec setpriv \
    && addgroup -S adguard \
    && adduser -S -D -H -h /opt/adguardhome -s /sbin/nologin -G adguard -g "AdGuard Home user" adguard \
    && mkdir -p /opt/adguardhome/conf /opt/adguardhome/work /var/lib/unbound /opt/unbound /opt/dnscrypt \
    && cd /tmp \
    && if [ "${TARGETARCH}" != arm ]; then TARGETVARIANT=; fi \
    && AGH_TAR=AdGuardHome_linux_${TARGETARCH}${TARGETVARIANT}.tar.gz \
    && wget https://github.com/AdguardTeam/AdGuardHome/releases/download/${AGH_VER}/${AGH_TAR} \
    && wget https://github.com/AdguardTeam/AdGuardHome/releases/download/${AGH_VER}/checksums.txt \
    && grep "/${AGH_TAR}\$" checksums.txt | sha256sum -c - \
    && tar xf ${AGH_TAR} ./AdGuardHome/AdGuardHome --strip-components=2 -C /opt/adguardhome \
    && chown -R adguard:adguard /opt/adguardhome \
    && rm -rf /tmp/*

# Default configs, installed by the entrypoint on first start
COPY unbound/unbound.conf dnscrypt/dnscrypt-proxy.toml /opt/defaults/
COPY scripts/ /opt/scripts/

WORKDIR /opt

VOLUME ["/opt/adguardhome/conf", "/opt/adguardhome/work", "/opt/unbound", "/opt/dnscrypt", "/var/lib/unbound", "/var/cache/dnscrypt-proxy"]

EXPOSE 53/tcp 53/udp 67/udp 68/udp 80/tcp 443/tcp 443/udp 853/tcp 853/udp 3000/tcp

HEALTHCHECK --interval=30s --timeout=15s --start-period=30s --retries=3 \
    CMD sh /opt/scripts/healthcheck.sh || exit 1

# tini runs as PID 1 so that orphaned processes are reaped and signals are
# forwarded to the entrypoint
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["/opt/scripts/entrypoint.sh"]
