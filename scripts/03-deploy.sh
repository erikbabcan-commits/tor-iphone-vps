#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_container_engine
if [ -z "${CONTAINER_CLI}" ] || [ "${#COMPOSE_CMD[@]}" -eq 0 ]; then
    err "Docker alebo Podman + Compose nie je dostupný. Spusti ./scripts/01-vps-bootstrap.sh"
    exit 1
fi

ALLOW_PUBLIC=false
if [ "${1:-}" = "--allow-public-insecure" ]; then
    ALLOW_PUBLIC=true
fi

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

cd "${PROJECT_ROOT}"
info "Buildím kontajner s oficiálnym Tor Browserom ${TOR_BROWSER_VERSION:-16.0.3} (vrátane GPG verifikácie)..."
"${COMPOSE_CMD[@]}" build

info "Spúšťam službu tor-browser..."
"${COMPOSE_CMD[@]}" up -d

info "Čakám na healthcheck kontajnera..."
STATUS="starting"
for _ in $(seq 1 30); do
    if [ "${CONTAINER_CLI}" = "podman" ]; then
        podman healthcheck run tor-iphone-browser >/dev/null 2>&1 || true
    fi
    STATUS="$(${CONTAINER_CLI} inspect --format='{{.State.Health.Status}}' tor-iphone-browser 2>/dev/null || echo "starting")"
    if [ "${STATUS}" = "healthy" ]; then
        ok "Kontajner tor-iphone-browser je HEALTHY!"
        "${SCRIPT_DIR}/05-iphone-qr.sh"
        exit 0
    fi
    sleep 2
done

warn "Healthcheck ešte nedobehol do stavu healthy (aktuálny stav: ${STATUS}). Pozri logy:"
"${COMPOSE_CMD[@]}" logs --tail=40
