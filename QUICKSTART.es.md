<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | **Español** | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

## Guía rápida

Diez minutos, una sola vez. Todo lo de abajo se explica en detalle en el [README](README.es.md): si dudas en algún paso, sigue su enlace.

**Necesitas:** una suscripción de PIA (la app usa tu usuario y contraseña de PIA, y a PIA no le pagas nada más) y un router ASUS con WireGuard en VPN Fusion: firmware de fábrica 3.0.0.4.388 o posterior, o Asuswrt-Merlin. ¿No tienes un router ASUS? Salta al paso 11.

> [!IMPORTANT]
> **Mirar es gratis. Cambiar tu router requiere un desbloqueo de un solo pago, para siempre.**
>
> - **Gratis para todo el mundo, para siempre:** las configuraciones de INDEPENDIENTE, RED y sus pruebas de velocidad, y consultar las VPN, los dispositivos, el DNS y los registros de tu router. Siempre puedes DESACTIVAR o ELIMINAR una VPN o un vigilante, y quitar todo lo que la app puso en tu router; las VPN configuradas se conservan.
> - **Necesita el desbloqueo:** crear, activar o editar una VPN (paso 6) o un vigilante (paso 7), APLICAR en DISPOSITIVOS (paso 8), GUARDAR en AJUSTES DE DNS (paso 10), ARRANQUE SEGURO, MÁXIMO DE VPN ACTIVAS y GENERAR la clave del widget. La primera vez que tocas una de estas opciones, la app te ofrece el desbloqueo. Un solo pago para siempre. Nunca habrá suscripción.
>
> Se compra dentro de la app, aparte de tu suscripción de PIA. No se rastrea nada. Sin anuncios ni identificador publicitario. El código está en GitHub y las instrucciones de compilación se pueden seguir: lo que pagas es no tener que hacerlo.

