<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | **Deutsch** | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

## Kurzanleitung

Zehn Minuten, einmal. Alles Folgende ist in der [README](README.de.md) ausführlich erklärt: Wenn Sie bei einem Schritt unsicher sind, folgen Sie seinem Link.

**Sie brauchen:** ein bestehendes PIA-Abonnement (die App benutzt Ihren PIA-Benutzernamen und Ihr PIA-Passwort, und Sie zahlen PIA nichts zusätzlich) und einen ASUS-Router mit WireGuard in VPN Fusion: Werksfirmware 3.0.0.4.388 oder neuer, oder Asuswrt-Merlin. Kein ASUS-Router? Gehen Sie zu Schritt 11.

> [!IMPORTANT]
> **Ansehen ist kostenlos. Ihren Router zu ändern, braucht eine einmalige Freischaltung, die für immer gilt.**
>
> - **Für alle kostenlos, für immer:** eigenständige Konfigurationen mit STANDALONE, NETZWERK und seine Geschwindigkeitstests, und das Ansehen der VPNs, Geräte, des DNS und der Protokolle Ihres Routers. Sie können ein VPN oder einen Watchdog jederzeit DEAKTIVIEREN oder LÖSCHEN und alles entfernen, was die App auf Ihren Router gebracht hat; Ihre eingerichteten VPNs bleiben erhalten.
> - **Braucht die Freischaltung:** ein VPN (Schritt 6) oder einen Watchdog (Schritt 7) erstellen, aktivieren oder bearbeiten, ANWENDEN unter GERÄTE (Schritt 8), SPEICHERN unter DNS-EINSTELLUNGEN (Schritt 10), SICHERER START, MAX. AKTIVE VPNS und ERZEUGEN für den Schlüssel des Widgets. Wenn Sie zum ersten Mal auf eines davon tippen, bietet die App die Freischaltung an. Eine einmalige Zahlung, für immer. Niemals ein Abo.
>
> Sie kaufen sie in der App, getrennt von Ihrem PIA-Abonnement. Nichts wird nachverfolgt. Keine Werbung, keine Werbe-ID. Der Quellcode steht auf GitHub, und die Anleitung zum Kompilieren ist gut genug, um ihr zu folgen: Sie zahlen dafür, dass Sie es nicht müssen.

