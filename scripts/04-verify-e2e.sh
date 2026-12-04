#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_container_engine
load_env

BIND_IP="${BIND_IP:-127.0.0.1}"
VNC_PORT="${VNC_PORT:-6901}"

echo "================================================================="
echo "  End-to-End Overenie: Tor Browser (VPS -> iPhone)"
echo "================================================================="

# 1. Stav kontajnera
RUNNING="$(run_container inspect --format='{{.State.Running}}' tor-iphone-browser 2>/dev/null || echo "false")"
HEALTH="$(run_container inspect --format='{{.State.Health.Status}}' tor-iphone-browser 2>/dev/null || echo "unknown")"
if [ "${RUNNING}" = "true" ]; then
    ok "Kontajner tor-iphone-browser beží (health: ${HEALTH})"
else
    err "Kontajner tor-iphone-browser nebeží!"
    exit 1
fi

# 2. Kontrola verejnej neexpozície portu 6901
if ss -tln | grep -E "0\.0\.0\.0:${VNC_PORT}|\[::\]:${VNC_PORT}" >/dev/null 2>&1; then
    warn "POZOR: Port ${VNC_PORT} počúva na 0.0.0.0! Odporúčame prepnúť BIND_IP na lokálnu/tunelovú IP."
else
    ok "Port ${VNC_PORT} nie je vystavený na 0.0.0.0 (viazaný na ${BIND_IP})."
fi

# 3. HTTP/HTTPS odpoveď KasmVNC rozhrania vrátane overenia prihlasovacích údajov
VNC_USER="${VNC_USER:-toruser}"
VNC_PASSWORD="${VNC_PASSWORD:-}"
AUTH_ARGS=()
if [ -n "${VNC_PASSWORD}" ]; then
    AUTH_ARGS=(-u "${VNC_USER}:${VNC_PASSWORD}")
fi

HTTPS_CODE="$(curl -sk --max-time 5 "${AUTH_ARGS[@]}" -o /dev/null -w '%{http_code}' "https://${BIND_IP}:${VNC_PORT}/" || true)"
HTTP_CODE="$(curl -s --max-time 5 "${AUTH_ARGS[@]}" -o /dev/null -w '%{http_code}' "http://${BIND_IP}:${VNC_PORT}/" || true)"

if [ "${HTTPS_CODE}" = "200" ]; then
    ok "KasmVNC HTTPS + BasicAuth odpovedá OK (HTTP 200) na https://${BIND_IP}:${VNC_PORT}/"
    if openssl s_client -connect "${BIND_IP}:${VNC_PORT}" -servername tor-iphone-vps </dev/null 2>/dev/null | openssl x509 -noout -text 2>/dev/null | grep -q "IP Address:${BIND_IP}"; then
        ok "TLS certifikát obsahuje platný SAN pre IP:${BIND_IP}."
    fi
elif [ "${HTTP_CODE}" = "200" ]; then
    ok "KasmVNC HTTP + BasicAuth odpovedá OK (HTTP 200) na http://${BIND_IP}:${VNC_PORT}/"
elif [ "${HTTPS_CODE}" = "401" ] || [ "${HTTP_CODE}" = "401" ]; then
    err "KasmVNC odpovedá, ale prihlasovacie údaje (VNC_USER/VNC_PASSWORD) nesedia (HTTP 401)!"
    exit 1
else
    err "KasmVNC rozhranie na ${BIND_IP}:${VNC_PORT} neodpovedá (HTTPS=${HTTPS_CODE:-0}, HTTP=${HTTP_CODE:-0})!"
    exit 1
fi

# 4. Kontrola Tor Browser procesov a SOCKS5 pripojenia v kontajneri
run_container exec tor-iphone-browser /usr/local/bin/tor-check.sh

ok "Overenie úspešne dokončené."
