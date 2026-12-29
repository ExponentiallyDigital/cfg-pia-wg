<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | **Italiano** | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Avvio rapido

Ogni dispositivo di casa, privato e sicuro, attraverso una VPN in circa dieci minuti. Due parti: configura il router, poi configura la rete. Non sei sicuro di un passaggio? Segui il suo link: tutto è spiegato nel [Leggimi](README.it.md).

**Ti servono:** un abbonamento PIA esistente (l'app usa il tuo nome utente e la tua password PIA, e non paghi nulla in più a PIA) e un router ASUS con supporto a WireGuard (la maggior parte, ma non tutti, con firmware ASUS o Merlin). Con firmware di fabbrica ti serve anche una chiavetta USB. Installa l'app ([3](README.it.md#3-pre-built-release)). Non hai un router ASUS? Vai al passaggio 10.

> [!IMPORTANT]
> Modificare il router richiede lo sblocco, un acquisto una tantum a vita.
>
> - **Gratis per tutti, per sempre:** le configurazioni [STANDALONE](https://www.exponentiallydigital.com/app/standalone); [RETE](https://www.exponentiallydigital.com/app/network), con i suoi test di velocità; e la visualizzazione delle VPN del router in [GESTISCI](https://www.exponentiallydigital.com/app/manage), [DISPOSITIVI](https://www.exponentiallydigital.com/app/devices), [DNS](https://www.exponentiallydigital.com/app/dns) e il [REGISTRO DEL ROUTER](https://www.exponentiallydigital.com/app/router-log). Puoi sempre DISATTIVARE o ELIMINARE una [VPN](https://www.exponentiallydigital.com/app/manage) o un [WATCHDOG](https://www.exponentiallydigital.com/app/watchdog), e rimuovere con [DISINSTALLA](https://www.exponentiallydigital.com/app/settings) tutto ciò che l'app ha installato sul router; le VPN configurate restano conservate.
> - **Richiede lo sblocco:** scrivere modifiche sul router. La prima volta che tocchi una voce che lo fa, l'app ti propone lo sblocco. Un unico pagamento, a vita. Nessun abbonamento, mai. Lo acquisti nell'app, separatamente dal tuo abbonamento PIA. Non viene tracciato nulla. Nessun ID pubblicitario e nessuna pubblicità, mai.
> - **Vuoi tutto gratis?** Compila la tua versione: il codice sorgente è su GitHub, con le istruzioni di compilazione. Preferisci di no? Sblocca l'app una volta sola e, in circa dieci minuti e al prezzo di un paio di tazze di caffè, ogni dispositivo di casa può usare una VPN che si ricostruisce da sola quando la chiave di PIA scade. Aiuterai anche l'assistenza e lo sviluppo a continuare.

> [!TIP]
>
> - Apri il **menu hamburger** ([5.12](README.it.md#512-hamburger-menu)) da qualsiasi schermata per andare rapidamente a voci come REGISTRO DELL'APP o REGISTRO DEL ROUTER, poi torna dove eri.
> - Su **Android** disattiva l'ottimizzazione della batteria; su **iOS** resta su qualsiasi schermata che sta applicando **modifiche** al router finché l'indicatore di caricamento non scompare ([6](README.it.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Configura il router

Nell'interfaccia web del router, tramite un browser ([4.1](README.it.md#41-enabling-prerequisites)):

1. **Fai un backup della configurazione del router:** fai una copia di sicurezza della configurazione del router tramite Impostazioni avanzate → Amministrazione → Restore/Save/Upload Setting → Save setting ([5](README.it.md#5-using-the-app)). Il file contiene ogni password e chiave che il router conserva, quindi tienilo in un posto riservato.
2. **Attiva SSH:** Impostazioni avanzate → Amministrazione → Sistema → Servizio → Abilita SSH (LAN only), poi clicca **Applica**. Lascia la porta su 22, oppure annota quella che scegli: ti servirà al passaggio 5.
3. **Solo firmware di fabbrica:** collega al router una chiavetta USB con qualche centinaio di MB liberi (NTFS, FAT32 o ext4, non exFAT, [4.1.2](README.it.md#412-preparing-the-usb-stick)), clicca su **Applicazioni USB** e installa **Download Master** ([4.1.3](README.it.md#413-installing-download-master)). Ci vogliono circa due minuti, a seconda della velocità della connessione a internet. Poi non toccarlo più.
4. **Solo firmware Merlin:** assicurati che *Enable JFFS custom scripts and config* sia attivo in Amministrazione → Sistema → Basic Config.

<a id="2-set-up-your-network"></a>

### 2. Configura la rete

Perché assegnare ogni dispositivo? Un dispositivo assegnato usa il suo tunnel o nessuna connessione, quindi non ripiega sulla connessione a internet senza VPN. La connessione predefinita copre poi tutto ciò che è nuovo.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["I TUOI DISPOSITIVI"] -- "assegnati" --> W5["wgc5: Melbourne"]
  N["NUOVI DISPOSITIVI"] -- "predefinita" --> W5
  T["TABLET"] -- "assegnato" --> W1["wgc1: Sydney"]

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

<p align="center"><em>Assegna tutto ciò che possiedi. La connessione predefinita copre i nuovi dispositivi finché non assegni anche quelli.</em></p>

Sul telefono, con l'app installata? Tocca il nome della schermata qui sotto per aprirla.

5. **[WATCHDOG](https://www.exponentiallydigital.com/app/watchdog)**, nel menu principale, controlla il tunnel all'intervallo scelto e, quando la chiave di PIA scade periodicamente, ne ricostruisce una nuova. Sostituisci l'indirizzo già compilato con l'indirizzo IP del tuo router, per esempio `192.168.50.1` (l'indirizzo IP del router è indicato nella pagina web del router sotto LAN → IP LAN, nel campo **Indirizzo IP**), e inserisci il nome utente e la password che usi per accedere alla pagina web del router. Se hai cambiato la porta SSH, aggiungila dopo i due punti: `192.168.50.1:2222`. Poi tocca **CONNETTI AL ROUTER**. Con firmware di fabbrica, una volta sbloccata l'app ti chiede di installare due piccoli programmi di supporto: lascia che lo faccia ([4.1.4](README.it.md#414-installing-the-helper-binaries)). Se sblocchi da CREA/MODIFICA, torna al menu principale e apri di nuovo WATCHDOG, così può chiederlo.
6. Scegli **wgc5**, poi **CREA/MODIFICA**. Seleziona una regione PIA vicina, inserisci nome utente e password PIA, e mantieni le destinazioni di ping e i server DNS che suggerisce. Se il tuo router usa già Quad9, inserisci invece `1.1.1.1, 1.0.0.1` come server DNS ([5.2.2](README.it.md#522-dns-where-your-lookups-go)).

   - *Facoltativo*, **avvisi via email**: attiva l'opzione **Attiva avvisi via email**, poi compila **Da** e **A** (il tuo indirizzo email), **Server SMTP** `smtp.gmail.com:465`, **Nome utente SMTP** (il tuo indirizzo email) e **Password SMTP** (una password per le app, non quella normale, [5.3.1](README.it.md#531-email-alerts)). Poi tocca **EMAIL DI PROVA**.

   Concludi con **SALVA E INSTALLA** ([5.3](README.it.md#53-watchdog---watchdog-wireguard-configuration)). Il router conserva le password di PIA e dell'email, quindi il watchdog può funzionare senza l'app. È pronto quando mostra **● ATTIVO** ([5.2](README.it.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Vuoi assegnare un telefono?** Disattiva il suo MAC casuale per il Wi-Fi di casa prima del passaggio 7 qui sotto ([5.4.4](README.it.md#544-phones-and-random-mac-addresses)).

7. **[DISPOSITIVI](https://www.exponentiallydigital.com/app/devices)**: accendi prima tutti i tuoi dispositivi. In alto nella schermata imposta la **Connessione predefinita** su **wgc5** ([5.4.3](README.it.md#543-the-default-connection)). Scorrendo la schermata, tocca ciascun dispositivo e seleziona **wgc5**, poi **APPLICA** in fondo alla schermata. Se un dispositivo dice "connetti questo dispositivo una volta per assegnarlo", torna a questo passaggio la prossima volta che è acceso. Un dispositivo non compare? Fagli usare la tua rete, per esempio aprendo una pagina web su di esso, poi tocca **AGGIORNA** (su Merlin, trascina giù l'elenco, [5.4.5](README.it.md#545-where-the-device-list-comes-from)). L'app potrebbe assegnare al dispositivo un indirizzo fisso, così l'assegnazione resta con lui ([5.4.2](README.it.md#542-a-practical-how-to)). Cambiare la **Connessione predefinita** riavvia ogni tunnel e il completamento richiede fino a un minuto (dopo, spostare un dispositivo è quasi immediato).
8. **[RETE](https://www.exponentiallydigital.com/app/network)**: mostra da dove esce ogni tunnel e l'indirizzo che questo dispositivo sta usando, così non ti serve una pagina web esterna. Un dispositivo assegnato dovrebbe mostrare la tua regione PIA, non il tuo provider internet, e i tuoi siti e accessi abituali funzionano normalmente. Quanto è veloce? **PROVA VELOCITÀ** sulla scheda del router misura la tua connessione internet senza la VPN, e **PROVA VELOCITÀ** sulla scheda di un tunnel misura quella VPN. Ogni prova usa molti dati, e prima ti chiede conferma ([5.5](README.it.md#55-network---public-addresses)).

**Il DNS non segue semplicemente il resto del tuo traffico.** Prima di poter aprire un sito web, un dispositivo chiede l'indirizzo del sito. Questa richiesta ha i propri server, le proprie impostazioni e, a volte, il proprio percorso. Ecco una configurazione consigliata:

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 114, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["RICHIESTA DNS<br/>chi la fa?"]
  Q --> AW5["I TUOI<br/>DISPOSITIVI<br/>(assegnati)"]
  Q --> AW1["TABLET<br/>(assegnato)"]
  Q --> ADH["I<br/>WATCHDOG"]
  Q --> AS["NUOVI<br/>DISPOSITIVI,<br/>IL ROUTER"]
  AW5 --> W5["wgc5: Melbourne<br/>(predefinita)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["Server<br/>DoH<br/>Cloudflare"]
  AS --> S["RESOLVER<br/>(crittografia attiva)<br/>Cloudflare"]
  W5 -.-> WD(["si imposta in<br/>WATCHDOG"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["si imposta in<br/>IMPOSTAZIONI DNS"])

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

<p align="center"><em>Chi fa la richiesta decide quali server DNS rispondono (firmware di fabbrica: su Merlin i nuovi dispositivi usano wgc5).</em></p>

9. *Facoltativo*, **[IMPOSTAZIONI DNS](https://www.exponentiallydigital.com/app/dns-settings)**: scegli un resolver DNS sotto **RESOLVER** (non Quad9 se la tua VPN lo usa, come avviene per impostazione predefinita), controlla **CRITTOGRAFIA**, poi **SALVA**. L'app poi prova una richiesta DNS e, se fallisce, ripristina le impostazioni precedenti ([5.6](README.it.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Per approfondire, vedi [ROUTER-DNS.md](ROUTER-DNS.md).

**Hai un nuovo dispositivo?** Il dispositivo usa wgc5 appena si connette, ma assegna anche questo. Finché non lo fai, può andare su internet senza la VPN se quel tunnel è disattivato o in fase di ricostruzione.

**Vuoi un dispositivo in un'altra regione?** Crea un secondo watchdog su **wgc1** e assegna il dispositivo a quel tunnel.

---

**Non hai un router ASUS?**

10. **[STANDALONE](https://www.exponentiallydigital.com/app/standalone)** crea una configurazione WireGuard sul telefono per qualsiasi dispositivo o router. Copiala o condividila in un'app WireGuard ([5.1](README.it.md#51-standalone---generate-a-pia-wireguard-configuration)). È gratuita.

---
