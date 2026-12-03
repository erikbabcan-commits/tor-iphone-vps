#!/bin/bash
set -euo pipefail

VNC_PORT="${VNC_PORT:-6901}"

# 1. Kontrola či KasmVNC web server počúva (200 alebo 401 BasicAuth challenge)
CODE="$(curl -sk --max-time 4 -o /dev/null -w '%{http_code}' "https://127.0.0.1:${VNC_PORT}/" || true)"
if [ "${CODE}" != "200" ] && [ "${CODE}" != "401" ]; then
    CODE="$(curl -s --max-time 4 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${VNC_PORT}/" || true)"
    if [ "${CODE}" != "200" ] && [ "${CODE}" != "401" ]; then
        echo "KasmVNC port ${VNC_PORT} neodpovedá (HTTP ${CODE:-none})" >&2
        exit 1
    fi
fi

# 2. Kontrola či beží Xvnc proces
if ! pgrep -x Xvnc >/dev/null 2>&1; then
    echo "Xvnc proces nebeží" >&2
    exit 1
fi

exit 0
