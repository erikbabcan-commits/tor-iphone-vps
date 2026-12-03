#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_os
require_root_or_sudo
load_env

MODE="${1:-}"
if [ "${MODE}" = "--mode" ] && [ -n "${2:-}" ]; then
    MODE="$2"
fi

if [ -z "${MODE}" ]; then
    echo "Vyber typ šifrovaného tunela medzi VPS a iPhonom:"
    echo "  1) tailscale - Najjednoduchšie (automatické HTTPS cez *.ts.net, bez otvárania portov)"
    echo "  2) wireguard - 100% samostatné bez tretích strán (vygeneruje QR kód pre iPhone appku)"
    echo "  3) local     - Len lokálny test na Fedore (127.0.0.1:6901)"
    read -r -p "Voľba [1/2/3]: " CHOICE
    case "${CHOICE}" in
        1) MODE="tailscale" ;;
        2) MODE="wireguard" ;;
        3) MODE="local" ;;
        *) err "Neplatná voľba."; exit 1 ;;
    esac
fi

case "${MODE}" in
    local)
        info "Nastavujem lokálny režim (len localhost 127.0.0.1)..."
        set_env_var "TUNNEL_MODE" "local"
        set_env_var "BIND_IP" "127.0.0.1"
        ok "Lokálny režim nastavený. Prístup bude len z tohto počítača na https://127.0.0.1:${VNC_PORT:-6901}"
        ;;

    tailscale)
        info "Konfigurujem Tailscale tunel..."
        if ! command -v tailscale >/dev/null 2>&1; then
            info "Inštalujem Tailscale..."
            curl -fsSL https://tailscale.com/install.sh | ${SUDO} sh
        fi
        ${SUDO} systemctl enable --now tailscaled

        if ! tailscale status >/dev/null 2>&1; then
            info "Spúšťam tailscale up (otvor odkaz na prihlásenie v prehliadači)..."
            ${SUDO} tailscale up
        fi

        TS_IP="$(tailscale ip -4 | head -n 1)"
        if [ -z "${TS_IP}" ]; then
            err "Nepodarilo sa získať Tailscale IPv4 adresu."
            exit 1
        fi

        set_env_var "TUNNEL_MODE" "tailscale"
        set_env_var "BIND_IP" "127.0.0.1"

        info "Konfigurujem tailscale serve (automatické platné HTTPS pre iPhone Safari)..."
        if ${SUDO} tailscale serve --bg "https+insecure://127.0.0.1:${VNC_PORT:-6901}" >/dev/null 2>&1; then
            ok "Tailscale Serve aktívny!"
            tailscale serve status || true
        else
            warn "Tailscale Serve nie je povolený na tailnete (môžeš ho zapnúť v Tailscale Admin -> DNS -> HTTPS Certificates)."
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

        mkdir -p "${PROJECT_ROOT}/secrets"
        chmod 700 "${PROJECT_ROOT}/secrets"

        SERVER_PRIV="$(wg genkey)"
        SERVER_PUB="$(printf '%s' "${SERVER_PRIV}" | wg pubkey)"
        CLIENT_PRIV="$(wg genkey)"
        CLIENT_PUB="$(printf '%s' "${CLIENT_PRIV}" | wg pubkey)"
        PSK="$(wg genpsk)"

        PUBLIC_IP="$(curl -4 -fsSL --max-time 5 https://ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')"
        DEFAULT_IFACE="$(ip route show default | awk '/default/ {print $5; exit}')"

        WG_SERVER_CONF="/etc/wireguard/wg0.conf"
        info "Zapisujem konfiguráciu servera do ${WG_SERVER_CONF}..."
        ${SUDO} tee "${WG_SERVER_CONF}" >/dev/null <<EOF
[Interface]
Address = ${WG_SRV_IP}/24
ListenPort = ${WG_PORT}
PrivateKey = ${SERVER_PRIV}
SaveConfig = false
PostUp = sysctl -w net.ipv4.ip_forward=1 >/dev/null
PostUp = iptables -A FORWARD -i %i -j ACCEPT; iptables -t nat -A POSTROUTING -o ${DEFAULT_IFACE} -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -t nat -D POSTROUTING -o ${DEFAULT_IFACE} -j MASQUERADE

[Peer]
# iPhone
PublicKey = ${CLIENT_PUB}
PresharedKey = ${PSK}
AllowedIPs = ${WG_CLI_IP}/32
EOF
        ${SUDO} chmod 600 "${WG_SERVER_CONF}"

        # Povoľ iba WireGuard UDP port vo firewalle a VNC port len z wg0 rozhrania
        if [ "${FIREWALL_TYPE}" = "ufw" ]; then
            ${SUDO} ufw allow "${WG_PORT}/udp"
            ${SUDO} ufw allow in on wg0 to any port "${VNC_PORT:-6901}" proto tcp
        elif [ "${FIREWALL_TYPE}" = "firewalld" ]; then
            ${SUDO} firewall-cmd --permanent --add-port="${WG_PORT}/udp"
            ${SUDO} firewall-cmd --permanent --zone=trusted --add-interface=wg0 || true
            ${SUDO} firewall-cmd --reload
        fi

        ${SUDO} systemctl enable --now wg-quick@wg0
        ${SUDO} systemctl restart wg-quick@wg0

        IPHONE_CONF="${PROJECT_ROOT}/secrets/iphone-wg.conf"
        cat > "${IPHONE_CONF}" <<EOF
[Interface]
PrivateKey = ${CLIENT_PRIV}
Address = ${WG_CLI_IP}/32
DNS = 1.1.1.1

[Peer]
PublicKey = ${SERVER_PUB}
PresharedKey = ${PSK}
Endpoint = ${PUBLIC_IP}:${WG_PORT}
AllowedIPs = ${WG_SRV_IP}/32
PersistentKeepalive = 25
EOF
        chmod 600 "${IPHONE_CONF}"

        set_env_var "TUNNEL_MODE" "wireguard"
        set_env_var "BIND_IP" "${WG_SRV_IP}"

        ok "WireGuard server spustený! Verejný endpoint: ${PUBLIC_IP}:${WG_PORT}"
        info "Konfigurácia pre iPhone uložená do: ${IPHONE_CONF}"
        echo ""
        echo "=== Naskenuj tento QR kód v aplikácii WireGuard na iPhone ==="
        if command -v qrencode >/dev/null 2>&1; then
            qrencode -t ansiutf8 < "${IPHONE_CONF}"
        else
            cat "${IPHONE_CONF}"
        fi
        ;;

    *)
        err "Neznámy režim: ${MODE}. Použi: tailscale | wireguard | local"
        exit 1
        ;;
esac
