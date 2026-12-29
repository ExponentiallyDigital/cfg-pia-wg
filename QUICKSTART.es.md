<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | **Español** | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Guía rápida

Todos los dispositivos de tu casa, privados y seguros, a través de una VPN en unos diez minutos. Dos partes: configura tu router y luego configura tu red. ¿No tienes claro un paso? Sigue su enlace, todo está explicado en [README](README.es.md).

**Necesitas:** una suscripción de PIA que ya tengas (la app usa tu usuario y contraseña de PIA, y a PIA no le pagas nada más) y un router ASUS compatible con WireGuard (la mayoría lo son, pero no todos, con firmware de ASUS o de Merlin). Con firmware de fábrica también necesitarás una memoria USB. Instala la app ([3](README.es.md#3-pre-built-release)). ¿No tienes un router ASUS? Salta al paso 10.

> [!IMPORTANT]
> Cambiar tu router requiere un desbloqueo de un solo pago, para siempre.
>
> - **Gratis para todo el mundo, para siempre:** las configuraciones de [INDEPENDIENTE](https://www.exponentiallydigital.com/app/standalone); [RED](https://www.exponentiallydigital.com/app/network), con sus pruebas de velocidad; y consultar las VPN de tu router en [ADMINISTRAR](https://www.exponentiallydigital.com/app/manage), [DISPOSITIVOS](https://www.exponentiallydigital.com/app/devices), [DNS](https://www.exponentiallydigital.com/app/dns) y tu [REGISTRO DEL ROUTER](https://www.exponentiallydigital.com/app/router-log). Siempre puedes DESACTIVAR o ELIMINAR una [VPN](https://www.exponentiallydigital.com/app/manage) o un [VIGILANTE](https://www.exponentiallydigital.com/app/watchdog), y quitar con [DESINSTALAR](https://www.exponentiallydigital.com/app/settings) todo lo que la app puso en tu router; las VPN configuradas se conservan.
> - **Necesita el desbloqueo:** escribir cambios en tu router. La primera vez que tocas algo que hace eso, la app te ofrece el desbloqueo. Un solo pago para siempre. Nunca habrá suscripción. Se compra dentro de la app, aparte de tu suscripción de PIA. No se rastrea nada. Sin identificador publicitario ni anuncios, nunca.
> - **¿Lo quieres todo gratis?** Compila tu propia versión: el código fuente está en GitHub, con instrucciones de compilación. ¿Prefieres no hacerlo? Desbloquéala una sola vez y, en unos diez minutos y por el precio de un par de tazas de café, todos los dispositivos de tu casa pueden estar en una VPN que se reconstruye sola cuando caduca la clave de PIA. También ayudarás a que el soporte y el desarrollo continúen.

> [!TIP]
>
> - Abre el **menú** ([5.12](README.es.md#512-hamburger-menu)) en cualquier pantalla para ir a pantallas como REGISTRO DE LA APP o REGISTRO DEL ROUTER, y vuelve a donde estabas.
> - En **Android**, desactiva la optimización de batería; en **iOS**, quédate en la pantalla que esté aplicando **cambios** a tu router hasta que desaparezca el indicador ([6](README.es.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Configura tu router

En la web del router, desde un navegador ([4.1](README.es.md#41-enabling-prerequisites)):

1. **Haz una copia de la configuración de tu router:** guárdala desde Advanced Settings → Administration → Restore/Save/Upload Setting → Save setting ([5](README.es.md#5-using-the-app)). El archivo contiene todas las contraseñas y claves que guarda tu router, así que guárdalo en un sitio privado.
2. **Activa SSH:** Advanced Settings → Administration → System → Service → Enable SSH, solo LAN, y pulsa **Apply**. Deja el puerto en 22 o anota el que elijas: lo necesitarás en el paso 5.
3. **Solo con firmware de fábrica:** conecta al router una memoria USB con unos cientos de MB libres (NTFS, FAT32 o ext4, no exFAT, [4.1.2](README.es.md#412-preparing-the-usb-stick)), pulsa en **USB Application** e instala **Download Master** ([4.1.3](README.es.md#413-installing-download-master)). Tarda unos dos minutos, según tu conexión. Después no lo toques.
4. **Solo con firmware Merlin:** comprueba que *Enable JFFS custom scripts and config* está activado en Administration → System → Basic Config.

<a id="2-set-up-your-network"></a>

### 2. Configura tu red

¿Por qué asignar todos los dispositivos? Un dispositivo asignado usa su túnel o nada, así que no recurre a tu conexión a internet sin VPN. Después, la conexión predeterminada se encarga de cualquier dispositivo nuevo.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["TUS DISPOSITIVOS"] -- "asignados" --> W5["wgc5: Melbourne"]
  N["NUEVOS DISPOSITIVOS"] -- "predeterminada" --> W5
  T["TABLETA"] -- "asignada" --> W1["wgc1: Sydney"]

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

<p align="center"><em>Asigna todo lo que tienes. La conexión predeterminada se encarga de cualquier dispositivo nuevo hasta que lo asignes también.</em></p>

¿En tu teléfono, con la app instalada? Toca el nombre de la pantalla de abajo para abrirla.

5. **[VIGILANTE](https://www.exponentiallydigital.com/app/watchdog)**, en el menú principal, comprueba el túnel con el intervalo que elijas y, cuando la clave de PIA caduca periódicamente, crea una nueva. Sustituye la dirección ya escrita por la IP de tu router, por ejemplo `192.168.50.1` (la IP de tu router aparece en la web del router en LAN → LAN IP, en el campo **IP address**), e introduce el usuario y la contraseña con los que entras en la web del router. Si cambiaste el puerto SSH, añádelo tras dos puntos: `192.168.50.1:2222`. Después pulsa **CONECTAR CON EL ROUTER**. Con firmware de fábrica, una vez desbloqueada la app, pedirá instalar dos pequeños programas auxiliares: permítelo ([4.1.4](README.es.md#414-installing-the-helper-binaries)). Si desbloqueas en CREAR/EDITAR, vuelve al menú principal y abre VIGILANTE de nuevo para que lo pida.
6. Elige **wgc5**, y luego **CREAR/EDITAR**. Selecciona una región de PIA cercana, introduce tu usuario y contraseña de PIA, y deja los destinos de ping y los servidores DNS que propone. Si tu router ya usa Quad9, introduce `1.1.1.1, 1.0.0.1` como servidores DNS en su lugar ([5.2.2](README.es.md#522-dns-where-your-lookups-go)).

   - *Opcional*, **avisos por correo**: activa **Activar avisos por correo**, luego rellena **De** y **Para** (tu dirección de correo), **Servidor SMTP** `smtp.gmail.com:465`, **Usuario SMTP** (tu dirección de correo) y **Contraseña SMTP** (una contraseña de aplicación, no la normal, [5.3.1](README.es.md#531-email-alerts)). Después pulsa **PROBAR CORREO**.

   Termina con **GUARDAR E INSTALAR** ([5.3](README.es.md#53-watchdog---watchdog-wireguard-configuration)). El router guarda tus contraseñas de PIA y del correo, así que el vigilante puede funcionar sin la app. Está lista cuando muestra **● ACTIVA** ([5.2](README.es.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **¿Vas a asignar un teléfono?** Desactiva su MAC aleatoria para tu Wi-Fi de casa antes del paso 7 de abajo ([5.4.4](README.es.md#544-phones-and-random-mac-addresses)).

7. **[DISPOSITIVOS](https://www.exponentiallydigital.com/app/devices)**: enciende primero todos tus dispositivos. Arriba de la pantalla, pon la **Conexión predeterminada** en **wgc5** ([5.4.3](README.es.md#543-the-default-connection)). Bajando por la pantalla, toca cada dispositivo y elige **wgc5**, y luego **APLICAR** al final de la pantalla. Si un dispositivo dice "conecta este dispositivo una vez para asignarlo", vuelve a este paso la próxima vez que esté encendido. ¿Un dispositivo no aparece? Haz que use tu red, por ejemplo abriendo una web en él, y luego pulsa **ACTUALIZAR** (en Merlin, desliza la lista hacia abajo, [5.4.5](README.es.md#545-where-the-device-list-comes-from)). La app puede dar a un dispositivo una dirección fija para que su asignación se mantenga con él ([5.4.2](README.es.md#542-a-practical-how-to)). Cambiar la **conexión predeterminada** reinicia todos los túneles y tarda hasta un minuto en completarse (después, mover un dispositivo es casi inmediato).
8. **[RED](https://www.exponentiallydigital.com/app/network)**: muestra por dónde sale cada túnel y la dirección que usa este dispositivo, así que no necesitas ninguna web externa. Un dispositivo asignado debería mostrar tu región de PIA, no tu proveedor, y tus sitios e inicios de sesión de siempre funcionan con normalidad. ¿A qué velocidad va? **MEDIR VELOCIDAD** en la tarjeta Router mide tu conexión sin la VPN, y **MEDIR VELOCIDAD** en la tarjeta de un túnel mide esa VPN. Cada prueba gasta muchos datos y te pregunta antes ([5.5](README.es.md#55-network---public-addresses)).

**El DNS no sigue sin más al resto de tu tráfico.** Antes de que un dispositivo pueda abrir un sitio web, consulta la dirección del sitio. Esa consulta tiene sus propios servidores, sus propios ajustes y, a veces, su propia ruta. A continuación se muestra una configuración recomendada:

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 128, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["CONSULTA DNS<br/>¿quién pregunta?"]
  Q --> AW5["TUS<br/>DISPOSITIVOS<br/>(asignados)"]
  Q --> AW1["TABLETA<br/>(asignada)"]
  Q --> ADH["LOS<br/>VIGILANTES"]
  Q --> AS["NUEVOS<br/>DISPOSITIVOS,<br/>EL ROUTER"]
  AW5 --> W5["wgc5: Melbourne<br/>(predeterminada)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["Servidor<br/>DoH<br/>Cloudflare"]
  AS --> S["SERVIDOR DE<br/>NOMBRES (cifrado)<br/>Cloudflare"]
  W5 -.-> WD(["se ajusta en<br/>VIGILANTE"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["se ajusta en<br/>AJUSTES DE DNS"])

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

<p align="center"><em>Quién pregunta decide qué servidores DNS responden (firmware de fábrica: con Merlin, los dispositivos nuevos usan wgc5).</em></p>

9. *Opcional*, **[AJUSTES DE DNS](https://www.exponentiallydigital.com/app/dns-settings)**: elige un servidor de nombres en **SERVIDOR DE NOMBRES** (no Quad9 si tu VPN lo usa, como hace por defecto), revisa **CIFRADO** y luego pulsa **GUARDAR**. La app prueba entonces una consulta DNS y repone tus ajustes anteriores si falla ([5.6](README.es.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Más información en [ROUTER-DNS.md](ROUTER-DNS.md) (en inglés).

**¿Tienes un dispositivo nuevo?** El dispositivo usa wgc5 en cuanto se conecta, pero asígnalo también. Hasta que lo hagas, puede salir a internet sin la VPN si ese túnel está desactivado o se está reconstruyendo.

**¿Quieres un dispositivo en otra región?** Crea un segundo vigilante en **wgc1** y asigna ese dispositivo a él.

---

**¿No tienes un router ASUS?**

10. **[INDEPENDIENTE](https://www.exponentiallydigital.com/app/standalone)** crea en tu teléfono una configuración WireGuard para cualquier dispositivo o router. Cópiala o compártela en una app de WireGuard ([5.1](README.es.md#51-standalone---generate-a-pia-wireguard-configuration)). Es gratis.

---