> [!TIP]
> **Conviene saber:**
> - Abre el **menú** ([5.12](README.es.md#512-hamburger-menu)) en cualquier pantalla para ir a REGISTRO DE LA APP o REGISTRO DEL ROUTER, y vuelve con el botón Atrás del teléfono o la tablet.
> - **Atajo del vigilante:** si instalas un vigilante en una ranura vacía, también se crea la configuración de esa ranura en un solo paso ([6](README.es.md#6-notes)).
> - En **Android**, desactiva la optimización de batería; en **iOS**, quédate en la pantalla que esté aplicando **cambios** a tu router hasta que desaparezca el indicador ([6](README.es.md#6-notes)).
> - **Mueve** los dispositivos en DISPOSITIVOS ([5.4](README.es.md#54-devices---assign-rename-disable-and-delete)), no en la web del router, que los deja sin protección mientras se mueven.
> - Desactiva **IPv6** en el router: la app solo protege IPv4, y DISPOSITIVOS te avisa si está activado.
> - **AJUSTES DE DNS** (DNS en el menú principal, [5.6](README.es.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) configura el DNS del router desde la app, sin necesidad de su web. En [4.2](README.es.md#42-router-dns-settings) hay ajustes que no entregan tus consultas a tu proveedor de internet. El DNS se explica a fondo en [ROUTER-DNS.md](ROUTER-DNS.md) (en inglés), con diagramas.

---

## Paso a paso

**En el router, una vez** ([4.1](README.es.md#41-enabling-prerequisites)), en su web (los nombres de los menús dependen del idioma del router; aquí están en inglés):

1. **Activa SSH:** Advanced Settings → Administration → System → Service → Enable SSH, solo LAN, y pulsa **Apply**. Deja el puerto en 22 o anota el que elijas: lo necesitarás en el paso 5.
2. **Firmware de fábrica:** conecta al router una memoria USB con unos cientos de MB libres (NTFS, FAT32 o ext4, no exFAT, [4.1.2](README.es.md#412-preparing-the-usb-stick)) y, en **USB Application**, instala **Download Master** ([4.1.3](README.es.md#413-installing-download-master)). Tarda unos dos minutos, según tu conexión. Después no lo toques.
3. **Firmware Merlin:** comprueba que *Enable JFFS custom scripts and config* está activado en Administration → System → Basic Config.
4. **Haz una copia de la configuración del router:** antes de usar `ADMINISTRAR`, `VIGILANTE` o `DISPOSITIVOS` por primera vez, guárdala en la web: Advanced Settings → Administration → Restore/Save/Upload Setting → Save setting ([5](README.es.md#5-using-the-app)). El archivo contiene todas las contraseñas y claves que guarda tu router, así que ponlo en un sitio privado.

**En la app:**

5. **ADMINISTRAR:** cambia la dirección ya escrita por la IP de tu router, por ejemplo `192.168.50.1` (la IP de tu router aparece en su web en LAN → LAN IP, campo **IP address**), y escribe el usuario y la contraseña con los que entras en la web del router. Si cambiaste el puerto SSH, añádelo tras dos puntos: `192.168.50.1:2222`. Después pulsa **CONECTAR CON EL ROUTER**. Con el firmware de fábrica, la app pedirá instalar dos pequeños programas auxiliares: permítelo ([4.1.4](README.es.md#414-installing-the-helper-binaries)). Solo lo pide con la app desbloqueada, así que quizá no lo veas hasta el paso 7.
6. **CREAR** una VPN en **wgc5**: elige una región, escribe tu usuario y contraseña de PIA cuando se pidan, deja los dos destinos de ping que propone y pulsa **ACTIVAR**. Da a la VPN servidores DNS distintos de los del router, o un túnel parado puede dejar sin resolución de nombres a todos los dispositivos ([5.2.2](README.es.md#522-dns-where-your-lookups-go)). Está lista cuando muestra **● ACTIVA** ([5.2](README.es.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **VIGILANTE** (en el menú principal): comprueba el túnel con el intervalo que elijas y, cuando la clave de PIA caduca, crea una nueva. Elige **wgc5** y **CREAR/EDITAR**. (Opcional) activa los avisos por correo para que te lo cuente: rellena De y Para (tu dirección de correo), servidor SMTP `smtp.gmail.com:465`, usuario SMTP (tu dirección de correo) y una **contraseña de aplicación** ([5.3.1](README.es.md#531-email-alerts)), no tu contraseña normal; después pulsa **PROBAR CORREO**. Termina con **GUARDAR E INSTALAR** ([5.3](README.es.md#53-watchdog---watchdog-wireguard-configuration)). El router guarda tus contraseñas de PIA y del correo, para que el vigilante funcione sin la app.
8. **DISPOSITIVOS**: toca un dispositivo, elige **wgc5**, baja hasta el final y pulsa **APLICAR**. Puede que diga que dará al dispositivo una dirección fija: el router la recuerda para que el dispositivo la conserve, porque la asignación va con la dirección y no con el dispositivo ([5.4.2](README.es.md#542-a-practical-how-to)). Un dispositivo asignado a un túnel sale por ese túnel o no sale, no por tu conexión sin VPN ([5.4](README.es.md#54-devices---assign-rename-disable-and-delete)). Con el firmware de fábrica aún puede hacer ping a internet durante unos segundos mientras el router se reinicia, salvo que actives **ARRANQUE SEGURO** en AJUSTES; y un teléfono con datos móviles no pasa por tu router. ¿Quieres que todo lo demás también vaya por la VPN? Cambia la **Conexión predeterminada** arriba ([5.4.3](README.es.md#543-the-default-connection)). Cambiarla reinicia todos los túneles, así que los dispositivos con VPN se quedan sin internet hasta un minuto.
9. **Compruébalo:** abre **RED** en la app. Muestra por dónde sale cada túnel y la dirección que usa este dispositivo, sin necesidad de ninguna web. Un dispositivo asignado debe mostrar tu región de PIA, no tu proveedor, y tus sitios e inicios de sesión de siempre deben funcionar. ¿A qué velocidad va? **MEDIR VELOCIDAD** en la tarjeta **Router** mide tu conexión sin la VPN, y en la tarjeta de un túnel mide esa VPN. Cada prueba gasta muchos datos y te pregunta antes ([5.5](README.es.md#55-network---public-addresses)).
10. **DNS (opcional):** en el menú principal abre **DNS** y luego **AJUSTES DE DNS**. Elige un servidor en **SERVIDOR DE NOMBRES**, revisa **CIFRADO** y pulsa **GUARDAR**. La app prueba entonces una consulta y repone los ajustes anteriores si falla ([5.6](README.es.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Los ajustes recomendados están en [4.2](README.es.md#42-router-dns-settings).

**¿No tienes un router ASUS?**

11. **INDEPENDIENTE** crea en tu teléfono una configuración WireGuard para cualquier dispositivo o router. Cópiala o compártela en una app de WireGuard ([5.1](README.es.md#51-standalone---generate-a-pia-wireguard-configuration)). Es gratis.

---
