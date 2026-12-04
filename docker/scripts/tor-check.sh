#!/bin/bash
set -euo pipefail

echo "=== Kontrola Tor Browser procesov ==="
for _ in $(seq 1 10); do
    if pgrep -f "/opt/tor-browser/Browser/" >/dev/null 2>&1; then
        break
    fi
    sleep 2
done

if pgrep -f "/opt/tor-browser/Browser/" >/dev/null 2>&1; then
    echo "[OK] Tor Browser (Firefox) beží."
else
    echo "[WARN] Tor Browser momentálne nebeží."
    exit 1
fi

for _ in $(seq 1 22); do
    if ss -tln 2>/dev/null | grep -q ":9150 "; then
        break
    fi
    sleep 2
done

if ss -tln 2>/dev/null | grep -q ":9150 "; then
    echo "[OK] Tor SOCKS5 proxy počúva na 127.0.0.1:9150."
    echo "=== Overenie Tor exit IP cez check.torproject.org ==="
    for attempt in 1 2; do
        RESULT="$(curl -fsS --socks5-hostname 127.0.0.1:9150 --max-time 35 https://check.torproject.org/api/ip 2>/dev/null || true)"
        if echo "${RESULT}" | grep -q '"IsTor":true'; then
            echo "${RESULT}"
            exit 0
        fi
        if [ "${attempt}" -eq 1 ]; then
            echo "[INFO] Tor okruh sa ešte dokončuje, skúšam znova o 5s..."
            sleep 5
        fi
    done
    echo "[WARN] Nepodarilo sa overiť check.torproject.org/api/ip do časového limitu."
    exit 1
else
    echo "[WARN] Port 9150 ešte nepočúva (Tor sa práve pripája alebo čaká na Connect)."
    exit 1
fi
