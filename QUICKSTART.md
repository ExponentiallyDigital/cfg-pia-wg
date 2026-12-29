<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | **English** | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

## Quick start

Every device in your home, private and secure, through a VPN in about ten minutes. Two parts: set up your router, then set up your network. Not sure about a step? Follow its link, everything is explained in [README](README.md).

**You'll need:** an existing PIA subscription (the app uses your PIA username and password, and you pay PIA nothing extra), and an ASUS router that supports WireGuard (most do, but not all, with either ASUS or Merlin firmware). On stock firmware you'll also need a USB stick. Install the app ([3](README.md#3-pre-built-release)). No ASUS router? Skip to step 10.

> [!IMPORTANT]
> Changing your router is a one-off lifetime unlock.
>
> - **Free for everyone, forever:** [STANDALONE](https://www.exponentiallydigital.com/app/standalone) configurations, [NETWORK](https://www.exponentiallydigital.com/app/network) and its speed tests, looking at your router's VPNs via [MANAGE](https://www.exponentiallydigital.com/app/manage), [DEVICES](https://www.exponentiallydigital.com/app/devices), [DNS](https://www.exponentiallydigital.com/app/dns), and your [ROUTER LOG](https://www.exponentiallydigital.com/app/router-log). You can always DISABLE or DELETE a [VPN](https://www.exponentiallydigital.com/app/manage) or a [WATCHDOG](https://www.exponentiallydigital.com/app/watchdog), and [UNINSTALL](https://www.exponentiallydigital.com/app/settings) everything the app put on your router; your configured VPNs are retained.
> - **Needs the unlock:** writing changes to your router. The first time you tap something that does that, the app offers the unlock. One lifetime payment. No subscription, ever. You buy it in the app, separately from your PIA subscription. Nothing is tracked. No advertising id and no ads, ever.
> - **Want everything for free?** Build your own: the source code is on GitHub with build instructions. Rather not? Unlock it once and, in about ten minutes and for the price of a couple of cups of coffee, every device in your home can be on a VPN that rebuilds itself when PIA's key expires. You'll also help support and development to continue.

> [!TIP]
>
> - Open the **hamburger menu** ([5.12](README.md#512-hamburger-menu)) on any screen to jump to things like the APP LOG or ROUTER LOG, then go back to where you were.
> - On **Android** turn OFF battery optimisation, on **iOS** stay on any screen that is applying **changes** to your router until the spinner has closed ([6](README.md#6-notes)).

---

### 1. Set up your router

In the router's web page via a browser ([4.1](README.md#41-enabling-prerequisites)):

1. **Back up your router config:** make a backup of your router configuration via Advanced Settings → Administration → Restore/Save/Upload Setting → Save setting ([5](README.md#5-using-the-app)). The file holds every password and key your router keeps, so put it somewhere private.
2. **Turn on SSH:** Advanced Settings → Administration → System → Service → Enable SSH (LAN only), then click **Apply**. Leave the port at 22, or note the one you choose: you'll need it in step 5.
3. **Stock firmware only:** plug a USB stick with a few hundred MB free into the router (NTFS, FAT32 or ext4, not exFAT, [4.1.2](README.md#412-preparing-the-usb-stick)), click on **USB Application** and install **Download Master** ([4.1.3](README.md#413-installing-download-master)). It takes about two minutes, depending on your internet speed. Leave it alone afterwards.
4. **Merlin firmware only:** make sure *Enable JFFS custom scripts and config* is on in Administration → System → Basic Config.

### 2. Set up your network

Why assign every device? A device assigned to a tunnel uses that tunnel or nothing, so it doesn't fall back to your bare internet connection. The default connection then catches anything new.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["YOUR DEVICES"] -- "assigned" --> W5["wgc5: Melbourne"]
  N["NEW DEVICES"] -- "default" --> W5
  T["TABLET"] -- "assigned" --> W1["wgc1: Sydney"]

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

<p align="center"><em>Assign everything you own. The default connection catches anything new until you assign it too.</em></p>

On your phone, with the app installed? Tap the screen name below to open it.

5. **[WATCHDOG](https://www.exponentiallydigital.com/app/watchdog)**, on the main menu, checks the tunnel at your chosen interval and, when PIA's key periodically expires, builds a new one. Replace the pre-filled address with your router's IP address, for example `192.168.50.1` (your router's IP address is listed in the router's web page under LAN → LAN IP, in the **IP address** field), and enter the username and password you use to sign in to the router's web page. If you changed the SSH port, add it after a colon: `192.168.50.1:2222`. Then **CONNECT TO ROUTER**. On stock, once the app is unlocked it asks to install two small helper programs: let it ([4.1.4](README.md#414-installing-the-helper-binaries)). If you unlock at CREATE/EDIT, go back to the main menu and open WATCHDOG again so it can ask.
6. Pick **wgc5**, then **CREATE/EDIT**. Select a nearby PIA region, enter your PIA username and password, and keep the ping targets and DNS servers it suggests. If your router already uses Quad9, enter `1.1.1.1, 1.0.0.1` as the DNS servers instead ([5.2.2](README.md#522-dns-where-your-lookups-go)).

   - *Optional*, **email alerts**: turn on **Enable email alerts**, then fill in **From** and **To** (your email address), **SMTP server** `smtp.gmail.com:465`, **SMTP username** (your email address) and **SMTP password** (an app password, not your normal one, [5.3.1](README.md#531-email-alerts)). Then tap **TEST EMAIL**.

   Finish with **SAVE & DEPLOY** ([5.3](README.md#53-watchdog---watchdog-wireguard-configuration)). The router keeps your PIA and email passwords, so the watchdog can work without the app. It's ready when it shows **● ACTIVE** ([5.2](README.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Assigning a phone?** Turn off its random MAC address for your home Wi-Fi before step 7 below ([5.4.4](README.md#544-phones-and-random-mac-addresses)).

7. **[DEVICES](https://www.exponentiallydigital.com/app/devices)**: power on all your devices first. At the top of the screen set the **Default connection** to **wgc5** ([5.4.3](README.md#543-the-default-connection)). Going down the screen, tap each device and select **wgc5**, then **APPLY** at the bottom of the screen. If a device says "connect this device once to assign it", come back to this step when it's next on. A device isn't showing up? Get it to use your network, such as by opening a web page on it, then tap **REFRESH** (on Merlin, pull the list down, [5.4.5](README.md#545-where-the-device-list-comes-from)). The app may give a device a fixed address so its assignment stays with it ([5.4.2](README.md#542-a-practical-how-to)). Changing the **default connection** restarts every tunnel and takes up to a minute to complete (afterwards, moving a device is almost immediate).
8. **[NETWORK](https://www.exponentiallydigital.com/app/network)**: shows where each tunnel comes out and the address this device is using, so you don't need an external web page. A device assigned to a VPN should show your PIA region, not your ISP, and your usual sites and logins work as normal. How fast is it? **TEST SPEED** on the router card measures your internet connection without the VPN, and **TEST SPEED** on a tunnel's card measures that VPN. Each test uses a lot of data, and asks you first ([5.5](README.md#55-network---public-addresses)).

**DNS doesn't just follow your other traffic.** Before a device can open a website, it looks up the site's address. That lookup has its own servers, its own settings and, sometimes, its own route. Below is a recommended setup:

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 124, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS LOOKUP<br/>who is asking?"]
  Q --> AW5["YOUR DEVICES<br/>(assigned)"]
  Q --> AW1["TABLET<br/>(assigned)"]
  Q --> ADH["THE<br/>WATCHDOGS"]
  Q --> AS["NEW DEVICES,<br/>THE ROUTER"]
  AW5 --> W5["wgc5: Melbourne<br/>(default connection)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH<br/>server<br/>Cloudflare"]
  AS --> S["RESOLVER<br/>(encryption on)<br/>Cloudflare"]
  W5 -.-> WD(["set in<br/>WATCHDOG"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["set in<br/>DNS SETTINGS"])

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

<p align="center"><em>Who is asking decides which DNS servers answer (stock firmware: on Merlin, new devices use wgc5).</em></p>

9. *Optional*, **[DNS SETTINGS](https://www.exponentiallydigital.com/app/dns-settings)**: pick a resolver under **RESOLVER** (not Quad9 if your VPN uses it, as it does by default), check **ENCRYPTION**, then **SAVE**. The app then tests a name lookup, and puts your old settings back if it fails ([5.6](README.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). More in [ROUTER-DNS.md](ROUTER-DNS.md).

**Got a new device?** It uses wgc5 as soon as it joins, but assign it too. Until you do, it can get out without the VPN if that tunnel is switched off or being rebuilt.

**Want one device in another region?** Create a second watchdog on **wgc1**, and assign that device to it.

---

**No ASUS router?**

10. **[STANDALONE](https://www.exponentiallydigital.com/app/standalone)** makes a WireGuard config on your phone for any device or router. Copy or share it into a WireGuard app ([5.1](README.md#51-standalone---generate-a-pia-wireguard-configuration)). It's free.

---
