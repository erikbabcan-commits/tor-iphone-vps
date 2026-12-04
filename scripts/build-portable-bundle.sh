#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "${SCRIPT_DIR}/_common.sh"

OUT_DIR="${PROJECT_ROOT}/dist"
OUT_FILE="${OUT_DIR}/tor-vps-installer.sh"
mkdir -p "${OUT_DIR}"

info "Vytváram prenosný samospustiteľný inštalátor ${OUT_FILE}..."

TMP_TAR="$(mktemp /tmp/tor-iphone-vps-XXXXXX.tar.gz)"
trap 'rm -f "${TMP_TAR}"' EXIT

tar -czf "${TMP_TAR}" \
    -C "${PROJECT_ROOT}" \
    --exclude='.git' \
    --exclude='.env' \
    --exclude='secrets' \
    --exclude='dist' \
    --exclude='*.log' \
    .

cat > "${OUT_FILE}" <<'HEADER'
#!/bin/bash
set -euo pipefail

INSTALL_DIR="${TOR_VPS_DIR:-/opt/tor-iphone-vps}"
echo "[INFO] Rozbaľujem tor-iphone-vps do ${INSTALL_DIR}..."
mkdir -p "${INSTALL_DIR}"

ARCHIVE_LINE=$(awk '/^__ARCHIVE_BELOW__$/ {print NR + 1; exit 0}' "$0")
tail -n +"${ARCHIVE_LINE}" "$0" | base64 -d | tar -xz -C "${INSTALL_DIR}"

cd "${INSTALL_DIR}"
chmod +x setup.sh scripts/*.sh docker/scripts/*.sh docker/config/xstartup
exec bash "${INSTALL_DIR}/setup.sh" "$@"

__ARCHIVE_BELOW__
HEADER

base64 "${TMP_TAR}" >> "${OUT_FILE}"
chmod +x "${OUT_FILE}"

SIZE_KB=$(du -k "${OUT_FILE}" | awk '{print $1}')
ok "Hotovo! Prenosný inštalátor (${SIZE_KB} KB): ${OUT_FILE}"
echo "Spustenie na VPS: scp ${OUT_FILE} root@TVOJE_VPS_IP: && ssh root@TVOJE_VPS_IP 'bash tor-vps-installer.sh --tunnel wireguard'"
