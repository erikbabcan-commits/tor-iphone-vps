#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_os
require_root_or_sudo
load_env

MODE=""
FORCE_REGEN=false
CUSTOM_ENDPOINT=""
TS_AUTH_KEY=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --mode|--tunnel)
            MODE="${2:-}"
            shift 2
            ;;
        --force)
            FORCE_REGEN=true
            shift
            ;;
        --endpoint)
            CUSTOM_ENDPOINT="${2:-}"
            shift 2
            ;;
        --auth-key)
            TS_AUTH_KEY="${2:-}"
            shift 2
            ;;
        tailscale|wireguard|local)
            MODE="$1"
            shift
            ;;
        *)
            err "Neznámy argument: $1"
            exit 1
            ;;
    esac
done

if [ -z "${MODE}" ]; then
    echo "Vyber typ šifrovaného tunela medzi VPS a iPhonom:"
    echo "  1) wireguard - 100% samostatné bez tretích strán (QR kód pre iPhone appku)"
    echo "  2) tailscale - Automatické HTTPS cez *.ts.net (bez otvárania portov)"
    echo "  3) local     - Len lokálny test (127.0.0.1:6901)"
    read -r -p "Voľba [1/2/3]: " CHOICE
    case "${CHOICE}" in
        1) MODE="wireguard" ;;
        2) MODE="tailscale" ;;
        3) MODE="local" ;;
        *) err "Neplatná voľba."; exit 1 ;;
    esac
fi

case "${MODE}" in
    local)
        info "Nastavujem lokálny režim (len localhost 127.0.0.1)..."
        set_env_var "TUNNEL_MODE" "local"
        set_env_var "BIND_IP" "127.0.0.1"
        generate_san_tls "127.0.0.1"
        ok "Lokálny režim nastavený. Prístup bude na https://127.0.0.1:${VNC_PORT:-6901}"
        ;;

    tailscale)
        info "Konfigurujem Tailscale tunel..."
        if ! command -v tailscale >/dev/null 2>&1; then
            info "Inštalujem Tailscale..."
            curl -fsSL --retry 3 https://tailscale.com/install.sh | ${SUDO} sh
        fi
        ${SUDO} systemctl enable --now tailscaled

        if ! tailscale status >/dev/null 2>&1; then
            if [ -n "${TS_AUTH_KEY}" ]; then
                info "Pripájam Tailscale pomocou --auth-key..."
                ${SUDO} tailscale up --auth-key="${TS_AUTH_KEY}"
            else
                info "Spúšťam tailscale up (otvor odkaz na prihlásenie v prehliadači)..."
                ${SUDO} tailscale up
            fi
        fi

        TS_IP="$(tailscale ip -4 | head -n 1)"
        if [ -z "${TS_IP}" ]; then
            err "Nepodarilo sa získať Tailscale IPv4 adresu."
            exit 1
        fi

        set_env_var "TUNNEL_MODE" "tailscale"
        set_env_var "BIND_IP" "127.0.0.1"
        generate_san_tls "${TS_IP}"

        info "Konfigurujem tailscale serve (automatické platné HTTPS pre iPhone Safari)..."
        if ${SUDO} tailscale serve --bg "https+insecure://127.0.0.1:${VNC_PORT:-6901}" >/dev/null 2>&1; then
            ok "Tailscale Serve aktívny!"
            tailscale serve status || true
        else
            warn "Tailscale Serve nie je povolený na tailnete (zapni ho v Tailscale Admin -> DNS -> HTTPS Certificates)."
            warn "Používam priamu väzbu na Tailscale IP ${TS_IP}."
            set_env_var "BIND_IP" "${TS_IP}"
        fi
        ok "Tailscale pripravený. Na iPhone nainštaluj aplikáciu Tailscale a prihlás sa rovnakým účtom."
        ;;

    wireguard)
        info "Konfigurujem samostatný WireGuard tunel..."
        if ! command -v wg >/dev/null 2>&1; then
            err "Chýba wireguard-tools. Spusti najprv ./scripts/01-vps-bootstrap.sh"
            exit 1
        fi

        WG_PORT="${WIREGUARD_PORT:-51820}"
        WG_SRV_IP="${WIREGUARD_SERVER_IP:-10.66.66.1}"
        WG_CLI_IP="${WIREGUARD_CLIENT_IP:-10.66.66.2}"
        WG_SERVER_CONF="/etc/wireguard/wg0.conf"
        IPHONE_CONF="${PROJECT_ROOT}/secrets/iphone-wg.conf"
        IPHONE_QR_PNG="${PROJECT_ROOT}/secrets/iphone-wg-qr.png"

        mkdir -p "${PROJECT_ROOT}/secrets"
        chmod 700 "${PROJECT_ROOT}/secrets"

        if [ "${FORCE_REGEN}" != "true" ] && ${SUDO} test -f "${WG_SERVER_CONF}" && [ -f "${IPHONE_CONF}" ]; then
            ok "Existujúca WireGuard konfigurácia nájdená (zachovávam kľúče; pre nové spusti s --force)."
        else
            SERVER_PRIV="$(wg genkey)"
            SERVER_PUB="$(printf '%s' "${SERVER_PRIV}" | wg pubkey)"
            CLIENT_PRIV="$(wg genkey)"
            CLIENT_PUB="$(printf '%s' "${CLIENT_PRIV}" | wg pubkey)"
            PSK="$(wg genpsk)"

            if [ -n "${CUSTOM_ENDPOINT}" ]; then
                PUBLIC_IP="${CUSTOM_ENDPOINT}"
            else
                PUBLIC_IP="$(detect_public_ipv4 || true)"
            fi
            if [ -z "${PUBLIC_IP}" ]; then
                err "Nepodarilo sa automaticky zistiť verejnú IPv4 VPS. Zadaj ju cez --endpoint <IP>."
                exit 1
            fi

            info "Zapisujem konfiguráciu servera do ${WG_SERVER_CONF}..."
            ${SUDO} mkdir -p /etc/wireguard
            ${SUDO} tee "${WG_SERVER_CONF}" >/dev/null <<EOF
