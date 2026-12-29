<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | **Nederlands** | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Snelstart

Elk apparaat in uw huis, privé en veilig, via een VPN in ongeveer tien minuten. Twee delen: stel eerst uw router in, daarna uw netwerk. Weet u niet zeker van een stap? Volg dan de link erbij, alles wordt uitgelegd in [README](README.nl.md).

**U hebt nodig:** een bestaand PIA-abonnement (de app gebruikt uw PIA-gebruikersnaam en -wachtwoord, en u betaalt PIA niets extra's) en een ASUS-router die WireGuard ondersteunt (de meeste wel, maar niet alle, met ASUS- of Merlin-firmware). Op fabrieksfirmware hebt u ook een USB-stick nodig. Installeer de app ([3](README.nl.md#3-pre-built-release)). Geen ASUS-router? Ga dan naar stap 10.

> [!IMPORTANT]
> Voor het wijzigen van uw router is een eenmalige ontgrendeling nodig, die voor altijd geldt.
>
> - **Gratis voor iedereen, voor altijd:** [STANDALONE](https://www.exponentiallydigital.com/app/standalone)-configuraties, [NETWERK](https://www.exponentiallydigital.com/app/network) en de snelheidstests, en het bekijken van de VPN's van uw router via [BEHEREN](https://www.exponentiallydigital.com/app/manage), [APPARATEN](https://www.exponentiallydigital.com/app/devices), [DNS](https://www.exponentiallydigital.com/app/dns) en uw [ROUTERLOGBOEK](https://www.exponentiallydigital.com/app/router-log). U kunt altijd een [VPN](https://www.exponentiallydigital.com/app/manage) of een [WATCHDOG](https://www.exponentiallydigital.com/app/watchdog) UITSCHAKELEN of VERWIJDEREN, en met [DEÏNSTALLEREN](https://www.exponentiallydigital.com/app/settings) alles verwijderen wat de app op uw router heeft gezet; uw ingestelde VPN's blijven bewaard.
> - **Heeft de ontgrendeling nodig:** het doorvoeren van wijzigingen op uw router. De eerste keer dat u op iets tikt dat dat doet, biedt de app de ontgrendeling aan. Eén betaling, voor altijd. Geen abonnement, nooit. U koopt hem in de app, los van uw PIA-abonnement. Er wordt niets gevolgd. Geen advertentie-ID en nooit advertenties.
> - **Wilt u alles gratis?** Bouw de app zelf: de broncode staat op GitHub, met bouwinstructies. Liever niet? Ontgrendel de app één keer en in ongeveer tien minuten, en voor de prijs van een paar koppen koffie, kan elk apparaat in uw huis een VPN gebruiken die zichzelf opnieuw opbouwt wanneer de sleutel van PIA verloopt. Zo helpt u ook om de ondersteuning en ontwikkeling voort te zetten.

> [!TIP]
>
> - Open op elk scherm het **hamburgermenu** ([5.12](README.nl.md#512-hamburger-menu)) om snel naar zaken als het APP-LOGBOEK of ROUTERLOGBOEK te gaan, en ga daarna terug naar waar u was.
> - Zet op **Android** batterijoptimalisatie UIT. Blijf op **iOS** op elk scherm dat **wijzigingen** op uw router toepast, tot het wachtsymbool is verdwenen ([6](README.nl.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Stel uw router in

In de webinterface van de router, via een browser ([4.1](README.nl.md#41-enabling-prerequisites)):

1. **Maak een back-up van de configuratie van uw router:** via Geavanceerde instellingen → Beheer → Restore/Save/Upload Setting → Save setting ([5](README.nl.md#5-using-the-app)). Het bestand bevat elk wachtwoord en elke sleutel die uw router bewaart, dus bewaar het op een plek waar niemand anders bij kan.
2. **Zet SSH aan:** Geavanceerde instellingen → Beheer → Systeem → Service → Enable SSH (alleen LAN), en klik daarna op **Apply** (Toepassen). Laat de poort op 22 staan, of noteer de poort die u kiest: u hebt die nodig in stap 5.
3. **Alleen fabrieksfirmware:** steek een USB-stick met enkele honderden MB vrije ruimte in de router (NTFS, FAT32 of ext4, niet exFAT, [4.1.2](README.nl.md#412-preparing-the-usb-stick)), klik op **USB Application** en installeer **Download Master** ([4.1.3](README.nl.md#413-installing-download-master)). Dat duurt ongeveer twee minuten, afhankelijk van uw internetsnelheid. Laat het daarna met rust.
4. **Alleen Merlin-firmware:** controleer of *Enable JFFS custom scripts and config* aanstaat onder Beheer → Systeem → Basic Config.

<a id="2-set-up-your-network"></a>

### 2. Stel uw netwerk in

Waarom elk apparaat toewijzen? Een toegewezen apparaat gebruikt zijn tunnel of niets, dus het valt niet terug op uw internetverbinding zonder VPN. De standaardverbinding vangt dan alles nieuws op.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["UW APPARATEN"] -- "toegewezen" --> W5["wgc5: Melbourne"]
  N["NIEUWE APPARATEN"] -- "standaard" --> W5
  T["TABLET"] -- "toegewezen" --> W1["wgc1: Sydney"]

  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  classDef askP fill:#BBDC17,stroke:#BBDC17,color:#1A1D2E
  classDef askN fill:#FD55AC,stroke:#FD55AC,color:#1A1D2E
  classDef askT fill:#19D7F9,stroke:#19D7F9,color:#1A1D2E
  class W5 wgc5
  class W1 wgc1
  class P askP
  class N askN
  class T askT
  linkStyle 0 stroke:#809710,stroke-width:2px
  linkStyle 1 stroke:#FD41A2,stroke-width:2px
  linkStyle 2 stroke:#059CB7,stroke-width:2px
```

</div>

<p align="center"><em>Wijs alle apparaten die u bezit toe. De standaardverbinding vangt alles nieuws op, totdat u ook dat toewijst.</em></p>

Hebt u de app op uw telefoon geïnstalleerd? Tik op de schermnaam hieronder om het scherm te openen.

5. **[WATCHDOG](https://www.exponentiallydigital.com/app/watchdog)**, in het hoofdmenu, controleert de tunnel met het interval dat u kiest en maakt, wanneer de sleutel van PIA periodiek verloopt, een nieuwe aan. Vervang het vooraf ingevulde adres door het IP-adres van uw router, bijvoorbeeld `192.168.50.1` (het IP-adres van uw router staat op de webpagina van de router onder LAN → LAN-IP, in het veld **IP address** (IP-adres)), en voer de gebruikersnaam en het wachtwoord in die u gebruikt om in te loggen op de webpagina van de router. Hebt u de SSH-poort gewijzigd, voeg die dan na een dubbele punt toe: `192.168.50.1:2222`. Tik daarna op **VERBINDEN MET ROUTER**. Op fabrieksfirmware vraagt de app, zodra hij is ontgrendeld, of hij twee kleine hulpprogramma's mag installeren: sta dat toe ([4.1.4](README.nl.md#414-installing-the-helper-binaries)). Als u bij MAKEN/BEWERKEN ontgrendelt, ga dan terug naar het hoofdmenu en open WATCHDOG opnieuw, zodat de app het kan vragen.
6. Kies **wgc5**, en tik daarna op **MAKEN/BEWERKEN**. Kies een PIA-regio in de buurt, voer uw PIA-gebruikersnaam en -wachtwoord in, en laat de pingdoelen en DNS-servers staan die de app voorstelt. Gebruikt uw router al Quad9, vul dan in plaats daarvan `1.1.1.1, 1.0.0.1` in als DNS-servers ([5.2.2](README.nl.md#522-dns-where-your-lookups-go)).

   - *Optioneel*, **e-mailmeldingen**: zet **E-mailmeldingen inschakelen** aan, vul daarna **Van** en **Aan** in (uw e-mailadres), **SMTP-server** `smtp.gmail.com:465`, **SMTP-gebruikersnaam** (uw e-mailadres) en **SMTP-wachtwoord** (een app-wachtwoord, niet uw gewone wachtwoord, [5.3.1](README.nl.md#531-email-alerts)). Tik daarna op **TESTMAIL**.

   Rond af met **OPSLAAN EN INSTALLEREN** ([5.3](README.nl.md#53-watchdog---watchdog-wireguard-configuration)). De router bewaart uw PIA- en e-mailwachtwoorden, zodat de watchdog kan werken zonder de app. Het is klaar als **● ACTIEF** verschijnt ([5.2](README.nl.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Een telefoon toewijzen?** Zet het willekeurige MAC-adres uit voor uw thuis-wifi, voordat u aan stap 7 hieronder begint ([5.4.4](README.nl.md#544-phones-and-random-mac-addresses)).

7. **[APPARATEN](https://www.exponentiallydigital.com/app/devices)**: schakel eerst al uw apparaten in. Stel bovenaan het scherm de **Standaardverbinding** in op **wgc5** ([5.4.3](README.nl.md#543-the-default-connection)). Scrol naar beneden, tik op elk apparaat en kies **wgc5**, en tik daarna onderaan het scherm op **TOEPASSEN**. Staat bij een apparaat "verbind dit apparaat één keer om het toe te wijzen", kom dan terug naar deze stap wanneer het weer aan staat. Ziet u een apparaat niet? Zorg dat het uw netwerk gebruikt, bijvoorbeeld door een webpagina erop te openen, en tik daarna op **VERNIEUWEN** (op Merlin trekt u de lijst naar beneden, [5.4.5](README.nl.md#545-where-the-device-list-comes-from)). De app kan een apparaat een vast adres geven, zodat de toewijzing bij het apparaat blijft ([5.4.2](README.nl.md#542-a-practical-how-to)). Wanneer u de **Standaardverbinding** wijzigt, worden alle tunnels opnieuw gestart; dat duurt tot een minuut (daarna is het verplaatsen van een apparaat vrijwel direct).
8. **[NETWERK](https://www.exponentiallydigital.com/app/network)**: toont waar elke tunnel naar buiten komt en het adres dat dit apparaat gebruikt, zodat u geen externe webpagina nodig hebt. Een toegewezen apparaat hoort uw PIA-regio te tonen, niet uw provider, en uw gebruikelijke sites en aanmeldingen werken gewoon. Hoe snel is het? **SNELHEID TESTEN** op de kaart Router meet uw internetverbinding zonder het VPN, en **SNELHEID TESTEN** op de kaart van een tunnel meet dat VPN. Elke test gebruikt veel data en vraagt eerst om bevestiging ([5.5](README.nl.md#55-network---public-addresses)).

**DNS volgt niet zomaar uw overige verkeer.** Voordat een apparaat een website kan openen, vraagt het het adres van die website op. Dat verzoek heeft zijn eigen servers, zijn eigen instellingen en soms zijn eigen route. Hieronder staat een aanbevolen opzet:

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 139, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS-VERZOEK<br/>wie vraagt het?"]
  Q --> AW5["UW<br/>APPARATEN<br/>(toegewezen)"]
  Q --> AW1["TABLET<br/>(toegewezen)"]
  Q --> ADH["DE<br/>WATCHDOGS"]
  Q --> AS["NIEUWE<br/>APPARATEN,<br/>DE ROUTER"]
  AW5 --> W5["wgc5: Melbourne<br/>(standaardverbinding)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH-<br/>server<br/>Cloudflare"]
  AS --> S["DNS-RESOLVER<br/>(versleuteling aan)<br/>Cloudflare"]
  W5 -.-> WD(["ingesteld in<br/>WATCHDOG"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["ingesteld in<br/>DNS-INSTELLINGEN"])

  classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  classDef resolver fill:#1A1D2E,stroke:#FD55AC,color:#C8C8C8
  classDef doh fill:#1A1D2E,stroke:#699CFC,color:#C8C8C8
  classDef watchdog fill:#1A1D2E,stroke:#699CFC,color:#699CFC
  classDef dns fill:#1A1D2E,stroke:#FD55AC,color:#FD55AC
  class Q step
  class S resolver
  class W5 wgc5
  class W1 wgc1
  class DH doh
  class WD watchdog
  class DS dns
  classDef askW5 fill:#BBDC17,stroke:#BBDC17,color:#1A1D2E
  class AW5 askW5
  classDef askW1 fill:#19D7F9,stroke:#19D7F9,color:#1A1D2E
  class AW1 askW1
  classDef askDH fill:#699CFC,stroke:#699CFC,color:#1A1D2E
  class ADH askDH
  classDef askS fill:#FD55AC,stroke:#FD55AC,color:#1A1D2E
  class AS askS
  linkStyle 0 stroke:#809710,stroke-width:2px
  linkStyle 1 stroke:#059CB7,stroke-width:2px
  linkStyle 2 stroke:#4A7FE0,stroke-width:2px
  linkStyle 3 stroke:#FD41A2,stroke-width:2px
  linkStyle 4 stroke:#809710,stroke-width:2px
  linkStyle 5 stroke:#059CB7,stroke-width:2px
  linkStyle 6 stroke:#4A7FE0,stroke-width:2px
  linkStyle 7 stroke:#FD41A2,stroke-width:2px
  linkStyle 8 stroke:#809710,stroke-width:2px
  linkStyle 9 stroke:#059CB7,stroke-width:2px
  linkStyle 10 stroke:#4A7FE0,stroke-width:2px
  linkStyle 11 stroke:#FD41A2,stroke-width:2px
```

</div>

<p align="center"><em>Wie het verzoek doet, bepaalt welke DNS-servers antwoorden (fabrieksfirmware: op Merlin gebruiken nieuwe apparaten wgc5).</em></p>

9. *Optioneel*, **[DNS-INSTELLINGEN](https://www.exponentiallydigital.com/app/dns-settings)**: kies onder **DNS-RESOLVER** een DNS-resolver (niet Quad9, als uw VPN dat gebruikt, wat standaard zo is), controleer **VERSLEUTELING**, en tik daarna op **OPSLAAN**. De app test daarna een DNS-verzoek en zet uw oude instellingen terug als dat mislukt ([5.6](README.nl.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Meer over DNS staat in [ROUTER-DNS.md](ROUTER-DNS.md).

**Nieuw apparaat?** Het gebruikt wgc5 zodra het verbinding maakt, maar wijs het ook toe. Totdat u dat doet, kan het zonder het VPN het internet op als die tunnel is uitgeschakeld of opnieuw wordt opgebouwd.

**Wilt u één apparaat in een andere regio?** Maak een tweede watchdog aan op **wgc1** en wijs dat apparaat eraan toe.

---

**Geen ASUS-router?**

10. **[STANDALONE](https://www.exponentiallydigital.com/app/standalone)** maakt op uw telefoon een WireGuard-configuratie voor elk apparaat of elke router. Kopieer die naar een WireGuard-app of deel die daarmee ([5.1](README.nl.md#51-standalone---generate-a-pia-wireguard-configuration)). Dat is gratis.

---
