<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | **Italiano** | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

<a id="quick-start"></a>

## Avvio rapido

Dieci minuti, una volta sola. Tutto quello che segue è spiegato in dettaglio nel [Leggimi](README.it.md): se hai dubbi su un passaggio, segui il suo link.

**Ti servono:** un abbonamento PIA esistente (l'app usa il tuo nome utente e la tua password PIA, e non paghi nulla in più a PIA) e un router ASUS con WireGuard in VPN Fusion: firmware di fabbrica 3.0.0.4.388 o successivo, oppure Asuswrt-Merlin. Non hai un router ASUS? Vai al passaggio 11.

> [!IMPORTANT]
> **Visualizzare è gratis. Modificare il router richiede lo sblocco, un acquisto una tantum a vita.**
>
> - **Gratis per tutti, per sempre:** configurazioni STANDALONE, RETE e i suoi test di velocità, e la visualizzazione di VPN, dispositivi, DNS e registri del router. Puoi sempre DISATTIVARE o ELIMINARE una VPN o un watchdog, e rimuovere tutto ciò che l'app ha installato sul router; le VPN configurate restano conservate.
> - **Richiede lo sblocco:** creare, attivare o modificare una VPN (passaggio 6) o un watchdog (passaggio 7), APPLICA in DISPOSITIVI (passaggio 8), SALVA in IMPOSTAZIONI DNS (passaggio 10), AVVIO SICURO, MAX VPN ATTIVE e GENERA per la chiave del widget. La prima volta che tocchi una di queste voci, l'app ti propone lo sblocco. Un unico pagamento, a vita. Nessun abbonamento, mai.
>
> Lo acquisti nell'app, separatamente dal tuo abbonamento PIA. Non viene tracciato nulla. Nessuna pubblicità, nessun ID pubblicitario. Il codice sorgente è su GitHub e le istruzioni di compilazione sono abbastanza chiare da seguirle: ciò che paghi è non doverlo fare.

> [!TIP]
> **Da sapere:**
> - Apri il **menu hamburger** ([5.12](README.it.md#512-hamburger-menu)) da qualsiasi schermata per andare rapidamente a voci come REGISTRO DELL'APP o REGISTRO DEL ROUTER, poi usa il pulsante indietro del telefono o del tablet per tornare dove eri.
> - **Scorciatoia del watchdog** - se installi un watchdog su un profilo vuoto, in un solo passaggio viene creata anche la configurazione per quel profilo ([6](README.it.md#6-notes)).
> - Su **Android** disattiva l'ottimizzazione della batteria; su **iOS** resta su qualsiasi schermata che sta applicando **modifiche** al router finché l'indicatore di caricamento non scompare ([6](README.it.md#6-notes)).
> - **Sposta** i dispositivi in DISPOSITIVI ([5.4](README.it.md#54-devices---assign-rename-disable-and-delete)), non nell'interfaccia web del router, che li lascia senza protezione mentre si spostano.
> - Disattiva **IPv6** sul router: l'app protegge solo IPv4, e DISPOSITIVI ti avvisa se è attivo.
> - **IMPOSTAZIONI DNS** (DNS nel menu principale, [5.6](README.it.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) configura il DNS del router dall'app, così non serve l'interfaccia web del router. Vedi [4.2](README.it.md#42-router-dns-settings) per le impostazioni che non affidano le richieste DNS al provider internet. Il DNS è trattato in modo approfondito in [ROUTER-DNS.md](ROUTER-DNS.md), e ci sono anche dei diagrammi!

---

<a id="step-by-step"></a>

## Passo dopo passo

**Sul router, una volta sola** ([4.1](README.it.md#41-enabling-prerequisites)) nell'interfaccia web del router:

1. **Attiva SSH:** Impostazioni avanzate → Amministrazione → Sistema → Servizio → Abilita SSH, LAN only, poi clicca **Applica**. Lascia la porta su 22, oppure annota quella che scegli: ti servirà al passaggio 5.
2. **Firmware di fabbrica:** inserisci nel router una chiavetta USB con qualche centinaio di MB liberi (NTFS, FAT32 o ext4, non exFAT, [4.1.2](README.it.md#412-preparing-the-usb-stick)), poi in **Applicazioni USB** installa **Download Master** ([4.1.3](README.it.md#413-installing-download-master)). Ci vogliono circa due minuti, a seconda della velocità della connessione a internet. Dopo, non fare altro.
3. **Firmware Merlin:** assicurati che *Enable JFFS custom scripts and config* sia attivo in Amministrazione → Sistema → Basic Config.
4. **Fai un backup della configurazione del router:** prima di usare `GESTISCI`, `WATCHDOG` o `DISPOSITIVI` per la prima volta, fai una copia di sicurezza della configurazione del router tramite l'interfaccia web del router -> Impostazioni avanzate -> Amministrazione -> Restore/Save/Upload Setting -> Save setting ([5](README.it.md#5-using-the-app)). Il file contiene ogni password e chiave che il router conserva, quindi tienilo in un posto riservato.

**Nell'app:**

5. **GESTISCI:** sostituisci l'indirizzo già compilato con l'indirizzo IP del tuo router, per esempio `192.168.50.1` (l'indirizzo IP del router è indicato nella pagina web del router sotto LAN → IP LAN, nel campo **Indirizzo IP**), e inserisci il nome utente e la password che usi per accedere alla pagina web del router. Se hai cambiato la porta SSH, aggiungila dopo i due punti: `192.168.50.1:2222`. Poi tocca **CONNETTI AL ROUTER**. Con firmware di fabbrica, l'app chiederà di installare due piccoli programmi di supporto: lascia che lo faccia ([4.1.4](README.it.md#414-installing-the-helper-binaries)). Lo chiede solo dopo lo sblocco dell'app, quindi potresti non vederlo prima del passo 7.
6. **CREA** una VPN su **wgc5**: scegli una regione, inserisci nome utente e password PIA quando richiesto, mantieni le due destinazioni di ping che suggerisce, poi **ATTIVA**. Per la VPN imposta server DNS diversi da quelli del router, altrimenti un tunnel fermo può interrompere le richieste DNS di ogni dispositivo ([5.2.2](README.it.md#522-dns-where-your-lookups-go)). È pronta quando mostra **● ATTIVO** ([5.2](README.it.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **WATCHDOG** (nel menu principale): controlla il tunnel all'intervallo scelto e, quando la chiave di PIA scade periodicamente, ne ricostruisce uno nuovo. Scegli **wgc5** e **CREA/MODIFICA**. (Facoltativo) attiva gli avvisi via email per essere avvisato quando succede: compila From e To (il tuo indirizzo email), server SMTP `smtp.gmail.com:465`, nome utente SMTP (il tuo indirizzo email) e una **password per le app** ([5.3.1](README.it.md#531-email-alerts)), non quella normale, poi tocca **EMAIL DI PROVA**. Concludi con **SALVA E INSTALLA** ([5.3](README.it.md#53-watchdog---watchdog-wireguard-configuration)). Il router conserva le password di PIA e dell'email, quindi il watchdog può funzionare senza l'app.
8. **DISPOSITIVI**: tocca un dispositivo, scegli **wgc5**, scorri fino in fondo e tocca **APPLICA**. Potrebbe dire che assegnerà al dispositivo un indirizzo fisso: il router ricorda l'indirizzo così il dispositivo lo mantiene, perché un'assegnazione segue l'indirizzo, non il dispositivo ([5.4.2](README.it.md#542-a-practical-how-to)). Un dispositivo assegnato a un tunnel usa quel tunnel o nessuna connessione, non la connessione a internet senza VPN ([5.4](README.it.md#54-devices---assign-rename-disable-and-delete)). Con firmware di fabbrica può comunque inviare ping a internet per alcuni secondi mentre il router si riavvia, a meno che tu non attivi **AVVIO SICURO** in IMPOSTAZIONI; e un telefono con i dati mobili non passa affatto dal router. Vuoi che anche tutto il resto passi per la VPN? Imposta la **connessione predefinita** in alto ([5.4.3](README.it.md#543-the-default-connection)). Cambiarla riavvia ogni tunnel, quindi i dispositivi su una VPN restano senza connessione a internet per un massimo di un minuto.
9. **Verifica:** apri **RETE** nell'app. Mostra dove esce ogni tunnel e l'indirizzo che questo dispositivo sta usando, quindi non serve una pagina web esterna. Un dispositivo assegnato dovrebbe mostrare la regione PIA, non il provider internet, e i siti e gli accessi abituali funzionano come al solito. Quanto è veloce? **PROVA VELOCITÀ** sulla scheda **ROUTER** misura la connessione a internet senza VPN, mentre **PROVA VELOCITÀ** sulla scheda di un tunnel misura quella VPN. Ogni prova consuma molti dati e ti chiede prima conferma ([5.5](README.it.md#55-network---public-addresses)).
10. **DNS (facoltativo):** nel menu principale apri **DNS**, poi **IMPOSTAZIONI DNS**. Scegli un resolver DNS sotto **RESOLVER**, controlla **CRITTOGRAFIA**, poi **SALVA**. L'app poi prova una richiesta DNS e, se fallisce, ripristina le impostazioni precedenti ([5.6](README.it.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Per le impostazioni consigliate, vedi [4.2](README.it.md#42-router-dns-settings).

**Non hai un router ASUS?**

11. **STANDALONE** crea una configurazione WireGuard sul telefono per qualsiasi dispositivo o router. Copiala o condividila in un'app WireGuard ([5.1](README.it.md#51-standalone---generate-a-pia-wireguard-configuration)). È gratuita.

---
