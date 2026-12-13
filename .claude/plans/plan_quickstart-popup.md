# ID-866: the quick start pop-up and the QUICKSTART update

The design, the wording agreed with Andrew on 2026-12-13 and the reasoning behind it. The item and its definition of done are in BACKLOG.md.

## The pop-up

- **Title:** Open the quick start guide?
- **Body:** It walks you through setting up your router and VPN in about ten minutes. It opens in your browser, so you can follow along while you use the app.
- **Tick box:** Don't ask again
- **Buttons:** HELP, CANCEL, OK

House style (ARCHITECTURE 13): an `AlertDialog` on `kSurface` with radius 12; title 15 `kText`; body 13 `kMuted`; the tick box ticked `kHighlight` with a `kOnPrimary` tick, outlined `kMuted`, its label 13 `kText`; buttons through `dialogActions`, CANCEL as a dismiss button.

- OK opens QUICKSTART.md on `main` with `LaunchMode.externalApplication`.
- CANCEL, the back button and a tap outside close it.
- A ticked box counts however the pop-up is closed.
- HELP opens the README's table of contents and leaves the pop-up open. It stays because every pop-up has HELP.
- It shows at each start while no router address is remembered, so it waits for `loadRememberedRouterIp()` to finish first. FORGET ROUTER IP brings it back unless the box was ticked.
- It is off by default under `flutter test`, so it doesn't cover the menu in other widget tests or the README screenshots.

## Where the choice is kept

In a file of its own on the phone, written only when the box is ticked. NVRAM is on the router, and the app has no login when the pop-up shows; a STANDALONE user has no router at all. `router_prefs.dart` holds the router address and nothing else, which a test enforces.