> [!TIP]
> **Gut zu wissen:**
> - Öffnen Sie auf einem beliebigen Bildschirm das **Hamburger-Menü** ([5.12](README.de.md#512-hamburger-menu)), um etwa zum APP-PROTOKOLL oder ROUTER-PROTOKOLL zu springen, und kehren Sie dann mit der Zurück-Taste Ihres Telefons oder Tablets dorthin zurück, wo Sie waren.
> - **Abkürzung mit dem Watchdog** - wenn Sie einen Watchdog für ein leeres Profil bereitstellen, wird die Konfiguration dieses Profils im selben Schritt mit erstellt ([6](README.de.md#6-notes)).
> - Schalten Sie unter **Android** die Akku-Optimierung AUS; bleiben Sie unter **iOS** auf jedem Bildschirm, der gerade **Änderungen** auf Ihrem Router anwendet, bis sich die Anzeige geschlossen hat ([6](README.de.md#6-notes)).
> - **Verschieben** Sie Geräte unter GERÄTE ([5.4](README.de.md#54-devices---assign-rename-disable-and-delete)), nicht in der Weboberfläche des Routers, denn dort sind sie während des Verschiebens ungeschützt.
> - Schalten Sie **IPv6** auf dem Router aus: Die App schützt nur IPv4, und GERÄTE warnt Sie, wenn es eingeschaltet ist.
> - **DNS-EINSTELLUNGEN** (DNS im Hauptmenü, [5.6](README.de.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) richtet das DNS Ihres Routers aus der App ein, Sie brauchen die Weboberfläche des Routers also nicht. In [4.2](README.de.md#42-router-dns-settings) stehen Einstellungen, die Ihre Abfragen nicht Ihrem Internetanbieter überlassen. DNS wird in [ROUTER-DNS.md](ROUTER-DNS.md) sehr ausführlich behandelt, auch mit Diagrammen!

---

## Schritt für Schritt

**Auf dem Router, einmal** ([4.1](README.de.md#41-enabling-prerequisites)), in der Weboberfläche:

1. **Schalten Sie SSH ein:** Advanced Settings → Administration → System → Service → Enable SSH, LAN only, und klicken Sie dann auf **Apply**. Lassen Sie den Port auf 22, oder notieren Sie den, den Sie wählen: Sie brauchen ihn in Schritt 5.
2. **Werksfirmware:** Stecken Sie einen USB-Stick mit einigen Hundert MB freiem Platz in den Router (NTFS, FAT32 oder ext4, nicht exFAT, [4.1.2](README.de.md#412-preparing-the-usb-stick)), und installieren Sie unter **USB Application** **Download Master** ([4.1.3](README.de.md#413-installing-download-master)). Das dauert je nach Internetgeschwindigkeit etwa zwei Minuten. Lassen Sie es danach in Ruhe.
3. **Merlin-Firmware:** Prüfen Sie, ob *Enable JFFS custom scripts and config* unter Administration → System → Basic Config eingeschaltet ist.
4. **Sichern Sie die Konfiguration Ihres Routers:** Bevor Sie `VERWALTEN`, `WATCHDOG` oder `GERÄTE` zum ersten Mal benutzen, sichern Sie Ihre Router-Konfiguration, über die Weboberfläche -> Advanced Settings -> Administration -> Restore/Save/Upload Setting -> Save setting ([5](README.de.md#5-using-the-app)). Die Datei enthält jedes Passwort und jeden Schlüssel, die Ihr Router aufbewahrt, legen Sie sie also an einen privaten Ort.

**In der App:**

5. **VERWALTEN:** Ersetzen Sie die vorausgefüllte Adresse durch die IP-Adresse Ihres Routers, zum Beispiel `192.168.50.1` (sie steht auf der Webseite des Routers unter LAN → LAN IP im Feld **IP address**), und geben Sie den Benutzernamen und das Passwort ein, mit denen Sie sich auf der Webseite des Routers anmelden. Wenn Sie den SSH-Port geändert haben, hängen Sie ihn nach einem Doppelpunkt an: `192.168.50.1:2222`. Dann **MIT ROUTER VERBINDEN**. Mit Werksfirmware fragt die App, ob sie zwei kleine Hilfsprogramme installieren soll: Erlauben Sie es ([4.1.4](README.de.md#414-installing-the-helper-binaries)). Sie fragt erst, wenn die App freigeschaltet ist, vielleicht sehen Sie das also erst in Schritt 7.
6. **ERSTELLEN** Sie ein VPN in **wgc5**: Wählen Sie eine Region, geben Sie Ihren PIA-Benutzernamen und Ihr PIA-Passwort ein, wenn Sie gefragt werden, behalten Sie die beiden vorgeschlagenen Ping-Ziele, und wählen Sie dann **AKTIVIEREN**. Geben Sie dem VPN andere DNS-Server als die Ihres Routers selbst, sonst kann ein gestoppter Tunnel die Namensabfragen für jedes Gerät unterbrechen ([5.2.2](README.de.md#522-dns-where-your-lookups-go)). Es ist bereit, wenn **● AKTIV** erscheint ([5.2](README.de.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **WATCHDOG** (im Hauptmenü): Er prüft den Tunnel in dem Intervall, das Sie wählen, und baut einen neuen auf, wenn der Schlüssel von PIA wieder einmal abläuft. Wählen Sie **wgc5** und **ERSTELLEN/BEARBEITEN**. (Optional) Schalten Sie E-Mail-Benachrichtigungen ein, um davon zu erfahren: Füllen Sie „Von“ und „An“ (Ihre E-Mail-Adresse) aus, dazu den SMTP-Server `smtp.gmail.com:465`, den SMTP-Benutzernamen (Ihre E-Mail-Adresse) und ein **App-Passwort** ([5.3.1](README.de.md#531-email-alerts)), nicht Ihr normales, und tippen Sie dann auf **TEST-E-MAIL**. Schließen Sie mit **SPEICHERN & BEREITSTELLEN** ab ([5.3](README.de.md#53-watchdog---watchdog-wireguard-configuration)). Der Router bewahrt Ihre PIA- und E-Mail-Passwörter auf, damit der Watchdog ohne die App arbeiten kann.
8. **GERÄTE**: Tippen Sie auf ein Gerät, wählen Sie **wgc5**, blättern Sie nach unten, und wählen Sie **ANWENDEN**. Vielleicht steht dort, dass das Gerät eine feste Adresse erhält: Ihr Router merkt sich die Adresse, damit das Gerät sie behält, denn eine Zuweisung folgt der Adresse, nicht dem Gerät ([5.4.2](README.de.md#542-a-practical-how-to)). Ein Gerät, das einem Tunnel zugewiesen ist, bekommt diesen Tunnel oder nichts, nicht Ihr ungeschütztes Internet ([5.4](README.de.md#54-devices---assign-rename-disable-and-delete)). Mit Werksfirmware kann es trotzdem ein paar Sekunden lang ins Internet pingen, während der Router neu startet, es sei denn, Sie schalten unter EINSTELLUNGEN **SICHERER START** ein; und ein Telefon mit mobilen Daten geht gar nicht durch Ihren Router. Soll auch alles andere durch das VPN gehen? Stellen Sie ganz oben die **Standardverbindung** ein ([5.4.3](README.de.md#543-the-default-connection)). Wenn Sie sie ändern, wird jeder Tunnel neu gestartet, sodass Geräte in einem VPN bis zu einer Minute lang kein Internet haben.
9. **Prüfen Sie es:** Öffnen Sie in der App **NETZWERK**. Es zeigt, wo jeder Tunnel herauskommt und welche Adresse dieses Gerät benutzt, Sie brauchen also keine externe Webseite. Ein zugewiesenes Gerät sollte Ihre PIA-Region zeigen, nicht Ihren Internetanbieter, und Ihre üblichen Seiten und Anmeldungen funktionieren wie gewohnt. Wie schnell ist es? **GESCHWINDIGKEIT TESTEN** auf der Karte **Router** misst Ihre Internetverbindung ohne das VPN, und **GESCHWINDIGKEIT TESTEN** auf der Karte eines Tunnels misst dieses VPN. Jeder Test verbraucht viele Daten und fragt Sie zuerst ([5.5](README.de.md#55-network---public-addresses)).
10. **DNS (optional):** Öffnen Sie im Hauptmenü **DNS**, dann **DNS-EINSTELLUNGEN**. Wählen Sie unter **DNS-RESOLVER** einen aus, prüfen Sie die **VERSCHLÜSSELUNG**, und wählen Sie dann **SPEICHERN**. Die App testet danach eine Namensabfrage und stellt Ihre alten Einstellungen wieder her, wenn sie fehlschlägt ([5.6](README.de.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Empfohlene Einstellungen stehen in [4.2](README.de.md#42-router-dns-settings).

**Kein ASUS-Router?**

11. **STANDALONE** erzeugt auf Ihrem Telefon eine WireGuard-Konfiguration für ein beliebiges Gerät oder einen beliebigen Router. Kopieren oder teilen Sie sie in eine WireGuard-App ([5.1](README.de.md#51-standalone---generate-a-pia-wireguard-configuration)). Das ist kostenlos.

---
