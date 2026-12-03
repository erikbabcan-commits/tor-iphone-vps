#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_os
detect_arch
require_root_or_sudo

info "Pripravujem VPS / Linux hostiteľa (${OS_ID}, ${ARCH})..."

# 1. Inštalácia balíkov podľa distribúcie
if [ "${PKG_MGR}" = "dnf" ]; then
    info "Inštalujem balíky cez DNF (Fedora/RHEL)..."
    ${SUDO} dnf install -y \
        curl \
        ca-certificates \
        gnupg2 \
        openssl \
        qrencode \
        wireguard-tools \
        podman \
        podman-compose \
        firewalld \
        iproute \
        iptables
    ${SUDO} systemctl enable --now firewalld || true
elif [ "${PKG_MGR}" = "apt" ]; then
    info "Inštalujem balíky cez APT (Ubuntu/Debian)..."
    ${SUDO} apt-get update
    ${SUDO} apt-get install -y \
        curl \
        ca-certificates \
        gnupg \
        openssl \
        qrencode \
        wireguard-tools \
        ufw \
        iproute2 \
        iptables

    if ! command -v docker >/dev/null 2>&1; then
        info "Inštalujem oficiálny Docker Engine + Compose plugin..."
        curl -fsSL https://get.docker.com | ${SUDO} sh
    fi

    if ! docker compose version >/dev/null 2>&1; then
        ${SUDO} apt-get install -y docker-compose-plugin || true
    fi

    ${SUDO} systemctl enable --now docker || true
    if [ "$(id -u)" -ne 0 ] && id -nG "${USER}" | grep -qv docker; then
        ${SUDO} usermod -aG docker "${USER}" || true
        warn "Používateľ ${USER} bol pridaný do skupiny docker (pre aktívne zmeny sa prípadne znova prihlás)."
    fi
else
    err "Nepodporovaná distribúcia: ${OS_ID}. Podporované sú Fedora, Ubuntu a Debian."
    exit 1
fi

# 2. Vytvorenie 2 GB swapu pre malé VPS (ak RAM < 3 GB a swap chýba)
TOTAL_RAM_MB=$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
TOTAL_SWAP_MB=$(awk '/SwapTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
if [ "${TOTAL_RAM_MB}" -lt 3000 ] && [ "${TOTAL_SWAP_MB}" -lt 1024 ] && [ ! -f /swapfile ]; then
    info "Detekovaná malá RAM (${TOTAL_RAM_MB} MB) bez dostatočného swapu. Vytváram 2 GB /swapfile..."
    ${SUDO} fallocate -l 2G /swapfile || ${SUDO} dd if=/dev/zero of=/swapfile bs=1M count=2048
    ${SUDO} chmod 600 /swapfile
    ${SUDO} mkswap /swapfile
    ${SUDO} swapon /swapfile
    if ! grep -q '^/swapfile ' /etc/fstab; then
        echo '/swapfile none swap sw 0 0' | ${SUDO} tee -a /etc/fstab >/dev/null
    fi
    ok "2 GB swap aktivovaný."
fi

# 3. Základný firewall (povoľ SSH, zakáž verejný prístup na VNC port 6901)
if [ "${FIREWALL_TYPE}" = "ufw" ]; then
    info "Konfigurujem UFW firewall..."
    ${SUDO} ufw default deny incoming
    ${SUDO} ufw default allow outgoing
    ${SUDO} ufw allow OpenSSH || ${SUDO} ufw allow 22/tcp
    ${SUDO} ufw deny 6901/tcp || true
    ${SUDO} ufw --force enable
    ok "UFW firewall aktívny (SSH povolené, port 6901 z internetu blokovaný)."
elif [ "${FIREWALL_TYPE}" = "firewalld" ]; then
    info "Konfigurujem firewalld..."
    ${SUDO} firewall-cmd --permanent --add-service=ssh >/dev/null 2>&1 || true
    ${SUDO} firewall-cmd --permanent --remove-port=6901/tcp >/dev/null 2>&1 || true
    ${SUDO} firewall-cmd --reload >/dev/null 2>&1 || true
    ok "firewalld nakonfigurovaný (port 6901 nie je verejne otvorený)."
fi

ok "VPS bootstrap dokončený! Pokračuj skriptom ./scripts/02-setup-tunnel.sh"
