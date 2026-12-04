#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${PROJECT_ROOT}/scripts/_common.sh"

TUNNEL="wireguard"
ENDPOINT=""
TS_AUTH_KEY=""
FORCE_TUNNEL=false
NO_SYSTEMD=false
SKIP_VERIFY=false
NON_INTERACTIVE=false

usage() {
    cat <<EOF
Použitie: sudo bash setup.sh [voľby]

Jednokroková inštalácia Tor Browsera na VPS + tunela pre iPhone.

Voľby:
  --tunnel <wireguard|tailscale|local>  Typ šifrovaného tunela (predvolene: wireguard)
  --endpoint <IP_ALEBO_DOMENA>          Vlastná verejná IP/doména pre WireGuard
  --auth-key <TS_AUTHKEY>               Tailscale auth key pre bezobslužné prihlásenie
  --force                               Pregenerovať existujúce WireGuard kľúče
  --no-systemd                          Nevytvárať systemd službu
  --skip-verify                           Preskočiť záverečný E2E test
  -y, --yes                             Plne neinteraktívny režim
  -h, --help                            Zobraziť túto nápovedu
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --tunnel|--mode)
            TUNNEL="${2:-}"
            shift 2
            ;;
        --endpoint)
            ENDPOINT="${2:-}"
            shift 2
            ;;
        --auth-key)
            TS_AUTH_KEY="${2:-}"
            shift 2
            ;;
        --force)
            FORCE_TUNNEL=true
            shift
            ;;
        --no-systemd)
            NO_SYSTEMD=true
            shift
            ;;
        --skip-verify)
            SKIP_VERIFY=true
            shift
            ;;
        -y|--yes)
            NON_INTERACTIVE=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            err "Neznámy parameter: $1"
            usage
            exit 1
            ;;
    esac
done

chmod +x "${PROJECT_ROOT}"/scripts/*.sh "${PROJECT_ROOT}"/docker/scripts/*.sh "${PROJECT_ROOT}"/docker/config/xstartup

echo "================================================================="
echo "  Tor Browser (VPS -> iPhone) :: Automatická inštalácia A po Z"
echo "  Tunel: ${TUNNEL} | Režim: $([ "${NON_INTERACTIVE}" = "true" ] && echo "neinteraktívny" || echo "automatický")"
echo "================================================================="

info "[1/5] Kontrola hostiteľa..."
"${PROJECT_ROOT}/scripts/00-check-prereqs.sh" || true

info "[2/5] Inštalácia balíkov, kontajnerového enginu, swapu a firewallu..."
"${PROJECT_ROOT}/scripts/01-vps-bootstrap.sh"

info "[3/5] Nastavenie šifrovaného tunela (${TUNNEL})..."
TUNNEL_ARGS=(--mode "${TUNNEL}")
[ "${FORCE_TUNNEL}" = "true" ] && TUNNEL_ARGS+=(--force)
[ -n "${ENDPOINT}" ] && TUNNEL_ARGS+=(--endpoint "${ENDPOINT}")
[ -n "${TS_AUTH_KEY}" ] && TUNNEL_ARGS+=(--auth-key "${TS_AUTH_KEY}")
"${PROJECT_ROOT}/scripts/02-setup-tunnel.sh" "${TUNNEL_ARGS[@]}"

info "[4/5] Build a spustenie kontajnera s GPG-overeným Tor Browserom..."
DEPLOY_ARGS=()
[ "${NO_SYSTEMD}" = "true" ] && DEPLOY_ARGS+=(--no-systemd)
"${PROJECT_ROOT}/scripts/03-deploy.sh" "${DEPLOY_ARGS[@]}"

if [ "${SKIP_VERIFY}" != "true" ]; then
    info "[5/5] Čakám 18s na nadviazanie Tor okruhu a spúšťam E2E overenie..."
    sleep 18
    if ! "${PROJECT_ROOT}/scripts/04-verify-e2e.sh"; then
        warn "Tor okruh sa možno ešte pripája. O minútu môžeš overiť cez: ./scripts/04-verify-e2e.sh"
    fi
fi

ok "Celá inštalácia je HOTOVÁ! Údaje a QR kódy pre iPhone:"
"${PROJECT_ROOT}/scripts/05-iphone-qr.sh"
