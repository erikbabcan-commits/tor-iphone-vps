FROM debian:bookworm-slim

ARG TOR_BROWSER_VERSION=16.0.3
ARG KASMVNC_VERSION=1.5.2
ARG TOR_GPG_FINGERPRINT=EF6E286DDA85EA2A4BA7DE684E2C6E8793298290

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    HOME=/home/toruser \
    USER=toruser \
    DISPLAY=:1

# 1. Základné systémové balíky, grafické/GTK3/GL knižnice pre Tor Browser, Openbox a fonty
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gnupg \
    dirmngr \
    openssl \
    xz-utils \
    bzip2 \
    procps \
    iproute2 \
    dbus-x11 \
    libdbus-1-3 \
    libdbus-glib-1-2 \
    libgtk-3-0 \
    libasound2 \
    libxt6 \
    libx11-xcb1 \
    libpci3 \
    libgl1 \
    libegl1 \
    libgl1-mesa-dri \
    libgbm1 \
    libnss3 \
    libnspr4 \
    libxrender1 \
    libxrandr2 \
    libxcomposite1 \
    libxdamage1 \
    libxfixes3 \
    libxcursor1 \
    libxi6 \
    libxtst6 \
    libatk1.0-0 \
    libatk-bridge2.0-0 \
    libcairo2 \
    libpango-1.0-0 \
    libpangocairo-1.0-0 \
    libgdk-pixbuf-2.0-0 \
    libfreetype6 \
    libfontconfig1 \
    libnotify4 \
    openbox \
    x11-xserver-utils \
    xclip \
    xdotool \
    xterm \
    fonts-noto-core \
    fonts-noto-color-emoji \
    fonts-liberation \
    fonts-dejavu-core \
    ssl-cert \
    && rm -rf /var/lib/apt/lists/*

# 2. Stiahnutie a inštalácia oficiálneho KasmVNC (.deb pre Debian Bookworm, amd64/arm64)
RUN ARCH="$(dpkg --print-architecture)" \
    && case "${ARCH}" in \
        amd64|arm64) KVNC_ARCH="${ARCH}" ;; \
        *) echo "Nepodporovaná architektúra: ${ARCH}" && exit 1 ;; \
       esac \
    && KVNC_DEB="kasmvncserver_debian_bookworm_${KASMVNC_VERSION}_${KVNC_ARCH}.deb" \
    && curl -fsSL --retry 5 --retry-delay 3 --connect-timeout 15 -o "/tmp/${KVNC_DEB}" \
        "https://github.com/kasmtech/KasmVNC/releases/download/v${KASMVNC_VERSION}/${KVNC_DEB}" \
    && apt-get update \
    && apt-get install -y --no-install-recommends "/tmp/${KVNC_DEB}" \
    && rm -f "/tmp/${KVNC_DEB}" \
    && rm -rf /var/lib/apt/lists/*

# 3. Vytvorenie neprivilegovaného používateľa toruser (UID 1000)
RUN groupadd -g 1000 toruser \
    && useradd -m -u 1000 -g 1000 -s /bin/bash toruser \
    && usermod -aG ssl-cert toruser \
    && mkdir -p /home/toruser/.vnc /home/toruser/.config/openbox /opt/tor-browser /data/tor-data \
    && chown -R toruser:toruser /home/toruser /opt/tor-browser /data

# 4. Stiahnutie oficiálneho Tor Browsera a kryptografické overenie GPG podpisu
RUN ARCH="$(dpkg --print-architecture)" \
    && case "${ARCH}" in \
        amd64) TOR_ARCH="linux-x86_64" ;; \
        arm64) TOR_ARCH="linux-aarch64" ;; \
        *) echo "Nepodporovaná architektúra pre Tor Browser: ${ARCH}" && exit 1 ;; \
       esac \
    && TOR_TAR="tor-browser-${TOR_ARCH}-${TOR_BROWSER_VERSION}.tar.xz" \
    && TOR_URL="https://dist.torproject.org/torbrowser/${TOR_BROWSER_VERSION}/${TOR_TAR}" \
    && curl -fsSL --retry 5 --retry-delay 3 --connect-timeout 15 -o "/tmp/${TOR_TAR}" "${TOR_URL}" \
    && curl -fsSL --retry 5 --retry-delay 3 --connect-timeout 15 -o "/tmp/${TOR_TAR}.asc" "${TOR_URL}.asc" \
    && export GNUPGHOME="$(mktemp -d)" \
    && ( \
        curl -fsSL --retry 5 --retry-delay 3 --connect-timeout 15 "https://keys.openpgp.org/vks/v1/by-fingerprint/${TOR_GPG_FINGERPRINT}" | gpg --batch --import \
        || gpg --batch --keyserver hkps://keyserver.ubuntu.com --recv-keys "${TOR_GPG_FINGERPRINT}" \
    ) \
    && gpg --batch --status-fd 1 --verify "/tmp/${TOR_TAR}.asc" "/tmp/${TOR_TAR}" | tee /tmp/gpg-verify.log \
    && grep -q "VALIDSIG" /tmp/gpg-verify.log \
    && grep -q "${TOR_GPG_FINGERPRINT}" /tmp/gpg-verify.log \
    && tar -xf "/tmp/${TOR_TAR}" --strip-components=1 -C /opt/tor-browser \
    && cp -a /opt/tor-browser/Browser/TorBrowser/Data /opt/tor-browser-data-seed \
    && chown -R toruser:toruser /opt/tor-browser /opt/tor-browser-data-seed \
    && rm -rf "/tmp/${TOR_TAR}" "/tmp/${TOR_TAR}.asc" /tmp/gpg-verify.log "${GNUPGHOME}"

# 5. Konfigurácie pre KasmVNC, Openbox a startup skripty
COPY --chown=toruser:toruser docker/config/kasmvnc.yaml /home/toruser/.vnc/kasmvnc.yaml
COPY --chown=toruser:toruser docker/config/openbox-rc.xml /home/toruser/.config/openbox/rc.xml
COPY --chown=toruser:toruser docker/config/xstartup /home/toruser/.vnc/xstartup
COPY --chown=toruser:toruser docker/scripts/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY --chown=toruser:toruser docker/scripts/healthcheck.sh /usr/local/bin/healthcheck.sh
COPY --chown=toruser:toruser docker/scripts/tor-check.sh /usr/local/bin/tor-check.sh

RUN chmod +x /home/toruser/.vnc/xstartup \
    /usr/local/bin/entrypoint.sh \
    /usr/local/bin/healthcheck.sh \
    /usr/local/bin/tor-check.sh \
    && touch /home/toruser/.vnc/.de-was-selected \
    && chown toruser:toruser /home/toruser/.vnc/.de-was-selected

USER toruser
WORKDIR /home/toruser

EXPOSE 6901

HEALTHCHECK --interval=30s --timeout=10s --start-period=25s --retries=3 \
    CMD /usr/local/bin/healthcheck.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