These say what the app keeps on the phone, so they change with it: README.md (FORGET ROUTER IP, and the privacy section's "Always" list), SECURITY.md (data handling), SECURITY-REPORT.md ("What is remembered") and play-store/privacy.html.

## Noticed while drafting step 5, from reading the code, not tested

On stock, `router_slots_screen.dart` skips the helper check while the app is locked, so a new user isn't offered jq and mailsend at step 5. The step 5 wording below says so.

## Log

- 2026-12-13: built. `lib/quickstart_prefs.dart`, `lib/widgets/quickstart_offer.dart`, `test/widgets/quickstart_offer_test.dart` (17 pass), the full run 3288 passed with line coverage 97.42%, `flutter analyze --fatal-infos` clean. With `turnOff` made to write one character, "the file is what turns it off" failed; restored, all 17 passed. `scripts/emulator-lib.sh`'s `menu` presses back when the menu isn't showing, which closes the pop-up without a tick (read, not run).

- 2026-12-13, emulator (ID-869), Andrew: "the popup appeared, and when the check box was selected it didn't reappear". Read over adb afterwards: `files/quickstart-off` present, 0 bytes, written 16:04.

## The agreed QUICKSTART.md

Copied over QUICKSTART.md when the item was built. The empty line between the IMPORTANT and TIP boxes raises markdownlint MD028; check whether anything enforces it.

````markdown
<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

## Quick start

Ten minutes, once. Everything below is explained in detail in the [README](README.md): if you're at all unsure about a step, follow its link.

**You'll need:** an existing PIA subscription (the app uses your PIA username and password, and you pay PIA nothing extra), and an ASUS router with WireGuard in VPN Fusion: stock firmware 3.0.0.4.388 or later, or Asuswrt-Merlin. No ASUS router? Skip to step 11.

> [!IMPORTANT]
> **Looking is free. Changing your router is a one-off lifetime unlock.**
>
> - **Free for everyone, forever:** STANDALONE configurations, NETWORK and its speed tests, and looking at your router's VPNs, devices, DNS and logs. You can always DISABLE or DELETE a VPN or a watchdog, and remove everything the app put on your router; your configured VPNs are kept.
> - **Needs the unlock:** creating, enabling or editing a VPN (step 6) or a watchdog (step 7), APPLY in DEVICES (step 8) and SAVE in DNS SETTINGS (step 10). The first time you tap one of these, the app offers the unlock. One lifetime payment. No subscription, ever.
>
> You buy it in the app, separately from your PIA subscription. Nothing is tracked. No ads, no advertising id. The source is on GitHub and the build instructions are good enough to follow: what you're paying for is not having to.

> [!TIP]
> **Worth knowing:**
> - Open the **hamburger menu** ([5.12](README.md#512-hamburger-menu)) on any screen to jump to things like the APP LOG or ROUTER LOG, then use your phone/tablet's back button to return to where you were.
> - **Watchdog shortcut** - if you deploy a watchdog on an empty slot, that will also create the config for that slot in one step ([6](README.md#6-notes)).
> - On **Android** turn OFF battery optimisation, on **iOS** stay on any screen that is applying **changes**  to your router until the spinner has closed ([6](README.md#6-notes)).
> - **Move** devices in DEVICES ([5.4](README.md#54-devices---assign-rename-and-disable)), not the router's web interface, which leaves them unprotected while they move.
> - Turn off **IPv6** on the router: the app protects IPv4 only, and DEVICES warns you if it's on.
> - **DNS SETTINGS** (DNS on the main menu, [5.6](README.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) sets up your router's DNS from the app, so you don't need the router's web interface. See [4.2](README.md#42-router-dns-settings) for settings that don't hand your lookups to your ISP. DNS is covered in extended detail in [ROUTER-DNS.md](ROUTER-DNS.md), with diagrams too!

---

## Step-by-step

**On the router, once** ([4.1](README.md#41-enabling-prerequisites)) in the WebUI:

1. **Turn on SSH:** Advanced Settings → Administration → System → Enable SSH, LAN only, then click **Apply**. Leave the port at 22, or note the one you choose: you'll need it in step 3.
2. **Stock firmware:** put a USB stick with a few hundred MB free in the router (NTFS, FAT32 or ext4, not exFAT, [4.1.2](README.md#412-preparing-the-usb-stick)), **USB Application** install **Download Master** ([4.1.3](README.md#413-installing-download-master)). It takes about two minutes, depending on your internet speed. Leave it alone afterwards.
3. **Merlin firmware:** make sure *Enable JFFS custom scripts and config* is on in Administration → System → Basic Config.
4. **Backup your router config:** Before using `MANAGE`, `WATCHDOG` or `DEVICES` for the first time, make a backup of your router configuration via the WebUI -> Advanced Settings -> Administration -> Restore/Save/Upload Setting -> Save setting ([5](README.md#5-using-the-app)).

**In the app:**

5. **MANAGE:** replace the pre-filled address with your router's IP address, for example `192.168.50.1` (your router's IP address is listed in the router's web page under LAN → LAN IP, in the **IP address** field), and enter the username and password you use to sign in to the router's web page. If you changed the SSH port, add it after a colon: `192.168.50.1:2222`. Then **CONNECT**. On stock, the app will ask to install two small helper programs: let it ([4.1.4](README.md#414-installing-the-helper-binaries)). It asks only once the app is unlocked, so you may not see this until step 7.
6. **CREATE** a VPN on **wgc5**: pick a region, enter your PIA username and password when asked, keep the two ping targets it suggests, then **ENABLE**. It's ready when it shows **● ACTIVE** ([5.2](README.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **WATCHDOG** (on the main menu): it checks the tunnel at your chosen interval and, when PIA's key periodically expires, builds a new one. Pick **wgc5** and **CREATE**. (Optional) turn on email alerts to be told when it does: fill in From and To (your email address), SMTP server `smtp.gmail.com:465`, SMTP username (your email address) and an **app password** ([5.3.1](README.md#531-email-alerts)), not your normal one, then tap **TEST EMAIL**. Finish with **SAVE & DEPLOY** ([5.3](README.md#53-watchdog---watchdog-wireguard-configuration)).
8. **DEVICES**: tap a device, pick **wgc5**, scroll to the bottom and **APPLY**. It may say it will give the device a fixed address: your router remembers the address so the device keeps it, because a pin follows the address, not the device ([5.4.2](README.md#542-a-practical-how-to)). A device pinned to a tunnel gets that tunnel or nothing, never your bare internet ([5.4](README.md#54-devices---assign-rename-and-disable)). Want everything else on the VPN too? Set the **Default connection** at the top ([5.4.3](README.md#543-the-default-connection)).
9. **Check it:** open **NETWORK** in the app. It shows where each tunnel comes out and the address this device is using, so you don't need an external web page. A pinned device should show your PIA region, not your ISP, and your usual sites and logins work as normal. How fast is it? **TEST SPEED** on the **Router** card measures your internet connection without the VPN, and **TEST SPEED** on a tunnel's card measures that VPN. Each test uses a lot of data, and asks you first ([5.5](README.md#55-network---public-addresses)).
10. **DNS (optional):** on the main menu open **DNS**, then **DNS SETTINGS**. Pick a resolver under **RESOLVER**, check **ENCRYPTION**, then **SAVE**. The app then tests a name lookup, and puts your old settings back if it fails ([5.6](README.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). For suggested settings, see [4.2](README.md#42-router-dns-settings).

**No ASUS router?**

11. **STANDALONE** makes a WireGuard config on your phone for any device or router. Copy or share it into a WireGuard app ([5.1](README.md#51-standalone---generate-a-pia-wireguard-configuration)). It's free.

---
````
