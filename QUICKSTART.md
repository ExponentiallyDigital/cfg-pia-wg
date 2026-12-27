<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | **English** | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

## Quick start

Ten minutes, once. Everything below is explained in detail in the [README](README.md): if you're at all unsure about a step, follow its link.

**You'll need:** an existing PIA subscription (the app uses your PIA username and password, and you pay PIA nothing extra), and an ASUS router with WireGuard in VPN Fusion: stock firmware 3.0.0.4.388 or later, or Asuswrt-Merlin. No ASUS router? Skip to step 11.

> [!IMPORTANT]
> **Looking is free. Changing your router is a one-off lifetime unlock.**
>
> - **Free for everyone, forever:** STANDALONE configurations, NETWORK and its speed tests, and looking at your router's VPNs, devices, DNS and logs. You can always DISABLE or DELETE a VPN or a watchdog, and remove everything the app put on your router; your configured VPNs are kept.
> - **Needs the unlock:** creating, enabling or editing a VPN (step 6) or a watchdog (step 7), APPLY in DEVICES (step 8), SAVE in DNS SETTINGS (step 10), SECURE STARTUP, MAX ACTIVE VPNS and GENERATE for the widget's key. The first time you tap one of these, the app offers the unlock. One lifetime payment. No subscription, ever.
>
> You buy it in the app, separately from your PIA subscription. Nothing is tracked. No ads, no advertising id. The source is on GitHub and the build instructions are good enough to follow: what you're paying for is not having to.

> [!TIP]
> **Worth knowing:**
> - Open the **hamburger menu** ([5.12](README.md#512-hamburger-menu)) on any screen to jump to things like the APP LOG or ROUTER LOG, then use your phone/tablet's back button to return to where you were.
> - **Watchdog shortcut** - if you deploy a watchdog on an empty slot, that will also create the config for that slot in one step ([6](README.md#6-notes)).
> - On **Android** turn OFF battery optimisation, on **iOS** stay on any screen that is applying **changes**  to your router until the spinner has closed ([6](README.md#6-notes)).
> - **Move** devices in DEVICES ([5.4](README.md#54-devices---assign-rename-disable-and-delete)), not the router's web interface, which leaves them unprotected while they move.
> - Turn off **IPv6** on the router: the app protects IPv4 only, and DEVICES warns you if it's on.
> - **DNS SETTINGS** (DNS on the main menu, [5.6](README.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) sets up your router's DNS from the app, so you don't need the router's web interface. See [4.2](README.md#42-router-dns-settings) for settings that don't hand your lookups to your ISP. DNS is covered in extended detail in [ROUTER-DNS.md](ROUTER-DNS.md), with diagrams too!

---

## Step-by-step

**On the router, once** ([4.1](README.md#41-enabling-prerequisites)) in the WebUI:

1. **Turn on SSH:** Advanced Settings → Administration → System → Service → Enable SSH, LAN only, then click **Apply**. Leave the port at 22, or note the one you choose: you'll need it in step 5.
2. **Stock firmware:** put a USB stick with a few hundred MB free in the router (NTFS, FAT32 or ext4, not exFAT, [4.1.2](README.md#412-preparing-the-usb-stick)), **USB Application** install **Download Master** ([4.1.3](README.md#413-installing-download-master)). It takes about two minutes, depending on your internet speed. Leave it alone afterwards.
3. **Merlin firmware:** make sure *Enable JFFS custom scripts and config* is on in Administration → System → Basic Config.
4. **Backup your router config:** Before using `MANAGE`, `WATCHDOG` or `DEVICES` for the first time, make a backup of your router configuration via the WebUI -> Advanced Settings -> Administration -> Restore/Save/Upload Setting -> Save setting ([5](README.md#5-using-the-app)). The file holds every password and key your router keeps, so put it somewhere private.

**In the app:**

5. **MANAGE:** replace the pre-filled address with your router's IP address, for example `192.168.50.1` (your router's IP address is listed in the router's web page under LAN → LAN IP, in the **IP address** field), and enter the username and password you use to sign in to the router's web page. If you changed the SSH port, add it after a colon: `192.168.50.1:2222`. Then **CONNECT**. On stock, the app will ask to install two small helper programs: let it ([4.1.4](README.md#414-installing-the-helper-binaries)). It asks only once the app is unlocked, so you may not see this until step 7.
6. **CREATE** a VPN on **wgc5**: pick a region, enter your PIA username and password when asked, keep the two ping targets it suggests, then **ENABLE**. Give the VPN DNS servers that differ from your router's own, or a stopped tunnel can stop name lookups for every device ([5.2.2](README.md#522-dns-where-your-lookups-go)). It's ready when it shows **● ACTIVE** ([5.2](README.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **WATCHDOG** (on the main menu): it checks the tunnel at your chosen interval and, when PIA's key periodically expires, builds a new one. Pick **wgc5** and **CREATE/EDIT**. (Optional) turn on email alerts to be told when it does: fill in From and To (your email address), SMTP server `smtp.gmail.com:465`, SMTP username (your email address) and an **app password** ([5.3.1](README.md#531-email-alerts)), not your normal one, then tap **TEST EMAIL**. Finish with **SAVE & DEPLOY** ([5.3](README.md#53-watchdog---watchdog-wireguard-configuration)). The router keeps your PIA and email passwords, so the watchdog can work without the app.
8. **DEVICES**: tap a device, pick **wgc5**, scroll to the bottom and **APPLY**. It may say it will give the device a fixed address: your router remembers the address so the device keeps it, because a pin follows the address, not the device ([5.4.2](README.md#542-a-practical-how-to)). A device pinned to a tunnel gets that tunnel or nothing, not your bare internet ([5.4](README.md#54-devices---assign-rename-disable-and-delete)). On stock firmware it can still ping the internet for a few seconds while the router restarts, unless you turn on **SECURE STARTUP** in SETTINGS; and a phone on mobile data isn't going through your router at all. Want everything else on the VPN too? Set the **Default connection** at the top ([5.4.3](README.md#543-the-default-connection)). Changing it restarts every tunnel, so devices on a VPN lose the internet for up to a minute.
9. **Check it:** open **NETWORK** in the app. It shows where each tunnel comes out and the address this device is using, so you don't need an external web page. A pinned device should show your PIA region, not your ISP, and your usual sites and logins work as normal. How fast is it? **TEST SPEED** on the **Router** card measures your internet connection without the VPN, and **TEST SPEED** on a tunnel's card measures that VPN. Each test uses a lot of data, and asks you first ([5.5](README.md#55-network---public-addresses)).
10. **DNS (optional):** on the main menu open **DNS**, then **DNS SETTINGS**. Pick a resolver under **RESOLVER**, check **ENCRYPTION**, then **SAVE**. The app then tests a name lookup, and puts your old settings back if it fails ([5.6](README.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). For suggested settings, see [4.2](README.md#42-router-dns-settings).

**No ASUS router?**

11. **STANDALONE** makes a WireGuard config on your phone for any device or router. Copy or share it into a WireGuard app ([5.1](README.md#51-standalone---generate-a-pia-wireguard-configuration)). It's free.

---
