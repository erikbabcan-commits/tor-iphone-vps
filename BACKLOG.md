# Kompletný projektový Backlog: Tor Browser (VPS) -> iPhone

Tento dokument obsahuje kompletný plán vývoja, nasadenia, bezpečnostného vytvrdenia (hardening) a prevádzky pre projekt **Tor Browser na VPS ovládaný z iPhonu** (Nápad 2: plnohodnotné linuxové Gecko jadro bez iOS WebKit obmedzení).

---

## Prehľad architektúry

```text
+-----------------------+        Šifrovaný tunel         +-------------------------------------------+
|        iPhone         |   (Tailscale / WireGuard)      |              VPS (Linux)                  |
|                       | =============================> |                                           |
|  - Tailscale / WG app |     HTTPS / WSS (TLS)          |  Firewall (len SSH + WireGuard/Tailscale) |
|  - Safari (PWA ikona) |     Port 6901 via tunnel IP    |  Docker / Podman Kontajner:               |
|  - Žiadne lokálne     | <============================= |    - KasmVNC 1.5.2 (touch + auto-resize)  |
|    Tor dáta/stopy     |     Obraz + dotyky + clipboard |    - Openbox (bezokrajový fullscreen)     |
|                       |                                |    - Official Tor Browser 16.0.3 (GPG)    |
+-----------------------+                                +-------------------------------------------+
```

---

## Epik 1: Príprava prostredia a VPS Bootstrap (Host)
| ID | Úloha | Priorita | Popis a akceptačné kritériá | Stav |
|---|---|---|---|---|
| **INF-01** | Detekcia OS a architektúry | P0 | Skript `00-check-prereqs.sh` overí Fedora / Ubuntu / Debian, architektúru (`x86_64` / `aarch64`), RAM (>= 1.5 GB), voľný disk (>= 6 GB) a `/dev/net/tun`. | Hotové |
| **INF-02** | Inštalácia balíkov a runtime | P0 | Skript `01-vps-bootstrap.sh` neinteraktívne nainštaluje Docker/Podman + Compose plugin, `curl`, `gnupg`, `openssl`, `qrencode`, `wireguard-tools`, firewall (`ufw`/`firewalld`) s detekciou SSH portov. | Hotové |
| **INF-03** | Host firewall hardening | P0 | Zakázať verejný prístup na port `6901` z internetu. Verejne povoliť iba aktívne SSH porty a WireGuard UDP (51820) alebo Tailscale. | Hotové |
| **INF-04** | Swap a OOM ochrana pre malé VPS | P1 | Ak má VPS < 3 GB RAM, automaticky vytvoriť 2 GB `/swapfile` (s bezpečným fallbackom na LXC/OpenVZ). | Hotové |
| **INF-05** | Jednokrokový orchestrátor a Systemd | P0 | `setup.sh` vykoná celý pipeline od A po Z bez zásahu používateľa; `tor-iphone-vps.service` zabezpečí štart až po `wg-quick@wg0` / `tailscaled` pri reštarte VPS. | Hotové |

---

## Epik 2: Kontajner s reálnym Tor Browserom (Supply Chain & Security)
| ID | Úloha | Priorita | Popis a akceptačné kritériá | Stav |
|---|---|---|---|---|
| **CNT-01** | Multi-arch Dockerfile (Debian Bookworm) | P0 | Podpora `amd64` aj `arm64` VPS. Obsahuje všetky GTK3, NSS, Mesa/GL, X11, ALSA a font knižnice potrebné pre Tor Browser a KasmVNC. | Hotové |
| **CNT-02** | Kryptografické overenie Tor Browsera | P0 | Sťahovanie priamo z `dist.torproject.org` vrátane `.tar.xz.asc` a import oficiálneho Tor Browser Signing Key (`EF6E286DDA85EA2A4BA7DE684E2C6E8793298290`). Build zlyhá, ak podpis nesedí. | Hotové |
| **CNT-03** | Neprivilegovaný beh (Non-root) | P0 | Kontajner beží pod používateľom `toruser` (UID 1000), s `cap_drop: ALL` a `no-new-privileges:true`. | Hotové |
| **CNT-04** | Ephemeral RAM Session (Anti-Forensics) | P0 | V predvolenom režime (`TOR_EPHEMERAL_SESSION=true`) beží profil v `tmpfs` (RAM). Po reštarte/zastavení kontajnera nezostane na disku žiadna história ani cookies. | Hotové |
| **CNT-05** | Healthcheck a diagnostika Tor siete | P1 | `healthcheck.sh` overuje živý Xvnc/KasmVNC port aj proces Tor; `tor-check.sh` testuje reálny exit IP cez `check.torproject.org` a pripojenie cez SOCKS5 `127.0.0.1:9150`. | Hotové |

