# Bezpečnostný model a OpSec príručka

## 1. Čo toto riešenie rieši (a lepšie než natívna iOS appka)

1. **Skutočný Tor Browser Fingerprint:**
   - Bežné iOS prehliadače (aj *Onion Browser*) musia používať WebKit jadro z iOS. Weby vedia rozpoznať, že ide o iPhone.
   - V tomto riešení beží oficiálny linuxový **Tor Browser** (Gecko/Firefox ESR) s jednotným fingerprintom miliónov desktopových používateľov.
2. **Nulové stopy v telefóne:**
   - iPhone prijíma iba šifrovaný obrazový stream (KasmVNC cez TLS vnútri WireGuard/Tailscale tunela).
   - Na iPhone sa neukladajú `.onion` adresy, cache, cookies, stiahnuté súbory ani DNS požiadavky v systéme iOS.
3. **Ephemeral RAM session na VPS (`TOR_EPHEMERAL_SESSION=true`):**
   - Pracovné dáta Tor Browsera sa pri štarte skopírujú do `/dev/shm` (RAM `tmpfs`). Pri zastavení alebo reštarte kontajnera sa profil z pamäte zmaže.

---

## 2. Architektúra vrstiev ochrany

1. **Vrstva 1 – Firewall na VPS:** Port `6901` je blokovaný z verejného internetu (`BIND_IP` viazané výhradne na `127.0.0.1` alebo IP tunela `10.66.66.1`).
2. **Vrstva 2 – Šifrovaný tunel (WireGuard / Tailscale):** Nikto z internetu nevidí ani len prihlasovaciu obrazovku KasmVNC.
3. **Vrstva 3 – KasmVNC TLS + Basic Auth:** Komunikácia v tuneli je dodatočne šifrovaná cez HTTPS/WSS a chránená 20-znakovým náhodným heslom + ochranou proti brute-force (`blacklist_threshold: 5`).
4. **Vrstva 4 – Izolovaný kontajner:** Neprivilegovaný používateľ `toruser`, `cap_drop: ALL`, `no-new-privileges:true`, kryptograficky overená inštalácia cez Tor Project PGP kľúč.
5. **Vrstva 5 – Sieť Tor:** Všetok webový prenos z prehliadača ide cez sieť Tor (nie z IP adresy VPS do cieľového webu).

---

## 3. Čo treba dodržiavať (OpSec pravidlá)

* **Neprihlasuj sa do osobných účtov** (Google, osobný e-mail, sociálne siete) v tej istej Tor relácii, kde prehliadaš citlivé stránky.
* **Nastav Security Level na `Safer` alebo `Safest`:** Väčšina zraniteľností prehliadača mieri na JavaScript a JIT.
* **Pozor na VPS poskytovateľa:** VPS vidí, že z neho odchádza šifrovaná Tor prevádzka (vstup do Tor uzla), ale nevidí, aké stránky vnútri Tor siete navštevuješ. Nikdy na tom istom VPS nehosťuj verejné služby pod svojím menom, ak potrebuješ vysokú anonymitu, alebo platbu za VPS rieš anonymne.
* **Schránka (Clipboard):** Kopírovanie medzi iPhonom a KasmVNC je pohodlné, ale v prípade maximálnej opatrnosti vieš v `docker/config/kasmvnc.yaml` clipboard vypnúť (`enabled: false`).
* **Súbory a PDF:** Neotváraj stiahnuté PDF alebo dokumenty mimo izolovaného kontajnera (môžu obsahovať sledovacie odkazy mimo Tor siete).
