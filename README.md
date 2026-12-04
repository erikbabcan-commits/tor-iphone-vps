# Tor Browser na VPS -> iPhone (Self-Hosted)

Plnohodnotný linuxový **Tor Browser (16.0.3)** s reálnym Gecko jadrom bežiaci v izolovanom kontajneri na tvojom **VPS** (Ubuntu, Debian, Fedora), bezpečne streamovaný do **iPhonu** cez šifrovaný tunel (**WireGuard** alebo **Tailscale**) a **KasmVNC (1.5.2)**.

Prečo toto riešenie?
- Na iOS Apple vynucuje jadro WebKit (Safari), takže žiadna natívna iOS appka nemá rovnaký fingerprint ako desktopový Tor Browser.
- Tu beží **skutočný desktopový Tor Browser** na serveri, kryptograficky overený oficiálnym GPG kľúčom Tor Projectu (`EF6E286DDA85EA2A4BA7DE684E2C6E8793298290`).
- Na iPhone nezostávajú **žiadne dáta, cookies, cache ani história**.
- V predvolenom režime `TOR_EPHEMERAL_SESSION=true` beží celý profil na serveri iba v RAM (`/dev/shm`), takže po reštarte sa vymaže všetko aj na VPS.

---

## Nasadenie na VPS jedným príkazom

Prihlás sa na svoje VPS (Ubuntu 22.04/24.04, Debian 12/13 alebo Fedora) a spusti **len tieto príkazy**:

### Možnosť 1: Z GitHub repozitára (WireGuard + QR kód pre iPhone)
```bash
git clone https://github.com/erikbabcan-commits/tor-iphone-vps.git && cd tor-iphone-vps && sudo bash setup.sh --tunnel wireguard
```

### Možnosť 2: S Tailscale tunelom (automatické Let's Encrypt HTTPS bez varovaní v Safari)
```bash
git clone https://github.com/erikbabcan-commits/tor-iphone-vps.git && cd tor-iphone-vps && sudo bash setup.sh --tunnel tailscale
```

### Možnosť 3: Prenos jedného súboru bez Gitu (`tor-vps-installer.sh`)
Na lokálnom stroji vygeneruješ balík cez `./scripts/build-portable-bundle.sh`, skopíruješ na VPS a spustíš:
```bash
bash tor-vps-installer.sh --tunnel wireguard
```

Skript `setup.sh` automaticky bez ručných zásahov:
1. Nainštaluje Docker/Podman, Compose, `wireguard-tools`, `qrencode` a firewall (`ufw`/`firewalld`, pričom ochráni aktívne SSH porty).
2. Pre malé VPS (< 3 GB RAM) vytvorí 2 GB swap, aby Firefox nespadol na OOM.
3. Nastaví WireGuard (alebo Tailscale), vygeneruje SAN TLS certifikát (+ voliteľný `.mobileconfig` pre iOS PWA).
4. Stiahne a GPG-overí Tor Browser `16.0.3`, zostaví kontajner, nastaví auto-štart po reštarte VPS (`tor-iphone-vps.service`).
5. Overí `IsTor: true` a vypíše **prihlasovacie údaje + QR kódy** priamo pre iPhone.

---

## Pripojenie z iPhonu
Postupuj podľa [docs/IPHONE_GUIDE.md](docs/IPHONE_GUIDE.md).

---

## Štruktúra projektu

```text
tor-iphone-vps/
├── setup.sh                      # Jednokrokový A-po-Z orchestrátor pre VPS
├── BACKLOG.md                    # Kompletný projektový backlog
├── compose.yml                   # Docker / Podman Compose stack s hardeningom
├── .env.example                  # Šablóna premenných prostredia
├── docker/
│   ├── Dockerfile                # Multi-arch Debian Bookworm + KasmVNC 1.5.2 + GPG-overený Tor Browser
│   ├── config/
│   │   ├── kasmvnc.yaml          # Mobilná konfigurácia KasmVNC (resize, TLS, schránka)
│   │   ├── openbox-rc.xml        # Bezokrajové maximalizované zobrazenie pre iPhone
│   │   └── xstartup              # Spúšťač a watchdog pre Tor Browser
│   └── scripts/
│       ├── entrypoint.sh         # TLS cert, kasmvncpasswd, RAM/persistent profil, štart VNC
│       ├── healthcheck.sh        # Kontrola živosti KasmVNC a Xvnc
│       └── tor-check.sh          # Kontrola Tor SOCKS5 a exit IP cez check.torproject.org
├── scripts/
│   ├── _common.sh                # Spoločná detekcia OS, Docker/Podman, SSH portov a SAN TLS CA
│   ├── 00-check-prereqs.sh       # Audit hostiteľa
│   ├── 01-vps-bootstrap.sh       # Neinteraktívna inštalácia balíkov, swapu a firewallu
│   ├── 02-setup-tunnel.sh        # Nastavenie WireGuard / Tailscale (+ QR + CA)
│   ├── 03-deploy.sh              # Generovanie hesla, build, štart a systemd auto-štart
│   ├── 04-verify-e2e.sh          # End-to-End verifikácia (health, firewall, SAN TLS, Tor IP)
│   ├── 05-iphone-qr.sh           # Výpis URL, mena, hesla a QR kódov pre iPhone
│   └── build-portable-bundle.sh  # Generátor jednosúborového inštalátora
└── docs/
    ├── IPHONE_GUIDE.md           # Návod na nastavenie a ovládanie na iPhone
    └── SECURITY_MODEL.md         # Bezpečnostný model a OpSec pravidlá
```

---

## Užitočné príkazy na VPS po inštalácii

```bash
# Zobrazenie URL, mena, hesla a QR kódu kedykoľvek neskôr
./scripts/05-iphone-qr.sh

# Okamžité vymazanie session a nová čistá identita (reštart kontajnera)
sudo docker compose restart tor-browser

# Kontrola stavu a Tor exit IP
./scripts/04-verify-e2e.sh
```