---

## Epik 3: Mobilné UX pre iPhone (KasmVNC + Openbox)
| ID | Úloha | Priorita | Popis a akceptačné kritériá | Stav |
|---|---|---|---|---|
| **UX-01** | KasmVNC v1.5.2 SAN TLS konfigurácia | P0 | Automaticky generovaná lokálna CA + SAN TLS certifikát (`secrets/tls/`) alebo Tailscale TLS certifikát (HTTPS/WSS), vynútené `Basic Auth` heslo z `.env`. | Hotové |
| **UX-02** | Bezokrajový Openbox pre malý displej | P0 | `openbox-rc.xml` automaticky maximalizuje okno Tor Browsera bez titulnej lišty (`decorations=no`), aby sa využil každý pixel iPhonu. | Hotové |
| **UX-03** | Dynamické prispôsobenie rozlíšenia | P0 | `allow_resize: true` v `kasmvnc.yaml` – pri otočení iPhonu na výšku/šírku sa okno prispôsobí viewportu. | Hotové |
| **UX-04** | Watchdog automatický reštart browsera | P1 | Ak používateľ zavrie Tor Browser alebo klikne na zatvorenie okna, `xstartup` ho automaticky po 1 sekunde čisto spustí znova (nová čistá identita). | Hotové |
| **UX-05** | Podpora slovenčiny a emoji fontov | P2 | Balíky `fonts-noto-core`, `fonts-noto-color-emoji`, `fonts-liberation`, `fonts-dejavu-core` pre správne vykreslenie slovenských znakov a webov. | Hotové |

---

## Epik 4: Šifrovaný tunel (VPS <-> iPhone)
| ID | Úloha | Priorita | Popis a akceptačné kritériá | Stav |
|---|---|---|---|---|
| **TUN-01** | Režim Tailscale + Tailscale Serve | P0 | Skript `02-setup-tunnel.sh` nainštaluje Tailscale na VPS a cez `tailscale serve` vystaví kontajner s platným TLS certifikátom (`*.ts.net`) bez varovaní v Safari. | Hotové |
| **TUN-02** | Režim WireGuard (100% self-hosted) | P0 | Alternatívny režim bez tretích strán: vygeneruje serverové aj klientské kľúče, nastaví `wg0` rozhranie, vytvorí `.mobileconfig` pre iOS a vypíše **QR kód** pre iPhone WireGuard aplikáciu. | Hotové |
| **TUN-03** | Overenie nulovej expozície do internetu | P0 | `04-verify-e2e.sh` overí, že `6901` počúva iba na tunelovej/lokálnej IP (`127.0.0.1` alebo WG IP), nikdy na verejnej IPv4/IPv6 adrese VPS. | Hotové |

---

## Epik 5: iPhone Onboarding a Dokumentácia (A po Z)
| ID | Úloha | Priorita | Popis a akceptačné kritériá | Stav |
|---|---|---|---|---|
| **IOS-01** | Sprievodca pre iPhone (PWA/WebClip) | P0 | `docs/IPHONE_GUIDE.md` obsahuje presný návod pre iOS: pripojenie tunela, pridanie Safari záložky na plochu ("Pridať na plochu"), ovládanie klávesnice, gest a schránky v KasmVNC. | Hotové |
| **IOS-02** | QR Onboarding skript | P1 | `05-iphone-qr.sh` zobrazí prihlasovacie údaje, URL a QR kódy v termináli (plus PNG pre WireGuard) pre rýchle naskenovanie kamerou iPhonu. | Hotové |
| **IOS-03** | Bezpečnostná príručka (OpSec) | P1 | `docs/SECURITY_MODEL.md` popisuje model hrozieb, nastavenie Tor Security Level (**Safer** / **Safest**), riziká schránky a pravidlá proti de-anonymizácii. | Hotové |

---

## Epik 6: Testovanie, Verifikácia a Údržba
| ID | Úloha | Priorita | Popis a akceptačné kritériá | Stav |
|---|---|---|---|---|
| **QA-01** | Lokálny build a test na Fedore | P0 | Build kontajnera na lokálnej Fedore cez Podman/Docker, overenie GPG podpisu Tor Browsera a štartu KasmVNC. | Hotové |
| **QA-02** | E2E kontrola Tor konektivity a TLS | P0 | Skript `04-verify-e2e.sh` vráti zelený výsledok pre všetky služby vrátane `IsTor: true` a SAN certifikátu. | Hotové |
| **OPS-01** | Jednorazový príkaz na aktualizáciu a balíkovanie | P1 | Aktualizácia zmenou `TOR_BROWSER_VERSION` v `.env` + `compose build --no-cache`; `build-portable-bundle.sh` vygeneruje jednosúborový inštalátor. | Hotové |
