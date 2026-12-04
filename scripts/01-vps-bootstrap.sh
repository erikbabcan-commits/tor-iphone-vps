#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

detect_os
detect_arch
require_root_or_sudo

info "Pripravujem VPS / Linux hostiteľa (${OS_ID}, ${ARCH})..."

# 1. Inštalácia balíkov podľa distribúcie (plne neinteraktívne)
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
    export DEBIAN_FRONTEND=noninteractive
    export NEEDRESTART_MODE=a
    ${SUDO} env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update -qq
    ${SUDO} env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -qq \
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
        curl -fsSL --retry 3 https://get.docker.com | ${SUDO} env DEBIAN_FRONTEND=noninteractive sh
    fi

    if ! ${SUDO} docker compose version >/dev/null 2>&1; then
        ${SUDO} env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -qq docker-compose-plugin || true
    fi

    ${SUDO} systemctl enable --now docker || true
    TARGET_USER="${SUDO_USER:-${USER:-}}"
    if [ -n "${TARGET_USER}" ] && [ "${TARGET_USER}" != "root" ] && id -nG "${TARGET_USER}" 2>/dev/null | grep -qwv docker; then
        ${SUDO} usermod -aG docker "${TARGET_USER}" || true
        info "Používateľ ${TARGET_USER} bol pridaný do skupiny docker."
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
    if ( ${SUDO} fallocate -l 2G /swapfile 2>/dev/null || ${SUDO} dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none ) \
        && ${SUDO} chmod 600 /swapfile \
        && ${SUDO} mkswap /swapfile >/dev/null \
        && ${SUDO} swapon /swapfile; then
        if ! grep -q '^/swapfile ' /etc/fstab; then
            echo '/swapfile none swap sw 0 0' | ${SUDO} tee -a /etc/fstab >/dev/null
        fi
        ok "2 GB swap aktivovaný."
    else
        ${SUDO} rm -f /swapfile || true
        warn "Swap sa na tomto type VPS nepodarilo vytvoriť (napr. LXC/OpenVZ) – pokračujem bez neho."
    fi
fi

# 3. Základný firewall (povoľ všetky aktívne SSH porty, zakáž verejný prístup na 6901)
SSH_PORTS="$(detect_ssh_ports)"
if [ "${FIREWALL_TYPE}" = "ufw" ]; then
    info "Konfigurujem UFW firewall (SSH porty: ${SSH_PORTS})..."
    ${SUDO} ufw default deny incoming
    ${SUDO} ufw default allow outgoing
    for port in ${SSH_PORTS}; do
        ${SUDO} ufw allow "${port}/tcp" comment 'SSH'
    done
    ${SUDO} ufw deny 6901/tcp >/dev/null 2>&1 || true
    ${SUDO} ufw --force enable
    ok "UFW firewall aktívny (SSH porty ${SSH_PORTS} povolené, port 6901 z internetu blokovaný)."
elif [ "${FIREWALL_TYPE}" = "firewalld" ]; then
    info "Konfigurujem firewalld (SSH porty: ${SSH_PORTS})..."
    ${SUDO} firewall-cmd --permanent --add-service=ssh >/dev/null 2>&1 || true
    for port in ${SSH_PORTS}; do
        if [ "${port}" != "22" ]; then
            ${SUDO} firewall-cmd --permanent --add-port="${port}/tcp" >/dev/null 2>&1 || true
        fi
    done
    ${SUDO} firewall-cmd --permanent --remove-port=6901/tcp >/dev/null 2>&1 || true
    ${SUDO} firewall-cmd --reload >/dev/null 2>&1 || true
    ok "firewalld nakonfigurovaný (port 6901 nie je verejne otvorený)."
fi

ok "VPS bootstrap dokončený!"
