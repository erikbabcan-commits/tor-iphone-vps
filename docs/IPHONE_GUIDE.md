# Návod pre iPhone (Nastavenie a ovládanie)

Tento sprievodca ťa prevedie pripojením iPhonu k tvojmu VPS Tor Browseru.

---

## 1. Zapnutie šifrovaného tunela na iPhone

### Ak si na VPS vybral **Tailscale**:
1. Stiahni z App Store oficiálnu aplikáciu **Tailscale**.
2. Prihlás sa rovnakým účtom ako na VPS.
3. Prepni prepínač v aplikácii na **Connected**.

### Ak si na VPS vybral **WireGuard**:
1. Stiahni z App Store oficiálnu aplikáciu **WireGuard**.
2. Otvor aplikáciu -> klepni na **`+`** -> **Create from QR code**.
3. Na VPS spusti `./scripts/05-iphone-qr.sh` a naskenuj WireGuard QR kód z terminálu.
4. Povoľ pridanie VPN konfigurácie cez Face ID a prepni tunel na **Active**.

---

## 2. Otvorenie Tor Browsera v Safari a pridanie na plochu (ako appka)

1. Na VPS spusti `./scripts/05-iphone-qr.sh`, aby si videl presnú URL adresu, používateľské meno a heslo.
2. Naskenuj URL QR kód kamerou iPhonu (alebo zadaj URL ručne do **Safari**).
   - *Poznámka pre WireGuard / lokálne HTTPS:* Ak sa zobrazí varovanie o vlastnom certifikáte (*This Connection Is Not Private*), klepni na **Zobraziť podrobnosti** -> **Navštíviť túto webovú stránku**. Spojenie je stále 100 % šifrované WireGuardom aj TLS.
   - *Voliteľný PWA režim bez varovania v WireGuarde:* Skript na VPS vygeneroval profil `secrets/tor-vps-ca.mobileconfig`. Ak si ho pošleš do iPhonu (AirDrop / Súbory), nainštaluješ v **Nastavenia -> Všeobecné -> VPN a správa zariadenia** a zapneš dôveru v **Nastavenia -> Všeobecné -> Informácie -> Nastavenia dôveryhodnosti certifikátov**, bude fungovať aj celoobrazovková ikona „Pridať na plochu“ bez akýchkoľvek TLS varovaní.
   - *Poznámka pre Tailscale Serve:* Certifikát je automaticky dôveryhodný (`*.ts.net`), žiadne varovanie sa nezobrazí.
3. Zadaj **meno** (`toruser`) a vygenerované **heslo** z výstupu `./scripts/05-iphone-qr.sh`.
4. **Tip pre celoobrazovkový režim (PWA):**
   - V Safari klepni na ikonu **Zdieľať** (štvorček so šípkou hore) -> **Pridať na plochu (Add to Home Screen)**.
   - Odteraz máš na ploche iPhonu ikonu, ktorá otvorí Tor Browser bez adresného riadku Safari na celú obrazovku.

---

## 3. Ako ovládať desktopový Tor Browser na obrazovke iPhonu

V ľavej časti obrazovky má KasmVNC malé vysúvacie bočné menu (ikona šípky/ovládača):

| Ovládací prvok | Použitie na iPhone |
|---|---|
| **Klávesnica (ikona klávesnice)** | Otvorí iOS klávesnicu na písanie do adresného riadku alebo vyhľadávania. |
| **Pravý klik / Dlhý dotyk** | Krátky dotyk = ľavý klik. Na pravý klik podrž prst dlhšie alebo prepni režim myši v menu. |
| **Schránka (Clipboard)** | V bočnom paneli KasmVNC vieš vložiť skopírovaný text z iPhonu do Tor Browsera a naopak. |
| **Kvalita / Scaling** | V nastaveniach KasmVNC nechaj zapnuté **Remote Resize** – pri otočení iPhonu na ležato/stojato sa okno automaticky prispôsobí. |

---

## 4. Prvý štart a kontrola v Tor Browseri

1. Ak je zapnuté `TOR_AUTO_CONNECT=true`, Tor Browser sa po štarte sám pripojí do siete Tor (inak klepni na **Connect**).
2. Over svoju anonymitu na `https://check.torproject.org` – musí zobraziť zelené *"Congratulations. This browser is configured to use Tor."*
3. **Odporúčané bezpečnostné nastavenie:**
   - Klepni na ikonu **štítu** vpravo hore -> **Settings** -> vyber **Safer** alebo **Safest** (vypne rizikový JavaScript na neznámych stránkach).
4. **Nová identita (New Identity):**
   - Ikona **metličky** vpravo hore vyčistí cookies, taby a prepne na nový Tor okruh.
   - Alebo z terminálu na VPS spusti `docker compose restart tor-browser` (v režime Ephemeral sa vymaže úplne celá RAM relácia).
