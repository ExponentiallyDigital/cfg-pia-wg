Die WireGuard-Schlüssel von PIA laufen ab, oft in den frühen Morgenstunden, und ein Tunnel kann verbunden aussehen, obwohl nichts hindurchfließt. Mit der Werksfirmware von ASUS nutzen die Geräte eines ausgefallenen Tunnels dann Ihren Internetanbieter und zeigen Ihre echte IP-Adresse.

cfg-pia-wg hält die WireGuard-Tunnel von PIA auf Ihrem ASUS-Router aktiv, mit Werksfirmware oder Merlin, von Ihrem iPhone aus.

Einmal einrichten

Ein Watchdog läuft auf Ihrem Router und prüft jeden Tunnel so oft, wie Sie es festlegen. Wenn ein Schlüssel abläuft, holt er einen neuen, baut die Verbindung neu auf und kann Ihnen eine E-Mail schicken.

Geräte, nicht Profile

Wählen Sie ein Gerät und wohin es geht: den Fernseher über einen Server in Großbritannien, das Arbeitsnotebook direkt ins Internet. Sehen Sie, welches Gerät welches VPN benutzt. Sie können ein Gerät auch umbenennen oder ihm das Internet abschalten.

Ein Gerät in einem Tunnel bleibt darin

Ein Gerät, das Sie zuweisen, benutzt seinen Tunnel oder nichts. Wenn der Tunnel ausfällt oder neu aufgebaut wird, hat das Gerät kein Internet, bis er wieder da ist. Die Werksfirmware von ASUS hat keinen VPN-Kill-Switch, daher richtet die App einen ein, für IPv4. Auf Merlin hält sie das Gerät auch dann zurück, wenn Sie einen Tunnel ausschalten.

Ihr DNS

Wählen Sie den DNS-Resolver Ihres Routers, die Verschlüsselung und das Blockieren von Schadsoftware, und sehen Sie, wohin die Abfragen jedes Geräts gehen und wer sie lesen kann.

Außerdem

▶ Eine neue PIA-Konfiguration, direkt in ein Profil des Routers geschrieben, mit dem schnellsten Server Ihrer Region
▶ Tunnel, die mit echtem Datenverkehr geprüft werden
▶ Mehr als die zwei VPNs, die ASUS standardmäßig erlaubt
▶ Eigenständige .conf-Dateien für jeden WireGuard-Client

Datenschutz

Kein Tracking, keine Werbe-ID, keine Werbung. Ihre Zugangsdaten bleiben im Arbeitsspeicher und werden nie protokolliert. Eine kopierte Konfiguration bleibt auf diesem iPhone und wird nach 60 Sekunden von selbst gelöscht, und die App wird verdeckt, wenn Sie zu einer anderen wechseln. Beim Entfernen wird nur gelöscht, was die App erstellt hat. Der Quellcode ist offen, unter GPL v3.

Was Sie brauchen

Ein PIA-Abo und einen ASUS-Router, der den WireGuard-Client unterstützt und auf dem SSH aktiviert ist. Die E-Mail-Benachrichtigungen kommen auf Arabisch, Deutsch, Englisch, Französisch, Italienisch, Japanisch, Niederländisch, Portugiesisch, Russisch, Spanisch oder in vereinfachtem oder traditionellem Chinesisch; die Protokolle des Routers sind auf Englisch.

Diese App konfiguriert den VPN-Client Ihres eigenen Routers. Sie bietet selbst keinen VPN-Dienst an, und nichts von Ihrem iPhone wird durch ein VPN geleitet.

Diese App steht in keiner Verbindung zu Private Internet Access, WireGuard oder ASUS und wird von ihnen weder unterstützt noch empfohlen. WireGuard® ist eine eingetragene Marke von Jason A. Donenfeld. PIA und ASUS sind Marken ihrer jeweiligen Inhaber.
