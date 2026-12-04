#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_container_engine
require_root_or_sudo
if [ -z "${CONTAINER_CLI}" ] || [ "${#COMPOSE_CMD[@]}" -eq 0 ]; then
    err "Docker alebo Podman + Compose nie je dostupný. Spusti ./scripts/01-vps-bootstrap.sh"
    exit 1
fi

ALLOW_PUBLIC=false
SKIP_SYSTEMD=false
for arg in "$@"; do
    case "${arg}" in
        --allow-public-insecure) ALLOW_PUBLIC=true ;;
        --no-systemd) SKIP_SYSTEMD=true ;;
    esac
done

if [ ! -f "${ENV_FILE}" ]; then
    info "Vytváram .env zo šablóny .env.example..."
    cp "${PROJECT_ROOT}/.env.example" "${ENV_FILE}"
fi

load_env

if [ -z "${VNC_PASSWORD:-}" ] || [ "${VNC_PASSWORD}" = "CHANGE_ME_STRONG_PASSWORD" ]; then
    NEW_PASS="$(openssl rand -base64 18 | tr -dc 'A-Za-z0-9' | head -c 20)"
    set_env_var "VNC_PASSWORD" "${NEW_PASS}"
    load_env
    ok "Vygenerované náhodné silné heslo do .env (VNC_PASSWORD)."
fi

if [ "${BIND_IP:-127.0.0.1}" = "0.0.0.0" ] && [ "${ALLOW_PUBLIC}" != "true" ]; then
    err "Bezpečnostná poistka: BIND_IP=0.0.0.0 by vystavil VNC priamo do internetu!"
    err "Nastav BIND_IP na IP tunela (127.0.0.1 / 10.66.66.1 / Tailscale IP) alebo spusti ./scripts/02-setup-tunnel.sh"
    exit 1
fi

mkdir -p "${PROJECT_ROOT}/secrets/tls"
chmod 700 "${PROJECT_ROOT}/secrets"
chmod 755 "${PROJECT_ROOT}/secrets/tls"

# Zabezpeč SAN TLS certifikát ak ešte neexistuje
if [ ! -f "${PROJECT_ROOT}/secrets/tls/server.pem" ] || [ ! -f "${PROJECT_ROOT}/secrets/tls/server.key" ]; then
    generate_san_tls "${BIND_IP:-127.0.0.1}"
fi

cd "${PROJECT_ROOT}"
info "Buildím kontajner s oficiálnym Tor Browserom ${TOR_BROWSER_VERSION:-16.0.3} (vrátane GPG verifikácie)..."
"${COMPOSE_CMD[@]}" build

info "Spúšťam službu tor-browser..."
"${COMPOSE_CMD[@]}" up -d

# Nastavenie systemd jednotky pre automatický štart po reštarte VPS (po wg-quick@wg0 a tailscaled)
if [ "${SKIP_SYSTEMD}" != "true" ] && [ "${TUNNEL_MODE:-local}" != "local" ] && [ -d /run/systemd/system ]; then
    if [ "${CONTAINER_CLI}" = "docker" ]; then
        DOCKER_BIN="$(command -v docker)"
        UNIT_PATH="/etc/systemd/system/tor-iphone-vps.service"
        info "Registrujem systemd službu ${UNIT_PATH} pre automatický štart po reštarte VPS..."
        ${SUDO} tee "${UNIT_PATH}" >/dev/null <<EOF
[Unit]
Description=Tor Browser on VPS (KasmVNC for iPhone)
Requires=docker.service
After=network-online.target docker.service wg-quick@wg0.service tailscaled.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=${PROJECT_ROOT}
ExecStart=${DOCKER_BIN} compose up -d
ExecStop=${DOCKER_BIN} compose down
TimeoutStartSec=120

[Install]
WantedBy=multi-user.target
EOF
        ${SUDO} systemctl daemon-reload
        ${SUDO} systemctl enable tor-iphone-vps.service >/dev/null 2>&1 || true
        ok "Systemd služba tor-iphone-vps.service aktivovaná (prežije reštart VPS)."
    elif [ "${CONTAINER_CLI}" = "podman" ] && command -v podman-compose >/dev/null 2>&1; then
        PODMAN_COMPOSE_BIN="$(command -v podman-compose)"
        if [ "$(id -u)" -eq 0 ]; then
            UNIT_PATH="/etc/systemd/system/tor-iphone-vps.service"
            ${SUDO} tee "${UNIT_PATH}" >/dev/null <<EOF
[Unit]
Description=Tor Browser on VPS (Podman KasmVNC for iPhone)
After=network-online.target wg-quick@wg0.service tailscaled.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=${PROJECT_ROOT}
ExecStart=${PODMAN_COMPOSE_BIN} up -d
ExecStop=${PODMAN_COMPOSE_BIN} down
TimeoutStartSec=120

[Install]
WantedBy=multi-user.target
EOF
            ${SUDO} systemctl daemon-reload
            ${SUDO} systemctl enable tor-iphone-vps.service >/dev/null 2>&1 || true
            ok "Systemd služba tor-iphone-vps.service aktivovaná."
        else
            loginctl enable-linger "${USER}" >/dev/null 2>&1 || true
        fi
    fi
fi

info "Čakám na healthcheck kontajnera..."
STATUS="starting"
for _ in $(seq 1 30); do
    if [ "${CONTAINER_CLI}" = "podman" ]; then
        run_container healthcheck run tor-iphone-browser >/dev/null 2>&1 || true
    fi
    STATUS="$(run_container inspect --format='{{.State.Health.Status}}' tor-iphone-browser 2>/dev/null || echo "starting")"
    if [ "${STATUS}" = "healthy" ]; then
        ok "Kontajner tor-iphone-browser je HEALTHY!"
        "${SCRIPT_DIR}/05-iphone-qr.sh"
        exit 0
    fi
    sleep 2
done

warn "Healthcheck ešte nedobehol do stavu healthy (aktuálny stav: ${STATUS}). Pozri logy:"
"${COMPOSE_CMD[@]}" logs --tail=40
