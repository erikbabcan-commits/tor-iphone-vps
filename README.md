# Tor Browser na VPS -> iPhone (Self-Hosted)

Plnohodnotný linuxový **Tor Browser (16.0.3)** s reálnym Gecko jadrom bežiaci v izolovanom kontajneri na tvojom **VPS** (alebo Fedore), bezpečne streamovaný do **iPhonu** cez šifrovaný tunel (**Tailscale** alebo **WireGuard**) a **KasmVNC (1.5.2)**.

Prečo toto riešenie?
- Na iOS Apple vynucuje jadro WebKit (Safari), takže žiadna natívna iOS appka nemá rovnaký fingerprint ako desktopový Tor Browser.
- Tu beží **skutočný desktopový Tor Browser** na serveri, overený oficiálnym GPG kľúčom Tor Projectu (`EF6E286DDA85EA2A4BA7DE684E2C6E8793298290`).
- Na iPhone nezostávajú **žiadne dáta, cookies, cache ani história**.
- V predvolenom režime `TOR_EPHEMERAL_SESSION=true` beží celý profil na serveri iba v RAM (`tmpfs`), takže po reštarte sa vymaže všetko aj na VPS.

---

## Štruktúra projektu

```text
tor-iphone-vps/
├── BACKLOG.md                    # Kompletný projektový backlog (Epiky INF, CNT, UX, TUN, IOS, QA)
├── README.md                     # Tento návod od A po Z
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
│   ├── _common.sh                # Spoločná detekcia OS, architektúry a Docker/Podman
│   ├── 00-check-prereqs.sh       # Audit hostiteľa (RAM, swap, disk, TUN, nástroje)
│   ├── 01-vps-bootstrap.sh       # Inštalácia balíkov, Docker/Podman, swap, firewall (UFW/firewalld)
│   ├── 02-setup-tunnel.sh        # Nastavenie Tailscale alebo WireGuard (+ QR kód pre iPhone)
│   ├── 03-deploy.sh              # Generovanie tajného hesla, build a štart kontajnera
│   ├── 04-verify-e2e.sh          # End-to-End verifikácia (health, firewall, Tor IP)
│   └── 05-iphone-qr.sh           # Výpis URL, mena, hesla a QR kódu pre iPhone
└── docs/
    ├── IPHONE_GUIDE.md           # Návod na nastavenie a ovládanie na iPhone
    └── SECURITY_MODEL.md         # Bezpečnostný model, OpSec pravidlá a ochrana súkromia
```

---

## Rýchly štart na VPS (od A po Z)

### Krok 1: Prenos projektu na VPS a kontrola prostredia
```bash
git clone <tvoje-repo> tor-iphone-vps   # alebo scp -r z Fedory na VPS
cd tor-iphone-vps
chmod +x scripts/*.sh
./scripts/00-check-prereqs.sh
```

### Krok 2: Inštalácia všetkých balíkov, knižníc, swapu a firewallu
Podporuje **Ubuntu**, **Debian** aj **Fedora/RHEL** (`x86_64` aj `arm64`):
```bash
./scripts/01-vps-bootstrap.sh
```

### Krok 3: Nastavenie šifrovaného tunela (VPS <-> iPhone)
Vyber si jednu z možností:
```bash
# Možnosť A (Najjednoduchšie – odporúčané): Tailscale + automatické HTTPS
./scripts/02-setup-tunnel.sh --mode tailscale

# Možnosť B (100% bez tretích strán): Vlastný WireGuard + QR kód pre iPhone
./scripts/02-setup-tunnel.sh --mode wireguard

# Možnosť C (Len lokálny test na Fedore bez VPS):
./scripts/02-setup-tunnel.sh --mode local
```

### Krok 4: Build a spustenie Tor Browser kontajnera
```bash
./scripts/03-deploy.sh
```
Skript automaticky vygeneruje silné náhodné heslo v `.env`, overí PGP podpis stiahnutého Tor Browsera, zostaví obraz a zobrazí QR kód + prihlasovacie údaje.

### Krok 5: Overenie funkčnosti (E2E test)
```bash
./scripts/04-verify-e2e.sh
```

### Krok 6: Pripojenie z iPhonu
Postupuj podľa [docs/IPHONE_GUIDE.md](docs/IPHONE_GUIDE.md).

---

## Užitočné prevádzkové príkazy

```bash
# Zobrazenie URL, mena, hesla a QR kódu kedykoľvek neskôr
./scripts/05-iphone-qr.sh

# Okamžité vymazanie session a nová čistá identita (reštart kontajnera)
docker compose restart tor-browser   # alebo: podman-compose restart tor-browser

# Kontrola Tor exit IP priamo v kontajneri
docker exec tor-iphone-browser /usr/local/bin/tor-check.sh

# Aktualizácia na novšiu verziu Tor Browsera (uprav TOR_BROWSER_VERSION v .env)
docker compose build --no-cache && docker compose up -d
```
