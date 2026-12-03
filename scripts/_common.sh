#!/bin/bash
# Spoločné pomocné funkcie pre všetky skripty v projekte tor-iphone-vps

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"

if [ -t 1 ]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    NC='\033[0m'
else
    RED='' GREEN='' YELLOW='' BLUE='' NC=''
fi

info() { echo -e "${BLUE}[INFO]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()  { echo -e "${RED}[ERROR]${NC} $*" >&2; }

detect_os() {
    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        OS_ID="${ID:-unknown}"
        OS_LIKE="${ID_LIKE:-}"
        OS_VERSION="${VERSION_ID:-}"
    else
        OS_ID="unknown"
        OS_LIKE=""
        OS_VERSION=""
    fi

    case "${OS_ID}" in
        fedora|rhel|centos|rocky|almalinux)
            PKG_MGR="dnf"
            FIREWALL_TYPE="firewalld"
            ;;
        ubuntu|debian)
            PKG_MGR="apt"
            FIREWALL_TYPE="ufw"
            ;;
        *)
            if echo "${OS_LIKE}" | grep -qiE "rhel|fedora"; then
                PKG_MGR="dnf"
                FIREWALL_TYPE="firewalld"
            elif echo "${OS_LIKE}" | grep -qiE "debian|ubuntu"; then
                PKG_MGR="apt"
                FIREWALL_TYPE="ufw"
            else
                PKG_MGR="unknown"
                FIREWALL_TYPE="unknown"
            fi
            ;;
    esac
}

detect_arch() {
    case "$(uname -m)" in
        x86_64|amd64) ARCH="amd64" ;;
        aarch64|arm64) ARCH="arm64" ;;
        *) ARCH="$(uname -m)" ;;
    esac
}

detect_container_engine() {
    CONTAINER_CLI=""
    COMPOSE_CMD=()

    if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
        if docker --version 2>/dev/null | grep -qi podman; then
            CONTAINER_CLI="podman"
        else
            CONTAINER_CLI="docker"
        fi
    elif command -v podman >/dev/null 2>&1; then
        CONTAINER_CLI="podman"
    fi

    if [ "${CONTAINER_CLI}" = "docker" ]; then
        if docker compose version >/dev/null 2>&1; then
            COMPOSE_CMD=(docker compose)
        elif command -v docker-compose >/dev/null 2>&1; then
            COMPOSE_CMD=(docker-compose)
        fi
    elif [ "${CONTAINER_CLI}" = "podman" ]; then
        if command -v podman-compose >/dev/null 2>&1; then
            COMPOSE_CMD=(podman-compose)
        elif podman compose version >/dev/null 2>&1; then
            COMPOSE_CMD=(podman compose)
        fi
    fi
}

load_env() {
    if [ -f "${ENV_FILE}" ]; then
        set -a
        # shellcheck disable=SC1090
        . "${ENV_FILE}"
        set +a
    fi
}

set_env_var() {
    local key="$1"
    local val="$2"
    local file="${3:-${ENV_FILE}}"
    if [ ! -f "${file}" ]; then
        cp "${PROJECT_ROOT}/.env.example" "${file}"
    fi
    if grep -q "^${key}=" "${file}"; then
        sed -i "s|^${key}=.*|${key}=${val}|" "${file}"
    else
        echo "${key}=${val}" >> "${file}"
    fi
}

require_root_or_sudo() {
    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    elif command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
    else
        err "Potrebuješ práva root alebo nainštalovaný sudo."
        exit 1
    fi
}