[Interface]
Address = ${WG_SRV_IP}/24
ListenPort = ${WG_PORT}
PrivateKey = ${SERVER_PRIV}
SaveConfig = false

[Peer]
# iPhone
PublicKey = ${CLIENT_PUB}
PresharedKey = ${PSK}
AllowedIPs = ${WG_CLI_IP}/32
EOF
            ${SUDO} chmod 600 "${WG_SERVER_CONF}"

            cat > "${IPHONE_CONF}" <<EOF
[Interface]
PrivateKey = ${CLIENT_PRIV}
Address = ${WG_CLI_IP}/32

[Peer]
PublicKey = ${SERVER_PUB}
PresharedKey = ${PSK}
Endpoint = ${PUBLIC_IP}:${WG_PORT}
AllowedIPs = ${WG_SRV_IP}/32
PersistentKeepalive = 25
EOF
            chmod 600 "${IPHONE_CONF}"
        fi

        # Povoľ WireGuard UDP port vo firewalle a VNC port len cez rozhranie wg0
        if [ "${FIREWALL_TYPE}" = "ufw" ]; then
            ${SUDO} ufw allow "${WG_PORT}/udp" comment 'WireGuard'
            ${SUDO} ufw allow in on wg0 to any port "${VNC_PORT:-6901}" proto tcp comment 'KasmVNC via WG'
        elif [ "${FIREWALL_TYPE}" = "firewalld" ]; then
            ${SUDO} firewall-cmd --permanent --add-port="${WG_PORT}/udp" >/dev/null
            ${SUDO} firewall-cmd --permanent --zone=trusted --add-interface=wg0 >/dev/null 2>&1 || true
            ${SUDO} firewall-cmd --reload >/dev/null
        fi

        ${SUDO} systemctl enable --now wg-quick@wg0
        ${SUDO} systemctl restart wg-quick@wg0

        generate_san_tls "${WG_SRV_IP}"

        set_env_var "TUNNEL_MODE" "wireguard"
        set_env_var "BIND_IP" "${WG_SRV_IP}"

        if command -v qrencode >/dev/null 2>&1; then
            qrencode -t PNG -o "${IPHONE_QR_PNG}" < "${IPHONE_CONF}" || true
            chmod 600 "${IPHONE_QR_PNG}" 2>/dev/null || true
        fi

        ok "WireGuard server beží na rozhraní wg0 (${WG_SRV_IP}:${WG_PORT})."
        info "Konfigurácia pre iPhone: ${IPHONE_CONF}"
        echo ""
        echo "=== Naskenuj tento QR kód v aplikácii WireGuard na iPhone ==="
        if command -v qrencode >/dev/null 2>&1; then
            qrencode -t ansiutf8 < "${IPHONE_CONF}"
        else
            cat "${IPHONE_CONF}"
        fi
        ;;

    *)
        err "Neznámy režim: ${MODE}. Použi: wireguard | tailscale | local"
        exit 1
        ;;
esac
