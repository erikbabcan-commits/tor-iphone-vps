#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

load_env

TUNNEL_MODE="${TUNNEL_MODE:-local}"
BIND_IP="${BIND_IP:-127.0.0.1}"
VNC_PORT="${VNC_PORT:-6901}"
VNC_USER="${VNC_USER:-toruser}"
VNC_PASSWORD="${VNC_PASSWORD:-}"
VNC_SSL="${VNC_SSL:-true}"

SCHEME="https"
if [ "${VNC_SSL}" = "false" ]; then
    SCHEME="http"
fi

TARGET_URL="${SCHEME}://${BIND_IP}:${VNC_PORT}/"

if [ "${TUNNEL_MODE}" = "tailscale" ] && command -v tailscale >/dev/null 2>&1; then
    TS_DNS="$(tailscale status --json 2>/dev/null | sed -n 's/.*"DNSName":"\([^"]*\)".*/\1/p' | head -n 1 | sed 's/\.$//')"
    if [ -n "${TS_DNS}" ] && tailscale serve status 2>/dev/null | grep -q "${VNC_PORT}"; then
        TARGET_URL="https://${TS_DNS}/"
    elif [ -n "$(tailscale ip -4 2>/dev/null || true)" ]; then
        TARGET_URL="${SCHEME}://$(tailscale ip -4 | head -n 1):${VNC_PORT}/"
    fi
fi

echo ""
echo "================================================================="
echo "  Pripojenie z iPhonu (Safari -> VPS Tor Browser)"
echo "================================================================="
echo "  Režim tunela : ${TUNNEL_MODE}"
echo "  URL adresa   : ${TARGET_URL}"
echo "  Používateľ   : ${VNC_USER}"
echo "  Heslo        : ${VNC_PASSWORD}"
if [ -f "${PROJECT_ROOT}/secrets/tor-vps-ca.mobileconfig" ]; then
    echo "  iOS CA profil: ${PROJECT_ROOT}/secrets/tor-vps-ca.mobileconfig (voliteľné pre PWA)"
fi
echo "================================================================="
echo ""

if command -v qrencode >/dev/null 2>&1; then
    echo "=== 1. QR kód pre otvorenie URL v Safari na iPhone ==="
    qrencode -t ansiutf8 "${TARGET_URL}"
fi

if [ "${TUNNEL_MODE}" = "wireguard" ] && [ -f "${PROJECT_ROOT}/secrets/iphone-wg.conf" ]; then
    echo ""
    echo "=== 2. QR kód pre WireGuard iOS aplikáciu ==="
    if command -v qrencode >/dev/null 2>&1; then
        qrencode -t ansiutf8 < "${PROJECT_ROOT}/secrets/iphone-wg.conf"
    else
        cat "${PROJECT_ROOT}/secrets/iphone-wg.conf"
    fi
    if [ -f "${PROJECT_ROOT}/secrets/iphone-wg-qr.png" ]; then
        info "PNG QR kód uložený v: ${PROJECT_ROOT}/secrets/iphone-wg-qr.png"
    fi
fi
