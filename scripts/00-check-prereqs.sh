#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_os
detect_arch
detect_container_engine

echo "================================================================="
echo "  Kontrola predpokladov pre Tor Browser (VPS -> iPhone)"
echo "================================================================="

info "OS: ${OS_ID} ${OS_VERSION} (správca balíkov: ${PKG_MGR}, firewall: ${FIREWALL_TYPE})"
info "Architektúra: ${ARCH}"

# RAM & Swap
TOTAL_RAM_MB=$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
TOTAL_SWAP_MB=$(awk '/SwapTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
if [ "${TOTAL_RAM_MB}" -ge 1500 ]; then
    ok "RAM: ${TOTAL_RAM_MB} MB (Swap: ${TOTAL_SWAP_MB} MB)"
else
    warn "RAM je len ${TOTAL_RAM_MB} MB (Swap: ${TOTAL_SWAP_MB} MB). Skript 01-vps-bootstrap.sh vytvorí 2 GB swap."
fi

# Disk
FREE_DISK_GB=$(df -BG "${PROJECT_ROOT}" | awk 'NR==2 {gsub("G","",$4); print $4}')
if [ "${FREE_DISK_GB}" -ge 5 ]; then
    ok "Voľné miesto na disku: ${FREE_DISK_GB} GB"
else
    warn "Málo miesta na disku (${FREE_DISK_GB} GB). Odporúča sa aspoň 5 GB."
fi

# /dev/net/tun (potrebné pre VPN tunel)
if [ -c /dev/net/tun ]; then
    ok "Zariadenie /dev/net/tun je dostupné."
else
    warn "/dev/net/tun chýba (môže byť potrebné povoliť TUN v paneli VPS)."
fi

# Kontajnerový runtime
if [ -n "${CONTAINER_CLI}" ] && [ "${#COMPOSE_CMD[@]}" -gt 0 ]; then
    ok "Kontajnerový runtime: ${CONTAINER_CLI} | Compose: ${COMPOSE_CMD[*]}"
else
    warn "Docker/Podman alebo Compose chýba. Spusti ./scripts/01-vps-bootstrap.sh"
fi

# Nástroje na hostiteľovi
for tool in curl gpg openssl qrencode ss; do
    if command -v "${tool}" >/dev/null 2>&1; then
        ok "Nástroj ${tool}: nainštalovaný"
    else
        warn "Nástroj ${tool}: chýba (doinštaluje ho 01-vps-bootstrap.sh)"
    fi
done

# Tunely
if command -v tailscale >/dev/null 2>&1; then
    ok "Tailscale: nainštalovaný"
else
    info "Tailscale: zatiaľ nenainštalovaný (voliteľné v 02-setup-tunnel.sh)"
fi

if command -v wg >/dev/null 2>&1; then
    ok "WireGuard (wg): nainštalovaný"
else
    info "WireGuard (wg): zatiaľ nenainštalovaný (voliteľné v 02-setup-tunnel.sh)"
fi
