#!/bin/bash
set -euo pipefail

VNC_USER="${VNC_USER:-toruser}"
VNC_PASSWORD="${VNC_PASSWORD:-}"
VNC_RESOLUTION="${VNC_RESOLUTION:-600x1280}"
VNC_DEPTH="${VNC_DEPTH:-24}"
VNC_PORT="${VNC_PORT:-6901}"
TOR_EPHEMERAL_SESSION="${TOR_EPHEMERAL_SESSION:-true}"
TOR_AUTO_CONNECT="${TOR_AUTO_CONNECT:-true}"

if [ -z "${VNC_PASSWORD}" ] || [ "${#VNC_PASSWORD}" -lt 6 ]; then
    echo "[ERROR] VNC_PASSWORD musí byť nastavené a mať aspoň 6 znakov." >&2
    exit 1
fi

mkdir -p /home/toruser/.vnc /home/toruser/.config/openbox
touch /home/toruser/.vnc/.de-was-selected

# 1. TLS certifikát (použi pripravený SAN certifikát zo secrets/tls ak existuje, inak self-signed so SAN)
if [ -f /etc/tor-tls/server.pem ] && [ -f /etc/tor-tls/server.key ]; then
    echo "[INFO] Používam pripravený SAN TLS certifikát z /etc/tor-tls..."
    cp /etc/tor-tls/server.pem /home/toruser/.vnc/self.pem
    cp /etc/tor-tls/server.key /home/toruser/.vnc/self.key
    chmod 644 /home/toruser/.vnc/self.pem
    chmod 600 /home/toruser/.vnc/self.key
elif [ ! -f /home/toruser/.vnc/self.pem ] || [ ! -f /home/toruser/.vnc/self.key ]; then
    echo "[INFO] Generujem SAN TLS certifikát pre KasmVNC..."
    openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
        -keyout /home/toruser/.vnc/self.key \
        -out /home/toruser/.vnc/self.pem \
        -subj "/CN=tor-iphone-vps" \
        -addext "subjectAltName=IP:127.0.0.1,IP:10.66.66.1,DNS:localhost,DNS:tor-iphone-vps" >/dev/null 2>&1
    chmod 600 /home/toruser/.vnc/self.key
    chmod 644 /home/toruser/.vnc/self.pem
fi

# 2. Neinteraktívne nastavenie KasmVNC používateľa a hesla
rm -f /home/toruser/.kasmpasswd
printf '%s\n%s\n' "${VNC_PASSWORD}" "${VNC_PASSWORD}" | \
    kasmvncpasswd -u "${VNC_USER}" -w -o /home/toruser/.kasmpasswd >/dev/null
chmod 600 /home/toruser/.kasmpasswd

# 3. Príprava Tor Browser dát (Ephemeral RAM vs Persistent volume)
TOR_DATA_LINK="/opt/tor-browser/Browser/TorBrowser/Data"
if [ "${TOR_EPHEMERAL_SESSION}" = "true" ]; then
    SHM_AVAIL_KB=$(df -Pk /dev/shm | awk 'NR==2 {print $4}')
    if [ "${SHM_AVAIL_KB:-0}" -ge 262144 ]; then
        EPHEMERAL_DIR="/dev/shm/tor-data"
    else
        EPHEMERAL_DIR="/tmp/tor-data"
    fi
    echo "[INFO] Režim: EPHEMERAL (profil beží v ${EPHEMERAL_DIR}, po vypnutí sa zmaže)"
    rm -rf "${EPHEMERAL_DIR}"
    cp -a /opt/tor-browser-data-seed "${EPHEMERAL_DIR}"
    rm -rf "${TOR_DATA_LINK}"
    ln -s "${EPHEMERAL_DIR}" "${TOR_DATA_LINK}"
else
    echo "[INFO] Režim: PERSISTENT (záložky a nastavenia sa ukladajú do /data/tor-data)"
    if [ ! -d /data/tor-data/Browser ]; then
        cp -a /opt/tor-browser-data-seed/. /data/tor-data/
    fi
    rm -rf "${TOR_DATA_LINK}"
    ln -s /data/tor-data "${TOR_DATA_LINK}"
fi

# 4. Automatické pripojenie do siete Tor po štarte
USER_JS="${TOR_DATA_LINK}/Browser/profile.default/user.js"
mkdir -p "$(dirname "${USER_JS}")"
if [ "${TOR_AUTO_CONNECT}" = "true" ]; then
    if ! grep -q "torbrowser.settings.quickstart.enabled" "${USER_JS}" 2>/dev/null; then
        echo 'user_pref("torbrowser.settings.quickstart.enabled", true);' >> "${USER_JS}"
    fi
    if ! grep -q "extensions.torlauncher.prompt_at_startup" "${USER_JS}" 2>/dev/null; then
        echo 'user_pref("extensions.torlauncher.prompt_at_startup", false);' >> "${USER_JS}"
    fi
fi

# 5. Vyčistenie prípadných starých X11 lock súborov po páde kontajnera
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1 /home/toruser/.vnc/*.pid /home/toruser/.vnc/*.log
mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix || true

# Čisté ukončenie pri zastavení kontajnera
cleanup() {
    echo "[INFO] Ukončujem KasmVNC a Tor Browser..."
    pkill -f "/home/toruser/.vnc/xstartup" >/dev/null 2>&1 || true
    pkill -x openbox >/dev/null 2>&1 || true
    pkill -f "/opt/tor-browser/Browser/" >/dev/null 2>&1 || true
    vncserver -kill :1 >/dev/null 2>&1 || true
    if [ -n "${TAIL_PID:-}" ]; then
        kill "${TAIL_PID}" >/dev/null 2>&1 || true
    fi
    if [ "${TOR_EPHEMERAL_SESSION}" = "true" ]; then
        rm -rf /dev/shm/tor-data /tmp/tor-data || true
    fi
    exit 0
}
trap cleanup SIGTERM SIGINT

echo "[INFO] Spúšťam KasmVNC na porte ${VNC_PORT} (rozlíšenie ${VNC_RESOLUTION})..."
vncserver :1 \
    -geometry "${VNC_RESOLUTION}" \
    -depth "${VNC_DEPTH}" \
    -websocketPort "${VNC_PORT}" \
    -interface 0.0.0.0 \
    -select-de manual \
    -prompt false

echo "[INFO] KasmVNC pripravené. Sledujem logy..."
tail -n +1 -F /home/toruser/.vnc/*.log &
TAIL_PID=$!
wait "${TAIL_PID}"
