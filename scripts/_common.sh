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
    CONTAINER_SUDO=""
    COMPOSE_CMD=()

    if command -v docker >/dev/null 2>&1; then
        if docker --version 2>/dev/null | grep -qi podman; then
            CONTAINER_CLI="podman"
        elif docker info >/dev/null 2>&1; then
            CONTAINER_CLI="docker"
        elif [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1 && sudo -n docker info >/dev/null 2>&1; then
            CONTAINER_CLI="docker"
            CONTAINER_SUDO="sudo"
        elif [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
            CONTAINER_CLI="docker"
            CONTAINER_SUDO="sudo"
        fi
    fi

    if [ -z "${CONTAINER_CLI}" ] && command -v podman >/dev/null 2>&1; then
        CONTAINER_CLI="podman"
    fi

    if [ "${CONTAINER_CLI}" = "docker" ]; then
        if ${CONTAINER_SUDO:+${CONTAINER_SUDO} }docker compose version >/dev/null 2>&1; then
            if [ -n "${CONTAINER_SUDO}" ]; then
                COMPOSE_CMD=(sudo docker compose)
            else
                COMPOSE_CMD=(docker compose)
            fi
        elif command -v docker-compose >/dev/null 2>&1; then
            if [ -n "${CONTAINER_SUDO}" ]; then
                COMPOSE_CMD=(sudo docker-compose)
            else
                COMPOSE_CMD=(docker-compose)
            fi
        fi
    elif [ "${CONTAINER_CLI}" = "podman" ]; then
        if command -v podman-compose >/dev/null 2>&1; then
            COMPOSE_CMD=(podman-compose)
        elif podman compose version >/dev/null 2>&1; then
            COMPOSE_CMD=(podman compose)
        fi
    fi
}

run_container() {
    if [ -n "${CONTAINER_SUDO:-}" ]; then
        sudo "${CONTAINER_CLI}" "$@"
    else
        "${CONTAINER_CLI}" "$@"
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

detect_ssh_ports() {
    local ports=""
    if command -v ss >/dev/null 2>&1; then
        ports="$(ss -tlpn 2>/dev/null | awk '/sshd|ssh\.socket/ {print $4}' | sed -n 's/.*:\([0-9][0-9]*\)$/\1/p' | sort -u | tr '\n' ' ')"
    fi
    if [ -z "${ports}" ] && [ -f /etc/ssh/sshd_config ]; then
        ports="$(awk '/^[[:space:]]*Port[[:space:]]+[0-9]+/ {print $2}' /etc/ssh/sshd_config | sort -u | tr '\n' ' ')"
    fi
    if [ -z "${ports}" ]; then
        ports="22"
    fi
    echo "${ports}"
}

detect_public_ipv4() {
    local ip=""
    local url
    for url in "https://ifconfig.me" "https://api.ipify.org" "https://icanhazip.com"; do
        ip="$(curl -4 -fsSL --max-time 5 "${url}" 2>/dev/null | tr -d '[:space:]' || true)"
        if echo "${ip}" | grep -Eq '^[0-9]{1,3}(\.[0-9]{1,3}){3}$'; then
            echo "${ip}"
            return 0
        fi
    done
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -n 1 || true)"
    if echo "${ip}" | grep -Eq '^[0-9]{1,3}(\.[0-9]{1,3}){3}$'; then
        echo "${ip}"
        return 0
    fi
    return 1
}

generate_san_tls() {
    local target_ip="$1"
    local tls_dir="${PROJECT_ROOT}/secrets/tls"
    mkdir -p "${PROJECT_ROOT}/secrets" "${tls_dir}"
    chmod 700 "${PROJECT_ROOT}/secrets"
    chmod 755 "${tls_dir}"

    if [ -f "${tls_dir}/ca.crt" ] && [ -f "${tls_dir}/server.pem" ] && [ -f "${tls_dir}/server.key" ]; then
        if openssl x509 -in "${tls_dir}/server.pem" -noout -text 2>/dev/null | grep -q "IP Address:${target_ip}"; then
            ok "SAN TLS certifikát pre ${target_ip} už existuje."
            return 0
        fi
    fi

    info "Generujem lokálnu CA a SAN TLS certifikát pre ${target_ip}..."
    local tmp_cfg
    tmp_cfg="$(mktemp)"
    cat > "${tmp_cfg}" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_ext
prompt = no

[dn]
CN = tor-iphone-vps

[v3_ext]
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = IP:${target_ip},IP:127.0.0.1,DNS:localhost,DNS:tor-iphone-vps
EOF

    # Lokálna Root CA
    openssl genrsa -out "${tls_dir}/ca.key" 2048 >/dev/null 2>&1
    openssl req -x509 -new -nodes -key "${tls_dir}/ca.key" -sha256 -days 3650 \
        -subj "/CN=Tor-VPS Private CA" \
        -addext "basicConstraints=critical,CA:TRUE" \
        -addext "keyUsage=critical,keyCertSign,cRLSign" \
        -out "${tls_dir}/ca.crt" >/dev/null 2>&1

    # Serverový certifikát podpísaný CA so SAN
    openssl genrsa -out "${tls_dir}/server.key" 2048 >/dev/null 2>&1
    openssl req -new -key "${tls_dir}/server.key" -config "${tmp_cfg}" -out "${tls_dir}/server.csr" >/dev/null 2>&1
    openssl x509 -req -in "${tls_dir}/server.csr" -CA "${tls_dir}/ca.crt" -CAkey "${tls_dir}/ca.key" \
        -CAcreateserial -out "${tls_dir}/server.pem" -days 825 -sha256 \
        -extensions v3_ext -extfile "${tmp_cfg}" >/dev/null 2>&1

    rm -f "${tmp_cfg}" "${tls_dir}/server.csr" "${tls_dir}/ca.srl"
    chmod 600 "${tls_dir}/ca.key"
    chmod 644 "${tls_dir}/ca.crt" "${tls_dir}/server.pem" "${tls_dir}/server.key"

    # Voliteľný Apple .mobileconfig pre 1-klik dôveru v iOS Safari PWA režime
    local ca_b64
    ca_b64="$(base64 -w 0 < "${tls_dir}/ca.crt" 2>/dev/null || base64 < "${tls_dir}/ca.crt" | tr -d '\n')"
    cat > "${PROJECT_ROOT}/secrets/tor-vps-ca.mobileconfig" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadCertificateFileName</key>
      <string>tor-vps-ca.crt</string>
      <key>PayloadContent</key>
      <data>${ca_b64}</data>
      <key>PayloadDescription</key>
      <string>Doveryhodna CA pre sukromny VPS Tor Browser cez WireGuard</string>
      <key>PayloadDisplayName</key>
      <string>Tor-VPS Private CA</string>
      <key>PayloadIdentifier</key>
      <string>local.tor-vps.ca.cert</string>
      <key>PayloadType</key>
      <string>com.apple.security.root</string>
      <key>PayloadUUID</key>
      <string>A1B2C3D4-1111-4444-8888-000000000002</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
    </dict>
  </array>
  <key>PayloadDisplayName</key>
  <string>Tor-VPS CA Certifikat</string>
  <key>PayloadIdentifier</key>
  <string>local.tor-vps.ca.profile</string>
  <key>PayloadRemovalDisallowed</key>
  <false/>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadUUID</key>
  <string>A1B2C3D4-1111-4444-8888-000000000001</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>
EOF
    chmod 644 "${PROJECT_ROOT}/secrets/tor-vps-ca.mobileconfig"
    ok "SAN TLS certifikát a CA vygenerované do secrets/tls/ (+ iOS profil secrets/tor-vps-ca.mobileconfig)."
}
