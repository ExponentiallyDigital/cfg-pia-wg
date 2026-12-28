<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | **Deutsch** | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Kurzanleitung

Jedes Gerät in Ihrem Zuhause, privat und sicher, über ein VPN in etwa zehn Minuten. Zwei Teile: Richten Sie Ihren Router ein, dann Ihr Netzwerk. Unsicher bei einem Schritt? Folgen Sie seinem Link, alles ist in der [README](README.de.md) erklärt.

**Sie brauchen:** ein bestehendes PIA-Abonnement (die App benutzt Ihren PIA-Benutzernamen und Ihr PIA-Passwort, und Sie zahlen PIA nichts zusätzlich) und einen ASUS-Router, der WireGuard unterstützt (die meisten tun das, aber nicht alle, mit Werksfirmware oder Merlin-Firmware). Mit Werksfirmware brauchen Sie außerdem einen USB-Stick. Installieren Sie die App ([3](README.de.md#3-pre-built-release)). Kein ASUS-Router? Gehen Sie zu Schritt 10.

> [!IMPORTANT]
> **Ansehen ist kostenlos**. Änderungen an Ihrem Router brauchen eine einmalige Freischaltung, die für immer gilt.
>
> - **Für alle kostenlos, für immer:** eigenständige Konfigurationen mit STANDALONE, NETZWERK und seine Geschwindigkeitstests, und das Ansehen der VPNs, Geräte, des DNS und der Protokolle Ihres Routers. Sie können ein VPN oder einen Watchdog jederzeit DEAKTIVIEREN oder LÖSCHEN und alles entfernen, was die App auf Ihren Router gebracht hat; Ihre eingerichteten VPNs bleiben erhalten.
> - **Braucht die Freischaltung:** Änderungen auf Ihren Router übertragen. Wenn Sie zum ersten Mal auf etwas tippen, das dies tut, bietet die App die Freischaltung an. Eine einmalige Zahlung, für immer. Niemals ein Abo. Sie kaufen sie in der App, getrennt von Ihrem PIA-Abonnement. Nichts wird nachverfolgt. Keine Werbe-ID und niemals Werbung. Wollen Sie es kostenlos? Der Quellcode steht auf GitHub, mit einer Anleitung zum Kompilieren. Sie zahlen dafür, dass Sie es nicht selbst bauen müssen. Ihr Kauf hilft außerdem, den Support und die Entwicklung zu finanzieren, die es am Laufen halten.

> [!TIP]
>
> - Öffnen Sie auf einem beliebigen Bildschirm das **Hamburger-Menü** ([5.12](README.de.md#512-hamburger-menu)), um etwa zum APP-PROTOKOLL oder ROUTER-PROTOKOLL zu springen, und kehren Sie dann dorthin zurück, wo Sie waren.
> - Schalten Sie unter **Android** die Akku-Optimierung AUS; bleiben Sie unter **iOS** auf jedem Bildschirm, der gerade **Änderungen** auf Ihrem Router anwendet, bis die Ladeanzeige verschwunden ist ([6](README.de.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Router einrichten

Über die Weboberfläche des Routers im Browser ([4.1](README.de.md#41-enabling-prerequisites)):

1. **Sichern Sie die Konfiguration Ihres Routers:** Sichern Sie Ihre Router-Konfiguration über Advanced Settings → Administration → Restore/Save/Upload Setting → Save setting ([5](README.de.md#5-using-the-app)). Die Datei enthält jedes Passwort und jeden Schlüssel, die Ihr Router aufbewahrt, legen Sie sie also an einen privaten Ort.
2. **Schalten Sie SSH ein:** Advanced Settings → Administration → System → Service → Enable SSH (LAN only), und klicken Sie dann auf **Apply**. Lassen Sie den Port auf 22, oder notieren Sie den, den Sie wählen: Sie brauchen ihn in Schritt 5.
3. **Nur Werksfirmware:** Stecken Sie einen USB-Stick mit einigen Hundert MB freiem Platz in den Router (NTFS, FAT32 oder ext4, nicht exFAT, [4.1.2](README.de.md#412-preparing-the-usb-stick)), klicken Sie auf **USB Application** und installieren Sie **Download Master** ([4.1.3](README.de.md#413-installing-download-master)). Das dauert je nach Internetgeschwindigkeit etwa zwei Minuten. Lassen Sie es danach in Ruhe.
4. **Nur Merlin-Firmware:** Prüfen Sie, ob *Enable JFFS custom scripts and config* unter Administration → System → Basic Config eingeschaltet ist.

<a id="2-set-up-your-network"></a>

### 2. Netzwerk einrichten

Warum jedes Gerät zuweisen? Ein zugewiesenes Gerät nutzt seinen Tunnel oder gar nichts, sodass es nicht auf Ihre Internetverbindung ohne VPN zurückfällt. Die Standardverbindung fängt dann alles Neue auf.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["IHRE GERÄTE"] -- "zugewiesen" --> W5["wgc5: Melbourne"]
  N["NEUE GERÄTE"] -- "Standard" --> W5
  T["TABLET"] -- "zugewiesen" --> W1["wgc1: Sydney"]

  classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  class P,N,T step
  class W5 wgc5
  class W1 wgc1
```

</div>

<p align="center"><em>Weisen Sie alle Ihre Geräte zu. Die Standardverbindung fängt alles Neue auf, bis Sie auch dieses Gerät zuweisen.</em></p>

Haben Sie die App auf Ihrem Telefon installiert? Tippen Sie auf den Bildschirmnamen unten, um ihn zu öffnen.

5. **[WATCHDOG](https://www.exponentiallydigital.com/app/watchdog)** im Hauptmenü prüft den Tunnel in dem Intervall, das Sie wählen, und baut, wenn der Schlüssel von PIA regelmäßig abläuft, einen neuen auf. Ersetzen Sie die vorausgefüllte Adresse durch die IP-Adresse Ihres Routers, zum Beispiel `192.168.50.1` (sie steht auf der Webseite des Routers unter LAN → LAN IP im Feld **IP address**), und geben Sie den Benutzernamen und das Passwort ein, mit denen Sie sich auf der Weboberfläche des Routers anmelden. Wenn Sie den SSH-Port geändert haben, hängen Sie ihn mit einem Doppelpunkt an: `192.168.50.1:2222`. Dann **MIT ROUTER VERBINDEN**. Bei Werksfirmware fragt die App, sobald sie freigeschaltet ist, ob sie zwei kleine Hilfsprogramme installieren soll: Erlauben Sie es ([4.1.4](README.de.md#414-installing-the-helper-binaries)). Wenn Sie bei ERSTELLEN/BEARBEITEN freischalten, gehen Sie zurück zum Hauptmenü und öffnen Sie WATCHDOG noch einmal, damit die App fragen kann.
6. Wählen Sie **wgc5**, dann **ERSTELLEN/BEARBEITEN**. Wählen Sie eine nahe gelegene PIA-Region, geben Sie Ihren PIA-Benutzernamen und Ihr PIA-Passwort ein, und behalten Sie die vorgeschlagenen Ping-Ziele und DNS-Server. Wenn Ihr Router bereits Quad9 benutzt, geben Sie stattdessen `1.1.1.1, 1.0.0.1` als DNS-Server ein ([5.2.2](README.de.md#522-dns-where-your-lookups-go)).

   - *Optional*, **E-Mail-Benachrichtigung**: Schalten Sie **E-Mail-Benachrichtigungen aktivieren** ein, füllen Sie dann **Von** und **An** aus (Ihre E-Mail-Adresse), **SMTP-Server** `smtp.gmail.com:465`, **SMTP-Benutzername** (Ihre E-Mail-Adresse) und **SMTP-Passwort** (ein App-Passwort, nicht Ihr normales, [5.3.1](README.de.md#531-email-alerts)). Tippen Sie dann auf **TEST-E-MAIL**.

   Schließen Sie mit **SPEICHERN & BEREITSTELLEN** ab ([5.3](README.de.md#53-watchdog---watchdog-wireguard-configuration)). Der Router bewahrt Ihre PIA- und E-Mail-Passwörter auf, damit der Watchdog ohne die App arbeiten kann. Er ist bereit, wenn **● AKTIV** erscheint ([5.2](README.de.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Ein Telefon zuweisen?** Schalten Sie dessen zufällige MAC-Adresse für Ihr WLAN zu Hause aus, bevor Sie unten Schritt 7 machen ([5.4.4](README.de.md#544-phones-and-random-mac-addresses)).

7. **[GERÄTE](https://www.exponentiallydigital.com/app/devices)**: Schalten Sie zuerst alle Ihre Geräte ein. Stellen Sie oben auf dem Bildschirm die **Standardverbindung** auf **wgc5** ein ([5.4.3](README.de.md#543-the-default-connection)). Blättern Sie nach unten, tippen Sie auf jedes Gerät und wählen Sie **wgc5**, dann unten auf dem Bildschirm **ANWENDEN**. Wenn bei einem Gerät steht „verbinden Sie dieses Gerät einmal, um es zuzuweisen“, kommen Sie zu diesem Schritt zurück, wenn es das nächste Mal eingeschaltet ist. Taucht ein Gerät nicht auf? Bringen Sie es dazu, Ihr Netzwerk zu nutzen, etwa indem Sie auf ihm eine Webseite öffnen, und tippen Sie dann auf **AKTUALISIEREN** (bei Merlin ziehen Sie die Liste nach unten, [5.4.5](README.de.md#545-where-the-device-list-comes-from)). Die App weist einem Gerät eventuell eine feste Adresse zu, damit die Zuweisung erhalten bleibt ([5.4.2](README.de.md#542-a-practical-how-to)). Wenn Sie die **Standardverbindung** ändern, wird jeder Tunnel neu gestartet, und das dauert bis zu einer Minute (danach geht das Verschieben eines Geräts fast sofort).
8. **[NETZWERK](https://www.exponentiallydigital.com/app/network)**: zeigt, wo jeder Tunnel herauskommt und welche Adresse dieses Gerät benutzt, Sie brauchen also keine externe Webseite. Ein zugewiesenes Gerät sollte Ihre PIA-Region zeigen, nicht Ihren Internetanbieter, und Ihre üblichen Seiten und Anmeldungen funktionieren wie gewohnt. Wie schnell ist es? **GESCHWINDIGKEIT TESTEN** auf der Karte des Routers misst Ihre Internetverbindung ohne das VPN, und **GESCHWINDIGKEIT TESTEN** auf der Karte eines Tunnels misst dieses VPN. Jeder Test verbraucht viele Daten und fragt Sie zuerst ([5.5](README.de.md#55-network---public-addresses)).
9. *Optional*, **[DNS-EINSTELLUNGEN](https://www.exponentiallydigital.com/app/dns-settings)**: Wählen Sie unter **DNS-RESOLVER** einen aus (nicht Quad9, wenn Ihr VPN es benutzt, was standardmäßig der Fall ist), prüfen Sie die **VERSCHLÜSSELUNG**, und wählen Sie dann **SPEICHERN**. Die App testet danach eine Namensabfrage und stellt Ihre alten Einstellungen wieder her, wenn sie fehlschlägt ([5.6](README.de.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Mehr dazu in [ROUTER-DNS.md](ROUTER-DNS.md).

**Neues Gerät?** Es nutzt wgc5, sobald es sich verbindet, aber weisen Sie es trotzdem zu. Bis Sie das tun, kann es ohne das VPN ins Internet gelangen, wenn dieser Tunnel deaktiviert ist oder gerade neu aufgebaut wird.

**Möchten Sie ein Gerät in einer anderen Region?** Erstellen Sie einen zweiten Watchdog auf **wgc1** und weisen Sie dieses Gerät ihm zu.

---

**Kein ASUS-Router?**

10. **[STANDALONE](https://www.exponentiallydigital.com/app/standalone)** erzeugt auf Ihrem Telefon eine WireGuard-Konfiguration für ein beliebiges Gerät oder einen beliebigen Router. Kopieren oder teilen Sie sie in eine WireGuard-App ([5.1](README.de.md#51-standalone---generate-a-pia-wireguard-configuration)). Das ist kostenlos.

---
