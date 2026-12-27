<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | **Nederlands** | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

## Snelstart

Tien minuten, eenmalig. Alles hieronder wordt in detail uitgelegd in de [README](README.nl.md). Bent u bij een stap ook maar een beetje onzeker? Volg dan de link erbij.

**U hebt nodig:** een bestaand PIA-abonnement (de app gebruikt uw PIA-gebruikersnaam en -wachtwoord, en u betaalt PIA niets extra's) en een ASUS-router met WireGuard in VPN Fusion: fabrieksfirmware 3.0.0.4.388 of nieuwer, of Asuswrt-Merlin. Geen ASUS-router? Ga dan naar stap 11.

> [!IMPORTANT]
> **Kijken is gratis. Uw router wijzigen kost een eenmalige ontgrendeling die voor altijd geldt.**
>
> - **Gratis voor iedereen, voor altijd:** STANDALONE-configuraties, NETWERK en de snelheidstests, en het bekijken van de VPN's, apparaten, DNS en logboeken van uw router. U kunt altijd een VPN of een watchdog UITSCHAKELEN of VERWIJDEREN, en alles verwijderen wat de app op uw router heeft gezet. Uw ingestelde VPN's blijven bewaard.
> - **Vraagt om de ontgrendeling:** een VPN (stap 6) of een watchdog (stap 7) maken, inschakelen of bewerken, TOEPASSEN in APPARATEN (stap 8), OPSLAAN in DNS-INSTELLINGEN (stap 10), VEILIG OPSTARTEN, MAX. ACTIEVE VPN'S, en GENEREREN voor de sleutel van de widget. De eerste keer dat u op een van deze tikt, biedt de app de ontgrendeling aan. Een eenmalige betaling. Geen abonnement, nooit.
>
> U koopt de ontgrendeling in de app, los van uw PIA-abonnement. Er wordt niets gevolgd. Geen advertenties, geen advertentie-ID. De broncode staat op GitHub, en de bouwinstructies zijn goed genoeg om te volgen. Waar u voor betaalt, is dat u dat niet hoeft te doen.

> [!TIP]
> **Goed om te weten:**
> - Open op elk scherm het **hamburgermenu** ([5.12](README.nl.md#512-hamburger-menu)) om snel naar zaken als het APP-LOGBOEK of ROUTERLOGBOEK te gaan. Gebruik daarna de terugknop van uw telefoon of tablet om terug te keren naar waar u was.
> - **Snelkoppeling voor de watchdog** - als u een watchdog installeert op een leeg profiel, maakt dat in één stap ook de configuratie voor dat profiel ([6](README.nl.md#6-notes)).
> - Zet op **Android** batterijoptimalisatie UIT. Blijf op **iOS** op elk scherm dat **wijzigingen** naar uw router toepast, tot het wachtsymbool is gesloten ([6](README.nl.md#6-notes)).
> - **Verplaats** apparaten in APPARATEN ([5.4](README.nl.md#54-devices---assign-rename-disable-and-delete)), niet in de webinterface van de router. Daar blijven ze tijdens het verplaatsen onbeschermd.
> - Zet **IPv6** op de router uit: de app beschermt alleen IPv4, en APPARATEN waarschuwt u als het aan staat.
> - **DNS-INSTELLINGEN** (DNS in het hoofdmenu, [5.6](README.nl.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) stelt de DNS van uw router in vanuit de app, dus u hebt de webinterface van de router niet nodig. Zie [4.2](README.nl.md#42-router-dns-settings) voor instellingen die uw DNS-verzoeken niet aan uw provider geven. DNS wordt uitgebreid behandeld in [ROUTER-DNS.md](ROUTER-DNS.md), ook met diagrammen!

---

## Stap voor stap

**Op de router, eenmaal** ([4.1](README.nl.md#41-enabling-prerequisites)) in de webinterface:

1. **Zet SSH aan:** Geavanceerde instellingen ("Advanced Settings") → Beheer → Systeem ("System") → Service → "Enable SSH" (SSH inschakelen), alleen LAN ("LAN only"), en klik daarna op "Apply" (Toepassen). Laat de poort op 22 staan, of noteer de poort die u kiest: u hebt die nodig in stap 5.
2. **Fabrieksfirmware:** Steek een USB-stick met enkele honderden MB vrije ruimte in de router (NTFS, FAT32 of ext4, niet exFAT, [4.1.2](README.nl.md#412-preparing-the-usb-stick)). Installeer onder USB-toepassing **Download Master** ([4.1.3](README.nl.md#413-installing-download-master)). Dat duurt ongeveer twee minuten, afhankelijk van uw internetsnelheid. Laat het daarna met rust.
3. **Merlin-firmware:** Controleer of "Enable JFFS custom scripts and config" (JFFS-aangepaste scripts en configuratie inschakelen) onder Beheer → Systeem → "Basic Config" (Basisconfiguratie) aanstaat.
4. **Maak een back-up van de configuratie van uw router:** Voordat u voor de eerste keer `BEHEREN`, `WATCHDOG` of `APPARATEN` gebruikt, maakt u via de webinterface een back-up van de configuratie van uw router: Geavanceerde instellingen -> Beheer -> "Restore/Save/Upload Setting" (Instelling herstellen/opslaan/uploaden) -> "Save setting" (Instelling opslaan) ([5](README.nl.md#5-using-the-app)). Het bestand bevat elk wachtwoord en elke sleutel die uw router bewaart, dus zet het op een privé-plek.

**In de app:**

5. **BEHEREN:** Vervang het vooraf ingevulde adres door het IP-adres van uw router, bijvoorbeeld `192.168.50.1`. Het IP-adres van uw router staat op de webpagina van de router onder LAN → LAN-IP, in het veld **IP address** (IP-adres). Voer daarna de gebruikersnaam en het wachtwoord in die u gebruikt om in te loggen op de webpagina van de router. Hebt u de SSH-poort gewijzigd, voeg die dan na een dubbele punt toe: `192.168.50.1:2222`. Tik daarna op **VERBINDEN MET ROUTER**. Op fabrieksfirmware vraagt de app of hij twee kleine hulpprogramma's mag installeren. Sta dat toe ([4.1.4](README.nl.md#414-installing-the-helper-binaries)). De app vraagt dat pas als hij is ontgrendeld, dus u ziet dit misschien pas bij stap 7.
6. Gebruik **MAKEN** om een VPN op **wgc5** aan te maken: kies een regio, voer uw PIA-gebruikersnaam en -wachtwoord in als dat wordt gevraagd, laat de twee ping-doelen staan die de app voorstelt, en tik daarna op **INSCHAKELEN**. Geef het VPN andere DNS-servers dan die van uw router zelf. Anders kan een gestopte tunnel de DNS-verzoeken voor elk apparaat laten mislukken ([5.2.2](README.nl.md#522-dns-where-your-lookups-go)). Het is klaar als **● ACTIEF** verschijnt ([5.2](README.nl.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **WATCHDOG** (in het hoofdmenu): die controleert de tunnel met het interval dat u kiest. Als de sleutel van PIA periodiek verloopt, maakt hij een nieuwe. Kies **wgc5** en **MAKEN/BEWERKEN**. (Optioneel) Zet e-mailmeldingen aan om te horen wanneer dat gebeurt. Vul de velden Van en Aan in, uw e-mailadres dus, de SMTP-server `smtp.gmail.com:465`, de SMTP-gebruikersnaam (uw e-mailadres) en een **app-wachtwoord** ([5.3.1](README.nl.md#531-email-alerts)). Gebruik dus niet uw gewone wachtwoord. Tik daarna op **TESTMAIL**. Rond af met **OPSLAAN EN INSTALLEREN** ([5.3](README.nl.md#53-watchdog---watchdog-wireguard-configuration)). De router bewaart uw PIA- en e-mailwachtwoorden, zodat de watchdog zonder de app kan werken.
8. **APPARATEN**: tik op een apparaat, kies **wgc5**, scrol naar beneden en tik op **TOEPASSEN**. Er kan staan dat de app het apparaat een vast adres geeft. Uw router onthoudt het adres, zodat het apparaat het behoudt, want een toewijzing volgt het adres en niet het apparaat ([5.4.2](README.nl.md#542-a-practical-how-to)). Een apparaat dat aan een tunnel is toegewezen, krijgt die tunnel of niets: niet uw onbeschermde internet ([5.4](README.nl.md#54-devices---assign-rename-disable-and-delete)). Op fabrieksfirmware kan het nog een paar seconden naar het internet pingen terwijl de router opnieuw opstart, tenzij u in INSTELLINGEN **VEILIG OPSTARTEN** inschakelt. En een telefoon op mobiele data gaat helemaal niet via uw router. Wilt u alles andere ook via het VPN laten lopen? Stel dan bovenaan de **Standaardverbinding** in ([5.4.3](README.nl.md#543-the-default-connection)). Bij een wijziging worden alle tunnels opnieuw gestart, zodat apparaten op een VPN tot een minuut lang geen internet hebben.
9. **Controleer het:** open **NETWERK** in de app. Het toont waar elke tunnel naar buiten komt, en het adres dat dit apparaat gebruikt. U hebt dus geen externe webpagina nodig. Een toegewezen apparaat moet uw PIA-regio tonen, niet uw internetprovider. Uw gebruikelijke sites en inlogsessies werken gewoon. Hoe snel is het? **SNELHEID TESTEN** op de kaart **Router** meet uw internetverbinding zonder het VPN. **SNELHEID TESTEN** op de kaart van een tunnel meet dat VPN. Elke test gebruikt veel data en vraagt u eerst ([5.5](README.nl.md#55-network---public-addresses)).
10. **DNS (optioneel):** open in het hoofdmenu **DNS** en daarna **DNS-INSTELLINGEN**. Kies een resolver onder **DNS-RESOLVER**, controleer **VERSLEUTELING**, en tik daarna op **OPSLAAN**. De app test daarna een DNS-verzoek en zet uw oude instellingen terug als die mislukt ([5.6](README.nl.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Voor aanbevolen instellingen, zie [4.2](README.nl.md#42-router-dns-settings).

**Geen ASUS-router?**

11. **STANDALONE** maakt op uw telefoon een WireGuard-configuratie voor elk apparaat of elke router. Kopieer die naar een WireGuard-app of deel die daarmee ([5.1](README.nl.md#51-standalone---generate-a-pia-wireguard-configuration)). Dat is gratis.

---
