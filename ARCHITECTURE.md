# ARCHITECTURE.md

This app provisions Private Internet Access WireGuard configurations onto an ASUS router, and keeps them working. It does four separate jobs, and most of this document is about the last three:

1. **Generate a configuration** from PIA and hand it to you. No router is involved, and nothing is stored.
2. **Write a config into a router slot** over SSH, start the tunnel, and prove that traffic is really flowing through it.
3. **Deploy a watchdog** onto the router, which checks the tunnel on a schedule and rebuilds it unattended when it fails.
4. **Pin individual LAN devices to a tunnel**, so one device uses a VPN and another does not. On stock through VPN Fusion's device list, on Merlin through VPN Director's rules.

Optionally, **show each tunnel's state on the home screen**, refreshed without the app open. This needs the app to retain a login, but we use a _key_ restricted to a single status command, with the router login name beside it, in secure storage (Keystore-backed on Android, the Keychain on iPhone and iPad); this is **not** the router admin login/password. Nothing is kept unless the user enables this. See [10](#the-home-screen-widget), and README 5.11 for the user-facing description.

**"Slot" means one of the five WireGuard client profiles the router hardware provides**, numbered 1 to 5 and named `wgc1` to `wgc5`. They are fixed: the router has five, the app can fill any of them, and a slot holds one PIA server at a time. Nearly everything the app does to a router is scoped to a single slot, and almost every NVRAM key below is prefixed `wgcN_` for that reason.

**The two firmwares drive WireGuard in completely different ways**. _**Asuswrt-Merlin**_ exposes each of the five client slots directly through VPN Director; _**stock Asuswrt**_ hides them behind VPN Fusion, where a single profile is named by three different numbers depending on which key is being written. Nearly every awkward thing below is a consequence of that split, and the app carries both paths.

**None of this comes from vendor documentation, because there is none.** Every claim about the firmware was measured on hardware, usually by changing one thing in the web interface and diffing NVRAM either side. Entries carry the date they were measured, and say when a reading is an inference rather than a measurement.

**Start with [What this app depends on ASUS not changing](#what-this-app-depends-on-asus-not-changing).** It lists the firmware behaviours the app leans on, and it is the right first stop when a firmware update breaks something: the failure almost never looks like its cause.

- [1. How it works](#1-how-it-works)
- [2. What this app depends on ASUS not changing](#2-what-this-app-depends-on-asus-not-changing)
- [3. App processing flow](#3-app-processing-flow)
  - [3.1. Overview](#31-overview)
  - [3.2. Detail](#32-detail)
- [4. Wireguard SSH commands](#4-wireguard-ssh-commands)
  - [4.1. Merlin](#41-merlin)
    - [4.1.1. Enable](#411-enable)
    - [4.1.2. Disable](#412-disable)
    - [4.1.3. Delete](#413-delete)
    - [4.1.4. What only Merlin has](#414-what-only-merlin-has)
    - [4.1.5. Firmware detection](#415-firmware-detection)
  - [4.2. Stock](#42-stock)
    - [4.2.1. Create and enable a slot](#421-create-and-enable-a-slot)
    - [4.2.2. Enable existing slot](#422-enable-existing-slot)
    - [4.2.3. Stop/Disable](#423-stopdisable)
    - [4.2.4. Delete](#424-delete)
    - [4.2.5. VPN Fusion](#425-vpn-fusion)
    - [4.2.6. More than three client tunnels: the pktrunner error](#426-more-than-three-client-tunnels-the-pktrunner-error)
- [5. Router WireGuard NVRAM fields](#5-router-wireguard-nvram-fields)
  - [5.1. Field reference](#51-field-reference)
  - [5.2. Stock `vpnc_clientlist`](#52-stock-vpnc_clientlist)
  - [5.3. The three numbers that name one profile](#53-the-three-numbers-that-name-one-profile)
- [6. Device assignment (stock)](#6-device-assignment-stock)
  - [6.1. `vpnc_default_wan`](#61-vpnc_default_wan)
  - [6.2. Shared format](#62-shared-format)
  - [6.3. `dhcp_staticlist`](#63-dhcp_staticlist)
    - [6.3.1. Telling a reserved address from a leased one](#631-telling-a-reserved-address-from-a-leased-one)
  - [6.4. `custom_clientlist`](#64-custom_clientlist)
  - [6.5. Practical notes](#65-practical-notes)
  - [6.6. Reading the two device JSON files](#66-reading-the-two-device-json-files)
  - [6.7. `cfg_device_list` - the router and its mesh nodes](#67-cfg_device_list---the-router-and-its-mesh-nodes)
  - [6.8. `vpnc_dev_policy_list` - the assignment](#68-vpnc_dev_policy_list---the-assignment)
    - [6.8.1. How a change is written](#681-how-a-change-is-written)
    - [6.8.2. The starting state, before any VPN exists](#682-the-starting-state-before-any-vpn-exists)
    - [6.8.3. Reservations are created by ANY assignment, and never removed - MEASURED 2026-09-08](#683-reservations-are-created-by-any-assignment-and-never-removed---measured-2026-09-08)
    - [6.8.4. `vpnc_dev_policy_list_tmp`](#684-vpnc_dev_policy_list_tmp)
    - [6.8.5. Service calls](#685-service-calls)
    - [6.8.6. `vpnc_default_wan` uses the same identifier](#686-vpnc_default_wan-uses-the-same-identifier)
    - [6.8.7. `enabled` is what separates "on the internet" from "follows the default" - CONFIRMED 2026-09-08](#687-enabled-is-what-separates-on-the-internet-from-follows-the-default---confirmed-2026-09-08)
    - [6.8.8. Changing the default connection - the exact sequence, MEASURED 2026-09-08](#688-changing-the-default-connection---the-exact-sequence-measured-2026-09-08)
    - [6.8.9. Assigning a device with no DHCP reservation creates one](#689-assigning-a-device-with-no-dhcp-reservation-creates-one)
    - [6.8.10. What happens when the tunnel drops](#6810-what-happens-when-the-tunnel-drops)
    - [6.8.11. Stock leaves the old routing rule behind - MEASURED 2026-09-10](#6811-stock-leaves-the-old-routing-rule-behind---measured-2026-09-10)
    - [6.8.12. Every routing rule the app touches](#6812-every-routing-rule-the-app-touches)
  - [6.9. Time Scheduling (`MULTIFILTER_*`) - disabling a device](#69-time-scheduling-multifilter_---disabling-a-device)
  - [6.10. Device assignment on Merlin (VPN Director)](#610-device-assignment-on-merlin-vpn-director)
  - [6.11. How the router refreshes its device list](#611-how-the-router-refreshes-its-device-list)
- [7. Watchdog details](#7-watchdog-details)
  - [7.1. Shell script](#71-shell-script)
    - [7.1.1. Backoff](#711-backoff)
    - [7.1.2. Email alerting](#712-email-alerting)
  - [7.2. When the script runs, and when it does nothing](#72-when-the-script-runs-and-when-it-does-nothing)
  - [7.3. What a reconfigure does](#73-what-a-reconfigure-does)
    - [7.3.1. What reaches the script](#731-what-reaches-the-script)
  - [7.4. Cron entries](#74-cron-entries)
    - [7.4.1. The router's service queue, and how it wedges](#741-the-routers-service-queue-and-how-it-wedges)
    - [7.4.2. The second init script, and how both are made recoverable](#742-the-second-init-script-and-how-both-are-made-recoverable)
    - [7.4.3. What an uninstall leaves behind](#743-what-an-uninstall-leaves-behind)
  - [7.5. USB storage for Download Master](#75-usb-storage-for-download-master)
  - [7.6. Watchdog NVRAM fields](#76-watchdog-nvram-fields)
  - [7.7. Sample `cfg-pia-wg` output](#77-sample-cfg-pia-wg-output)
  - [7.8. `curl` polices who calls it and what it fetches](#78-curl-polices-who-calls-it-and-what-it-fetches)
    - [7.8.1. The URL check](#781-the-url-check)
    - [7.8.2. The caller check](#782-the-caller-check)
  - [7.9. Scripts that check themselves](#79-scripts-that-check-themselves)
- [8. Network traffic](#8-network-traffic)
- [9. Output \& session destruction](#9-output--session-destruction)
  - [9.1. Offering a login to a password manager](#91-offering-a-login-to-a-password-manager)
- [10. The home screen widget (ID-376)](#10-the-home-screen-widget-id-376)
  - [10.1. The status read](#101-the-status-read)
  - [10.2. The key, and what it can do](#102-the-key-and-what-it-can-do)
  - [10.3. Refreshing, and the two rules it keeps](#103-refreshing-and-the-two-rules-it-keeps)
  - [10.4. What the Kotlin side draws](#104-what-the-kotlin-side-draws)
  - [10.5. The iPhone widgets](#105-the-iphone-widgets)
- [11. Build provenance (the About screen)](#11-build-provenance-the-about-screen)
  - [11.1. The channel](#111-the-channel)
  - [11.2. Where each field comes from](#112-where-each-field-comes-from)
  - [11.3. Gradle-side notes](#113-gradle-side-notes)
  - [11.4. GNU licence text](#114-gnu-licence-text)
- [12. Appendix: readings that were superseded](#12-appendix-readings-that-were-superseded)
  - [12.1. The two-cost model for applying an assignment](#121-the-two-cost-model-for-applying-an-assignment)
  - [12.2. Placeholder records in the policy list](#122-placeholder-records-in-the-policy-list)
  - [12.3. The guard's rules, added at boot, stay](#123-the-guards-rules-added-at-boot-stay)
- [13. Appendix: House style: what the app looks like](#13-appendix-house-style-what-the-app-looks-like)
  - [13.1. The palette](#131-the-palette)
  - [13.2. The type scale](#132-the-type-scale)
  - [13.3. Controls](#133-controls)
  - [13.4. Menus, headings and logs](#134-menus-headings-and-logs)
  - [13.5. Layout constants](#135-layout-constants)
  - [13.6. Which file does what](#136-which-file-does-what)
  - [13.7. Editing a screenshot](#137-editing-a-screenshot)
- [14. Appendix: Process - BACKLOG and CHANGELOG management](#14-appendix-process---backlog-and-changelog-management)
- [15. Appendix: Process - GitHub Actions workflows](#15-appendix-process---github-actions-workflows)

## 1. <a name='how-it-works'></a>How it works

The provisioning logic in `lib/pia_service.dart` is a direct Dart translation of the command line version's [Go code](https://github.com/ExponentiallyDigital/pia-wireguard-cfg/blob/main/main.go), doing the same six steps in the same order:

1. **Find the servers.** Fetch the endpoint list from `serverlist.piaservers.net/vpninfo/servers/v6` and check PIA's signature on it, as PIA's own desktop client does. A list that fails is refused, and the last list that passed is used instead (`lib/server_list_signature.dart`; [What a reconfigure does](#what-a-reconfigure-does)). Until build 497 (2026-10-14) the signature was thrown away.
2. **Pick the fastest one.** Open a TCP connection to port 1337 on each candidate in the chosen region and keep the one that answers first.
3. **Get a session token.** POST the PIA username and password over TLS; the reply carries the token the next step needs.
4. **Make a keypair.** X25519 with RFC 7748 clamping - `k[0] &= 248`, `k[31] &= 127`, `k[31] |= 64`.
5. **Register the public key** with the chosen server over HTTPS on port 1337. PIA present a certificate signed by their own root, so the app fetches that root at runtime, turns off the platform trust store for the call, and accepts the server certificate only when its Common Name matches the server it meant to reach. Fetching the root rather than embedding it is what keeps this working when PIA rotate it.
6. **Assemble the `.conf`** from what came back, with Unix line endings.

---

## 2. <a name='what-this-app-depends-on-asus-not-changing'></a>What this app depends on ASUS not changing

Read this first when a firmware update breaks something.

Everything below was measured on hardware, not read in documentation - ASUS publish none of it. Each row says what the app relies on, where the detail is, and what breaks if it changes. If a firmware update alters one of these, the failure will usually look like something else entirely, so the "how it fails" column matters as much as the assumption.

| # | The app assumes | Detail in | If ASUS change it |
| --: | --- | --- | --- |
| 1 | `vpnc_clientlist` is `<`-separated records of `>`-separated fields, and a profile is named by THREE different numbers: its slot, its row index (`vpnc_unit`) and its index 6 | [Stock `vpnc_clientlist`](#stock-vpnc-clientlist) | Every stock operation targets the wrong profile. Silent: the app reports success and the wrong tunnel restarts |
| 2 | `vpnc_dev_policy_list` is `enabled>IP>?>index6>`, keyed by IP address, and an ENABLED index 0 differs from a DISABLED one | [`vpnc_dev_policy_list`](#vpnc-dev-policy-list-the-assignment) | Device assignment writes records the firmware ignores, or pins devices to the wrong place |
| 3 | The default connection is changed by a five-step sequence in one exact order, and `restart_default_wan` resets the key as it runs | [Changing the default connection](#changing-the-default-connection-the-exact-sequen) | The change appears to work and does nothing. Eleven probes to find this the first time |
| 4 | Per-device routing is `ip rule` at priority 100, the default connection is a pair at priority 10000, and stock NEVER removes a stale rule | [Stock leaves the old routing rule behind](#stock-leaves-the-old-routing-rule-behind-measure) | Assignments are written correctly and have no effect, because an older rule at equal priority matches first |
| 5 | `notify_rc` records the running action in `rc_service` and clears it when done; a caller finding it set waits 15s then DISCARDS its own event | [The router's service queue](#the-routers-service-queue-and-how-it-wedges) | A hung service makes the router silently ignore everything, including `reboot`. Only a power cycle recovers it |
| 6 | `/usr/sbin/curl` walks its process ancestry and refuses to run with `crond` in the chain | [`curl` refuses to run from cron](#curl-refuses-to-run-from-cron) | The watchdog can never fetch a PIA token from cron, so it can never recover a tunnel. Exits 0 with no output at all |
| 7 | `/usr/sbin/curl` refuses any URL whose host is an IP literal, silently, logging `Invalid DL URL(<ip>)` | [`curl` polices who calls it and what it fetches](#curl-refuses-to-run-from-cron) | The watchdog's encrypted DNS and its `addKey` call both stop working, with no error anywhere except `/jffs/curllst`. Both use a hostname URL with `--resolve`, which is what satisfies the check today |
| 8 | On stock, for each DNS address a running slot uses, the firmware adds `from all to <addr> iif lo lookup <table>`, tables `wgc1` 9 down to `wgc5` 5, and the LOWEST priority number wins - so the router's own lookups follow the highest-numbered slot sharing that address, never the default connection (measured again on stock 3.0.0.4.388_24386 on 2026-11-29, including table 5 for `wgc5` and the move to `wgc1` while `wgc5` was stopped). The Merlin firmware adds no such rules: it puts one route per address in the main table, the first slot to start holds it, and when that slot stops the route goes and the router's lookups leave over the WAN until a sharing slot starts (6.10, "DNS"). From build 588 (2026-11-22) the app's guard changes that on Merlin: a rule at priority 1050 minus the slot's number for each running slot that lists the address, so the highest-numbered running slot carries the lookups as on stock, and a raw-table drop refuses them while no such slot runs ([ROUTER-DNS.md](ROUTER-DNS.md#merlin-guard-rules)) | [ROUTER-DNS.md](ROUTER-DNS.md#the-router-rules) | The watchdog's name-resolution probe (ID-078) aims a lookup with a rule of the same shape at priority 1000, and would silently test the wrong path. The DNS overlap note (ID-005) would describe a consequence that no longer happens |
| 9 | Stock drives WireGuard through VPN Fusion (`restart_vpnc` / `stop_vpnc`), Merlin through `start_wgc` / `stop_wgc` | [Stock](#stock) and [Merlin](#merlin) | Enable and disable stop working on one firmware while continuing to look correct |
| 10 | `/opt/etc/init.d/S50downloadmaster` and `S50asuslighttpd` are run at boot, and are the only user-writable boot hook on stock | [Cron entries](#cron-entries) | Watchdog schedules do not survive a reboot. Nothing reports this - it simply stops running |
| 11 | The device inventory is split across `nmp_cl_json.js`, `nmp_cache.js`, `custom_clientlist`, `dhcp_staticlist` and `cfg_device_list`, none of which is complete on its own | [Device assignment (stock)](#device-assignment-stock) | Devices vanish from the assignment list, or appear without an address and cannot be assigned |
| 12 | 17 `wgcN_*` keys exist on Merlin; stock has 12 of them and no kill switch at all | [Field reference](#field-reference) | Slot editing writes keys nothing reads, or omits keys the firmware now requires |

**How to use this after a firmware update.** Work down the table. For each row, run the check named in the linked section and confirm the assumption still holds. A row that fails tells you which part of the app is now broken, and the linked section tells you what the app does about it today.

---

## 3. <a name='app-processing-flow'></a>App processing flow

How the app works, screen by screen: the main menu, then each screen that does work, STANDALONE, MANAGE, WATCHDOG, DEVICES and NETWORK, in the order the menu lists them. Each diagram reads top to bottom. The two logs, SETTINGS and ABOUT aren't drawn: each of their actions is a single step. After the diagrams, 3.1 and 3.2 describe the push operation again in plain language and then in detail, because that is the part most worth being able to check.

**The main menu.** Every screen opens from here, and the drawer offers the same destinations from anywhere in the app. EXIT is the one way out that wipes what the app holds: the logins, the generated config and the clipboard. On iOS it reads CLEAR, because Apple doesn't let an app close itself: it wipes the same things, then closes every screen above the main menu and leaves the app open there (ID-394).

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
    A["Start app"] --> B["Main menu"]
    B --> C["STANDALONE<br/>a PIA WireGuard config<br/>for any device"]
    B --> D["MANAGE<br/>the router's<br/>WireGuard slots"]
    B --> E["WATCHDOG<br/>keeps a slot's<br/>tunnel alive"]
    B --> DA["DEVICES<br/>which device uses<br/>which tunnel"]
    B --> NW["NETWORK<br/>the public address<br/>of the phone and<br/>each tunnel"]
    B --> DN["DNS<br/>the router's<br/>DNS settings and<br/>where lookups go"]
    B --> RL["ROUTER LOG"]
    B --> AL["APP LOG"]
    B --> ST["SETTINGS"]
    B --> AB["ABOUT"]
    B --> X["EXIT<br/>wipes credentials,<br/>config<br/>and clipboard"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class A,B go
    class C,D,E,DA,NW work
    class RL,AL,ST,AB step
    class X bad
```

</div>

<p align="center"><em>The main menu. STANDALONE works on the phone alone; the rest reach the router over SSH, with one login for the session.</em></p>

**STANDALONE** builds a PIA WireGuard configuration on the phone, for any device or router, and never touches yours. The key pair is made on the phone and registered with PIA over HTTPS pinned to PIA's own certificate authority. It's free: the one-time unlock is for the router features.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    H["Enter region, PIA<br/>username and password,<br/>DNS"] --> I{"GENERATE CONFIG"}
    I -->|"a required<br/>field is empty"| H
    I -->|"valid"| J1

    subgraph GEN["PiaService.generateConfig: lib/pia_service.dart"]
        J1["fetchRegions<br/>PIA's server list"] --> J2["probeLatency<br/>TCP 1337, pick<br/>the fastest"]
        J2 --> J3["getToken<br/>HTTP Basic Auth"]
        J3 --> J4["generateWgKeypair<br/>X25519, RFC<br/>7748 clamping"]
        J4 --> J5["registerKey<br/>HTTPS, CA-pinned"]
        J5 --> J6["buildConfig<br/>assemble the .conf"]
    end

    J6 --> K["GENERATED CONFIG<br/>on screen"]
    K --> L["COPY<br/>clipboard clears<br/>after 60s"]
    K --> M["SHARE / SAVE<br/>Android share sheet"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class K,L,M go
    class J1,J2,J3,J4,J5,J6 work
    class H,I step
```

</div>

<p align="center"><em>STANDALONE: a WireGuard config built on the phone, for any device. Nothing touches the router.</em></p>

**MANAGE** works on the router's five WireGuard slots, wgc1 to wgc5. Every action ends by reading the slots again, so the list shows what the router holds rather than what was asked for. Putting a PIA region on the router, CREATE then ENABLE, is described step by step in [3.1](#overview) and [3.2](#detail).

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    D1["Router login<br/>asked once per session"] --> D3["fetchSlots<br/>wgc1-5, which<br/>are up, firmware"]
    D3 --> D5["Pick a slot,<br/>then an action"]
    D5 --> A1["CREATE<br/>region and PIA login,<br/>generateConfig,<br/>createConfigToSlot"]
    D5 --> A2["ENABLE<br/>stock's tunnel limit,<br/>check targets,<br/>enableSlot,<br/>revert on failure"]
    D5 --> A3["EDIT<br/>readSlotParams,<br/>check each field,<br/>writeSlotParams,<br/>restartSlot if running"]
    D5 --> A4["DISABLE<br/>names pinned devices,<br/>pauses the watchdog,<br/>disableSlot"]
    D5 --> A5["DELETE<br/>stopWatchdog if any,<br/>deleteSlot"]
    A1 --> R["Read the slots again"]
    A2 --> R
    A3 --> R
    A4 --> R
    A5 --> R

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class A1,A2,A3 work
    class A4,A5 bad
    class R go
    class D1,D3,D5 step
```

</div>

<p align="center"><em>MANAGE: each action on a slot, and the slot list read again afterwards.</em></p>

> [!NOTE]
> WireGuard configuration is backed up before any destructive/configuration activity, and restored if any issue is detected.

**WATCHDOG** puts a script on the router that checks a slot's tunnel at the interval you pick, and rebuilds it with a fresh PIA key when its server stops answering. DISABLE pauses it and keeps its settings; DELETE removes it. [Watchdog details](#watchdog-details) has how a run decides and what a rebuild does.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    E1["Router login<br/>asked once per session"] --> E3["Firmware check,<br/>then fetchSlots"]
    E3 --> E5["Pick a slot,<br/>then an action"]
    E5 --> W1["CREATE / EDIT<br/>WatchdogDialog,<br/>check every field,<br/>deployWatchdog:<br/>script, schedule,<br/>start at boot,<br/>run once"]
    E5 --> W2["ENABLE<br/>put the schedule back,<br/>at the stored interval"]
    E5 --> W3["DISABLE<br/>remove the schedule,<br/>keep the<br/>settings: PAUSED"]
    E5 --> W4["DELETE<br/>stopWatchdog,<br/>deleteSlot"]
    E5 --> W5["VIEW WATCHDOG LOG<br/>getWatchdogLog"]
    W1 --> R["Read the slots again"]
    W2 --> R
    W3 --> R
    W4 --> R
    W5 --> R

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class W1,W2 work
    class W3,W4 bad
    class W5 step
    class R go
    class E1,E3,E5 step
```

</div>

<p align="center"><em>WATCHDOG: setting up, pausing and removing the script that keeps a slot's tunnel alive.</em></p>

**DEVICES** decides which way each device on your network reaches the internet: through one of the router's tunnels, straight out of the internet connection, or with the default connection. It works on both firmwares: [Device assignment (stock)](#device-assignment-stock) has how stock keeps all of it, and [Device assignment on Merlin](#device-assignment-on-merlin) how Merlin's VPN Director rules are read into the same state, so the screen is the same on both (ID-557, build 579 (2026-11-15)). Opening it reads everything in one round trip, because a phone on Wi-Fi pays for every round trip and none of these reads depends on another.

<a name='devices-opening'></a>
<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    L["Router login<br/>asked once per session;<br/>straight in when connected"] --> F{"`Which firmware?
*nvram get 3rd-party*`"}
    F -->|"neither"| FU["Refused: firmware<br/>not supported"]
    F -->|"stock or Merlin"| READ

    subgraph READ["DeviceAssignmentService.read: one round trip"]
        R1["NVRAM: vpnc_clientlist,<br/>vpnc_dev_policy_list,<br/>vpnc_default_wan,<br/>dhcp_staticlist,<br/>custom_clientlist,<br/>cfg_device_list,<br/>MULTIFILTER_*, ipv6_service"]
        R2["Files: nmp_cl_json.js,<br/>nmp_cache.js<br/>Kernel: ip rule show"]
        R3["Merlin: wgcN_* slots and<br/>vpndirector_rulelist in place<br/>of the vpnc_* lists"]
    end

    READ --> B["buildDeviceList<br/>join the sources, drop<br/>the router and mesh nodes,<br/>online first, then by name"]
    B --> FS["fetchSlots<br/>which tunnels are up,<br/>each slot's watchdog;<br/>left blank if it fails"]
    FS --> S["DEVICES"]
    S --> P1["DEFAULT CONNECTION<br/>Internet or a<br/>WireGuard slot, and<br/>where its devices go<br/>while that tunnel is down"]
    S --> P2["IPv6 warning<br/>when ipv6_service is on"]
    S --> P3["A row per device<br/>its name, address and<br/>connection; a note when<br/>its tunnel is down or<br/>its guard is missing"]
    S --> K["Kept current<br/>tunnels and who is online,<br/>on return and every 15 s;<br/>pull down or REFRESH to re-read"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class S,P1,P2,P3 go
    class FU bad
    class R1,R2,R3,B,FS work
    class L,F,K step
```

</div>

<p align="center"><em>Opening DEVICES: stock or Merlin, everything read in one round trip, and the list kept current while it's on screen. Nothing is written.</em></p>

**Choosing changes** writes nothing. Each change is staged on the app's session, not on the screen, which is rebuilt every time it's entered: while it lived on the screen, a glance at the log threw a dozen staged changes away.

<a name='devices-choosing'></a>
<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    S["DEVICES"] --> T1["Tap a device's<br/>connection"]
    S --> T2["Tap a device's name<br/>edit it in place;<br/>no angle brackets,<br/>32 characters at most;<br/>empty shows the<br/>detected name"]
    S --> T3["Tap DEFAULT<br/>CONNECTION<br/>Internet or a<br/>WireGuard slot"]
    T1 --> C1["default<br/>follows the<br/>default connection"]
    T1 --> C2["Internet<br/>pinned to no VPN"]
    T1 --> C3["wgcN<br/>pinned to that tunnel,<br/>shown with its state<br/>and watchdog"]
    T1 --> C4["Disabled<br/>no Internet or VPN;<br/>its pin is kept"]
    C1 --> ST["Staged, not written<br/>kept on the session, so<br/>leaving the screen loses<br/>nothing; a choice back to<br/>where it was is no change"]
    C2 --> ST
    C3 --> ST
    C4 --> ST
    T2 --> ST
    T3 --> ST
    ST --> D["DISCARD CHANGES<br/>clears them all"]
    ST --> A["APPLY N CHANGES<br/>the next diagram"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class A go
    class C4,D bad
    class C1,C2,C3,ST work
    class S,T1,T2,T3 step
```

</div>

<p align="center"><em>Choosing changes: every choice is staged on the phone, and nothing reaches the router until APPLY.</em></p>

**APPLY** is the first time anything is written to the router. It checks the router still holds what was read, so a change made in the web interface meanwhile is refused rather than overwritten, and then writes in a fixed order. The guard runs straight after the assignments are written, before the firmware installs its own rules, so a moved device is never left unguarded. And it uses the light pair of service calls, `restart_dnsmasq` and `restart_vpnc_dev_policy`, never the web interface's `restart_net_and_phy`, which bounces every port on the router.

<a name='devices-apply'></a>
<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    A["APPLY N CHANGES"] --> PW{"Unlocked?"}
    PW -->|"no"| PAY["Paywall<br/>nothing written<br/>unless bought"]
    PAY -->|"bought"| TH
    PW -->|"yes"| TH["tunnelHealth<br/>the tunnels this moves<br/>devices onto, read now"]
    TH --> CF{"Confirm<br/>each change<br/>and its warnings"}
    CF -->|"CANCEL"| NO["Nothing written"]
    CF -->|"APPLY"| CHK{"Router unchanged<br/>since the read?"}
    CHK -->|"no"| REF["Refused: changed<br/>elsewhere"]
    CHK -->|"yes"| W1

    subgraph WRITE["DeviceAssignmentService.apply: each step only when something of its kind is staged"]
        W1["Reservations<br/>dhcp_staticlist, for a device<br/>pinned with none; and those<br/>ticked for removal as a device<br/>leaves a tunnel (ID-811)"]
        W2["Names<br/>custom_clientlist, commit;<br/>no service call"]
        W3["Disabled or enabled<br/>MULTIFILTER_*, commit,<br/>restart_firewall"]
        W4["Assignments<br/>vpnc_dev_policy_list, commit"]
        W5["Guard, straight away<br/>so a moved device is held<br/>by its new tunnel's guard<br/>from the start"]
        W6["restart_dnsmasq,<br/>restart_vpnc_dev_policy<br/>the firmware's rules at 100"]
        W7["Sweep stale rules at 100<br/>for every device in the list,<br/>three passes at most"]
        WD["Stale devices ticked<br/>for deletion are removed"]
        W8["Default connection<br/>drawn in 6.8.8"]
        W9["Guard again<br/>on the final state"]
        W1 --> W2 --> W3 --> W4 --> W5 --> W6 --> W7 --> WD --> W8 --> W9
    end

    W9 --> RB{"Read back:<br/>rules as written?"}
    RB -->|"yes"| OK["Device assignments<br/>applied"]
    RB -->|"no"| WARN["Written, but the rules<br/>don't match yet:<br/>APPLY again"]
    OK --> RR["Re-read the list<br/>and the tunnels;<br/>staged changes cleared"]
    WARN --> RR
    REF --> RR

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class OK,RR go
    class PAY,NO,REF,WARN bad
    class W1,W2,W3,W4,W5,W6,W7,W8,W9 work
    class A,PW,TH,CF,CHK,RB step
```

</div>

<p align="center"><em>APPLY: confirmed, checked against the router, written in this order, and read back before it's called done. The check compares the policy list, the profiles and, when they change, the names and Time Scheduling with what was read; the read back looks for one firmware rule per device and the guard for each pin. The read back follows an apply that moved a device; a default-connection change reads back its own. Every service call waits its turn in the router's queue (7.4.1).</em></p>

The confirmation's warnings: a tunnel that is down or whose server isn't answering; devices that will be given a fixed address ([6.8.9](#assigning-a-device-with-no-dhcp-reservation-crea)); tunnels that will restart, when the default connection changes; schedules in Time Scheduling that disabling a device would switch on ([6.9](#time-scheduling-disabling-a-device)); an address that looks randomised; and a device on a VPN the app doesn't manage.

**NETWORK** shows the public address, place and provider that PIA sees for the phone, and for each tunnel that is up, beside PIA's own name for the tunnel's region. It's the quick way to check a tunnel really comes out where it should. It's free, because it only reads, and it looks up as it opens and again on REFRESH. The phone's card needs no router. The tunnels' cards need the session's router login, and without one the screen offers a link to log in, asked for as ABOUT asks.

Why ask through the router, rather than from the phone? Because the phone's own request goes out whichever way the phone does, and only the router can send one through a given tunnel. All the tunnels are asked in one SSH command. On stock, a rule for PIA's address goes into the tunnel's own table and is read back with `ip route get` before anything is sent, as ENABLE's ping does. A tunnel with no route through it is reported as not checked, rather than answered by the internet connection with your home address. Merlin binds the request to the tunnel instead, not yet measured on hardware.

<a name='network-lookup'></a>
<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    O["Open NETWORK,<br/>or REFRESH"] --> PH["lookUpThisPhone<br/>HTTPS from the<br/>phone to PIA"]
    O --> Q{"Router login<br/>this session?"}
    PH --> PC["This device<br/>address, place,<br/>provider"]
    Q -->|"no"| LG["login to router<br/>for tunnel details<br/>asks as ABOUT does"]
    LG -->|"logged in"| O
    Q -->|"yes"| F{"`Which firmware?
*nvram get 3rd-party*`"}
    F -->|"neither"| FU["Tunnels: could not<br/>look them up"]
    F -->|"stock or Merlin"| FS["fetchSlots<br/>which tunnels<br/>are up"]
    FS -->|"none"| NONE["No tunnel is up."]
    FS -->|"one or more"| AD["tunnelLookupAddress<br/>PIA's IPv4 address,<br/>below 128.0.0.0,<br/>from the phone's DNS"]
    AD --> TL["tunnelLookupCommand<br/>one SSH command,<br/>each tunnel in turn"]
    TL --> STK["Stock: a rule into<br/>the tunnel's table,<br/>checked with<br/>ip route get"]
    TL --> MER["Merlin: the request<br/>bound to the tunnel"]
    STK -->|"no route"| NR["Not checked:<br/>nothing sent"]
    STK -->|"route through<br/>the tunnel"| TC
    MER --> TC["A card per tunnel<br/>address, place,<br/>provider, PIA region"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class PC,TC go
    class FU,NR bad
    class PH,FS,AD,TL,STK,MER work
    class O,Q,LG,F,NONE step
```

</div>

<p align="center"><em>NETWORK: the phone asks PIA for itself, and the router asks PIA through each tunnel that is up. Nothing is written.</em></p>

### 3.1. <a name='overview'></a>Overview

Putting a PIA region on the router takes two steps, CREATE and then ENABLE, and a failure at either leaves the router as it was.

CREATE writes a slot. It stops the slot's tunnel if it is running, backs up whatever the slot held, and writes the new server's settings into the router's permanent memory, leaving the slot disabled. If the write fails, the backup goes back, or a slot that was empty is cleared again.

ENABLE brings the slot up, and does not call it working until the PIA server has answered. It waits for the interface, then for a WireGuard handshake, then pings the two check targets through it. If any step fails, the slot is switched off again and the message says why.

### 3.2. <a name='detail'></a>Detail

The commands here are the **Merlin** ones. Stock reaches the same result through VPN Fusion, and both are set out in [Wireguard SSH commands](#wireguard-ssh-commands). The code is `RouterSlotService` in `lib/router_slot_service.dart`.

**CREATE:**

- `ip -o link show up` says whether `wgcN` is running. If it is, the slot is disabled first, by DISABLE's own path. New settings written to a running interface never reach it: measured 2026-09-14, a slot overwritten from one region to another kept the old peer key and tunnel address while the app, the web interface and DEVICES all showed the new region.
- If the slot is occupied, its `wgcN_*` keys are backed up, and on stock `vpnc_clientlist` as well.
- The new keys are written and committed. The slot is left disabled: CREATE never starts a tunnel.
- If anything fails, the backup is written back and committed. A slot that was empty has every key written so far unset instead, so a failed CREATE cannot leave a half-written slot that neither the app nor the web interface shows.

**ENABLE:**

- `wgcN_enable=1`, `nvram commit`, then `service "start_wgc N"; service restart_vpnrouting0`. The commit comes first, so the service never reads a half-written slot.
- `ip -o link show up` is polled until `wgcN` is up. Not `wg show interfaces`, which still listed a slot taken down with `ifconfig wgcN down` (measured 2026-09-09).
- The app then waits for a WireGuard handshake. An expired PIA registration still produces an interface that sends and never receives, so an interface that is up proves nothing; a handshake is the server answering.
- The two check targets (8.8.8.8 and 1.1.1.1 by default) are pinged through the tunnel. On Merlin a failure blocks the enable. On stock the ping goes out over the WAN whatever the tunnel is doing, so there the handshake is the test and the ping is only logged.
- If any step fails, the slot is switched off again: `wgcN_enable=0`, `nvram commit`, `service "stop_wgc N"; service start_vpnrouting0`. The slot is left disabled, not put back to whichever slot ran before (ID-174), and the message says so if the tunnel was still up after the stop.

## 4. <a name='wireguard-ssh-commands'></a>Wireguard SSH commands

To manage Wireguard Merlin uses VPN Director, stock ASUS uses VPN Fusion. These are similar but different: using nvram settings to store configuration parameters, but differs in how these are applied and used. There's scant reference detail I could find on how stock officially manages things and a **lot** more by having access to Merlin's source code, so the below is my understanding which may be incorrect and have gaps.

### 4.1. <a name='merlin'></a>Merlin

VPN Director exposes each slot directly: there is no clientlist and no unit indirection. Write the `wgcN_*` keys, commit, then act on the slot **by its own number**.

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
graph TD
    K["nvram set wgcN_*<br/>17 keys, see the field reference"] --> C["`nvram commit
always before the service call,
so the service cannot read a half-written slot`"]
    C --> S["service #quot;start_wgc N#quot;<br/>or service #quot;stop_wgc N#quot;"]
    S --> R["service restart_vpnrouting0 to start<br/>service start_vpnrouting0 to stop"]
    R --> W["wgcN"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class K,W go
    class C,S,R step
```

#### 4.1.1. <a name='enable'></a>Enable

```bash
nvram set wgcN_enable=1
nvram commit
service "start_wgc N"; service restart_vpnrouting0
```

Then poll `wg show interfaces` until `wgcN` appears. The app tries five times at two-second intervals and reverts to disabled if it never comes up — the `service` call is queued through `notify_rc` and returns immediately, so a prompt return says nothing about the tunnel.

#### 4.1.2. <a name='disable'></a>Disable

```bash
nvram set wgcN_enable=0
nvram commit
service "stop_wgc N"; service start_vpnrouting0
```

Note the asymmetry: **`restart_vpnrouting0` on the way up, `start_vpnrouting0` on the way down.** Then poll until `wgcN` leaves `wg show interfaces` — unsetting keys before it has gone lets the firmware re-create `wgcN_enable` behind you.

#### 4.1.3. <a name='delete'></a>Delete

Disable as above, wait for the interface to go, then `nvram unset` all 17 `wgcN_*` keys plus `wgcN_wd_primary_ip` / `wgcN_wd_secondary_ip`, and commit. There are no `vpncN_*` runtime keys to clean up on Merlin.

#### 4.1.4. <a name='what-only-merlin-has'></a>What only Merlin has

- `wgcN_enforce` (kill switch), `wgcN_fw` (inbound firewall), `wgcN_rip` — `kMerlinOnlySlotKeys`. Writing them on stock creates keys nothing reads and DELETE does not clean up.
- `wgcN_desc` as a real firmware field. On stock the app writes it anyway, as a key of its own, because the watchdog script needs the region name from a bare `nvram get`.
- The JFFS custom-scripts partition, which the watchdog needs for reboot persistence:

  ```bash
  nvram get jffs2_scripts   # both must be 1
  nvram get jffs2_on
  ```

  The app sets and commits them if they are not already on. Stock has no equivalent and no `/jffs/scripts` hook directory, so the watchdog persists its cron entries differently there — see [Cron entries](#cron-entries).

#### 4.1.5. <a name='firmware-detection'></a>Firmware detection

`nvram get 3rd-party` returns `merlin` on Merlin and is empty on stock. Detected once per app session; every router command branches on the result.

### 4.2. <a name='stock'></a>Stock

VPN Fusion abstracts the underlying per slot calls to manipulate WG VPNs. Find the profile's **row** in `vpnc_clientlist`, set `vpnc_unit` to that row's 0-based index, then exec the `service` command:

> [!IMPORTANT]
> **`vpnc_unit` must be set before every `service` call in this section, and it is what the call acts on.** `stop_vpnc` and `restart_vpnc` take no argument: the only thing telling VPN Fusion which profile is meant is the value sitting in `vpnc_unit` when the call is made. It keeps its last value, so a call made without setting it first acts on whatever was targeted previously - silently, and with no error. This applies to **all** of the operations below, not just the one that happens to mention it.

```text
        vpnc_clientlist
              |
              +-- row 0 -- slot 5 -+
              +-- row 1 -- slot 1  |  find the row whose
              +-- row N -- slot M  |  index 2 == target slot
              |                    |
             set <-----------------+
   vpnc_unit=(row index)
              |
              v
            exec
  stop_vpnc OR restart_vpnc
              |
              v
          VPN Fusion
              |
              v
             wgcN
```

> [!IMPORTANT]
> `vpnc_unit` is the **row index**, not `5 - slot`.
>
> The WebUI can only create profiles in slot order 5,4,3,2,1, so in any list it built row 0 is slot 5, row 1 is slot 4, and so on — the row index and `5 - slot` are the same number, which is why the `5 - slot` rule looked correct.
>
> `cfg-pia-wg` lets the user pick any slot, so its lists can be in any order and only the row index holds. Measured: with rows `[slot 5, slot 1]`, enabling the slot-1 profile from the WebUI writes `vpnc_unit=1`; `5 - slot` would give `4`, a row that does not exist, and nothing comes up.
>
> Row index is a strict generalisation — it agrees with `5 - slot` on every WebUI-ordered list.

The runtime state keys are indexed differently again: `vpncN_state_t` / `vpncN_dns` / `vpncN_sbstate_t` use **index 6** of the profile's `vpnc_clientlist` record, *not* the slot number and *not* `vpnc_unit`.

> [!IMPORTANT]
> One profile carries three different indexes. For `aus_perth` in slot 1, sitting at row 1 with index 6 = 9:
>
> | Index | Value | Used by |
> |---|:-:|---|
> | slot number | 1 | `wgc1_*` keys, `service` targets |
> | clientlist row | 1 | `vpnc_unit` |
> | clientlist index 6 | 9 | `vpnc9_state_t`, `vpnc9_sbstate_t`, `vpnc9_dut_disc` |
>
> Measured: enabling then deleting wgc1 left `vpnc9_*` behind. Slot 5 is the trap - there the slot number and index 6 are both 5, so a reading taken only from wgc5 cannot tell them apart.

#### 4.2.1. <a name='create-and-enable-a-slot'></a>Create and enable a slot

Creating the first slot in the WebUI adds the below keys and populates settings.

The below examples are for `wgc5`, which is the first WG VPN created. **NB** the first slot created is numbered `5` and the last is `1`.

  1. set `wgcN_*` values:

  ```bash
  # Primary keys
  wgc5_addr=10.119.0.18/32          # local tunnel IP address assigned by the VPN server
  wgc5_aips=0.0.0.0/0               # allowed IP addresses
  wgc5_alive=25                     # tunnel keep alive in seconds
  wgc5_dns=9.9.9.9,149.112.112.112  # two DNS servers
  wgc5_enable=1                     # 1=enable, 0=disable
  wgc5_ep_addr=45.130.141.215       # FQDN or public IP of the remote PIA WireGuard peer endpoint
  wgc5_ep_addr_r=45.130.141.215     # resolved numeric IP if `wgcN_ep_addr` is a DNS name; set when the interface initialises
  wgc5_ep_port=1337                 # end point port; PIA WG uses port 1337
  wgc5_mtu=                         # maximum transmission unit, taken from the conf file that created this slot
  wgc5_nat=1                        # 1=enable, 0=disabled
  wgc5_ppub=PUBLIC_KEY              # PIA VPN server public key
  wgc5_priv=PRIVATE_KEY             # PIA user's private key
  wgc5_psk=                         # preshared key, not used by PIA.

  # VPN Fusion runtime keys, created when the slot is enabled
  vpnc5_dns=9.9.9.9 149.112.112.112 # DNS servers, set when slot is enabled, unset when disabled
  vpnc5_dut_disc=5                  # unknown, unset when slot is enabled, when disabled this is the slot #
  vpnc5_sbstate_t=0                 # unknown
  vpnc5_state_t=2                   # TBC. interface exists=2
  vpnc_unit=0                       # the ROW of the profile being acted on; retains its last value.
  ```

  2. `vpnc_clientlist` is created and contains

  ```bash
  pia-aus_melbourne>WireGuard>5>>ROUTER_ADMIN_PWD>1>5>>>0>0>Web
  ```

  3. exec `service restart_vpnc`

#### 4.2.2. <a name='enable-existing-slot'></a>Enable existing slot

  1. set `wgcN_enable=1`
  2. set `vpnc_clientlist` index 5 (vpn state) to `1` (active) — do this **before** step 3, since a slot with no profile gains a new row here and the unit is that row's index
  3. set `vpnc_unit=N` where `N` is the 0-based index of the slot's row in `vpnc_clientlist` (see [The three numbers that name one profile](#the-three-numbers-that-name-one-profile))
  4. exec `service restart_vpnc`

  `service restart_default_wan` is run by the UI when "apply to all devices" is enabled/disabled.

There is **no** `start_vpnc` command, which is why enable uses `restart_vpnc`.

#### 4.2.3. <a name='stopdisable'></a>Stop/Disable

  1. set `wgcN_enable=0`
  2. set `vpnc_clientlist` index 5 (vpn state) to `0` (disabled)
  3. set `vpnc_unit=N` where `N` is the 0-based index of the slot's row in `vpnc_clientlist` (see [The three numbers that name one profile](#the-three-numbers-that-name-one-profile))
  4. exec `service stop_vpnc`

> [!WARNING]
> `restart_vpnc` does **not** stop a tunnel. After steps 1 and 2 the WebUI reports the profile disconnected, but with `restart_vpnc` the interface stays up and keeps appearing in `wg show interfaces`. Deleting a slot must issue `stop_vpnc` too, and must resolve `vpnc_unit` *before* the row is removed from `vpnc_clientlist`. On enable, `wgcN_enable` stays `1` after `restart_vpnc` (measured 2026-09-15 on all five slots, all enabled), and the watchdog relies on it: its script stands down only on an explicit `0`.

#### 4.2.4. <a name='stock-delete'></a>Delete

Deleting a slot set to `apply to all devices` executes

```bash
service restart_default_wan
service restart_vpnc_dev_policy
```

Deleting the last WG slot executes

```bash
service restart_vpnc_dev_policy
```

#### 4.2.5. <a name='vpn-fusion'></a>VPN Fusion

 `vpncN_*` values are

  ```bash
  vpnc5_dut_disc=5   # retained after reboot
  vpnc5_sbstate_t=0  # removed after reboot
  vpnc5_state_t=2    # removed after reboot
  ```

  `wgcN_*` are **not** removed when a profile is deleted.

#### 4.2.6. <a name='pktrunner-host-table'></a>More than three client tunnels: the pktrunner error

**Measured 2026-10-14, on stock:** once more than three WireGuard client tunnels are up, starting each further one makes the kernel log this, 1 to 2 s after `restart_vpnc`:

```text
[ERROR pktrunner] runnerUcast_inetaddr_event,220: Could not rdpa_system_ipv4_host_address_table_add ret=-3
```

Enabling the 3rd client tunnel logged nothing; the 4th and the 5th each logged it once. Started the other way round, wgc4 before wgc2, the 4th and 5th logged it again, so it follows the number of client tunnels, not the slot (`scripts/pktrunner-order.sh`, ID-393). Every tunnel came up, handshook, and passed the app's ENABLE check, with 8.8.8.8 and 1.1.1.1 answering through it.

**What it is, from Broadcom's source.** `pktrunner` is the driver for Broadcom's Runner packet accelerator. Its `pktrunner_host.c`, in ASUS's GPL release for BCM4908 models (Broadcom-licensed, so it isn't copied here), is told of every IPv4 address added to any interface on the router, and adds it to the accelerator's table of the router's own addresses, for checksum offload (`CONFIG_BCM_CSO`). `-3` is `BDMF_ERR_NORES`, "No resources", in Broadcom's `bdmf_errno.h`. The table has `RDD_IPV4_HOST_ADDRESS_TABLE_SIZE` entries: 8 in the BCM4908 projects of Merlin's source tree. Other chips' sizes weren't checked, nor which one the test router has. Each client tunnel's address is one more entry, beside the router's own others: the LAN, the WAN and the WireGuard server among them.

**Measured 2026-10-14, read from the accelerator itself** with Broadcom's `bs /b/e system` (stock has `/bin/bs`), five client tunnels up: the table held 8 addresses, all in use, in the order they came up - `127.0.1.1`, the LAN, the guest network, the WireGuard server, the WAN, then wgc5, wgc1 and wgc3. The two missing were the 4th and 5th tunnels started, wgc4 and wgc2, and `127.0.0.1`, likely there before the driver loaded. So the size is 8 on the test router too, and every address whose traffic passes through the accelerator - WAN, LAN, guest network, server - had its place.

**Inferred, not measured:** the addresses that miss out cost nothing, because WireGuard is software: a tunnel's own address is decrypted to, and sent from, in the kernel, never through the accelerator. What could matter is the order. The table is first come, first served, and an address leaves it when its interface goes down, so a WAN reconnect or a reboot that brings tunnels up before the WAN could leave the WAN address out. `scripts/runner-host-table.sh` reads the table and says whether any of those addresses is missing, and with `wan` reconnects the WAN to see.

**Measured 2026-10-14, two WAN reconnects:** before and after each, the second one in which the WAN was given a new address, the WAN, the LAN, the guest network and the WireGuard server were all in the table; only wgc2 and wgc4, the 4th and 5th tunnels, were left out. The WAN gives up its place when it goes down and takes it back when it comes up, and the tunnels, which keep their addresses through a WAN reconnect, don't compete for it. So across a reconnect the harmful order wasn't seen. A reading first recorded here as after a reboot was not: the router hadn't been rebooted.

**Measured 2026-10-14, after a reboot:** read 5 minutes after the router restarted, with all five tunnels up, the same: every important address in, wgc2 and wgc4 left out. One reboot and two reconnects, so not yet a pattern proved, but nothing seen to break it. Still not measured: whether a tunnel left out of the table costs it anything, by timing the same tunnel in and out of the table.

**Measured 2026-10-15: it costs nothing measurable.** `scripts/runner-tunnel-speed.sh` timed wgc4 in the table and out of it in turn, three times each, a 25 MB download each time, every one confirmed by wgc4's own received-bytes counter: average 3886 KB/s in the table, 3774 out, -2%, with the two fastest runs of all out of it. So the message is noise in the log. That was the router's own download through the tunnel; a pinned device's traffic comes back to the router at the same tunnel address, so the same is expected for it - inferred, not measured.

**Sending the router's own traffic through one tunnel, on stock.** Measured while building that test, and worth knowing for anything else that needs it: with the tunnel's address as the source, the router routes by its main table and the traffic leaves by the WAN (2026-10-14); bound to the tunnel device, it connects and nothing ever answers (2026-10-15); a rule for the one destination address into the tunnel's routing table - stock numbers it 10 minus the slot - works, as the watchdog's DNS probe already does it: `ip rule add to <address> iif lo lookup <10 - slot> priority 1002`, taken out after. The app's ENABLE check used the first of the three until build 498 (2026-10-15), so on stock it didn't test the tunnel at all: measured 2026-10-15, its ping left by the WAN, 3 packets out of eth0 and none out of the tunnel, and answered. It uses the third now, reading the route back first and failing rather than sending a ping that could answer another way (ID-396, `kStockTunnelPingBody` in `lib/router_slot_service.dart`). Proved on the stock test router on 2026-10-15 by `check-claims.sh quick`, 45 passed and 0 failed: ENABLE-ping answered through the tunnel, and ENABLE-broken, with the tunnel refusing the ping, failed it.

**Inferred, not measured, before that reading:** the table is full by the 4th client tunnel. A failed add means only that the accelerator doesn't know that address as the router's own, so packets to it take the CPU's path instead; WireGuard runs on the CPU anyway. Nothing seen so far depends on it. The app's only part is MAX ACTIVE VPNS letting more tunnels run than ASUS's default of two, and nothing the app writes can change the table.

**Merlin** carries the same driver as a prebuilt Broadcom object, `bcmdrivers/broadcom/char/pktrunner/impl2/pktrunner.o` in `RMerl/asuswrt-merlin.ng`, with no source, so it can't change it either. Merlin sets no cap on active VPNs, so on the same hardware the same table fills, and by inference the same message is logged. Not measured on Merlin, and a web search on 2026-10-14 found no report of the message from anyone.

---

## 5. <a name='router-wireguard-nvram-fields'></a>Router WireGuard NVRAM fields

Merlin exposes 17 nvram fields per WireGuard slot, stock exposes 12.

Alongside the per-slot fields, the app keeps a handful of **global** `cfg_pia_wg_*` fields that are not tied to a slot. Every NVRAM variable the app writes must be described here.

| Field                      | Written by                          | Default      | Description                                                                                                                                                                                                               |
| -------------------------- | ----------------------------------- | ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `cfg_pia_wg_user`          | Watchdog deploy                     | –            | Your PIA username. Needed on the router because the watchdog re-authenticates with PIA unattended; stored in plaintext (see SECURITY.md).                                                                                 |
| `cfg_pia_wg_password`      | Watchdog deploy                     | –            | Your PIA password, same reasoning and same caveat.                                                                                                                                                                        |
| `cfg_pia_wg_sdate`         | First watchdog deploy or test email | today's date | `yyyy-mm-dd` the app first configured this router. Reported as the "Since ..." date in the HISTORY section of every alert email, so the counters below have a period to be counted over. Seeded once and never rewritten. |
| `cfg_pia_wg_reconfig_ok`   | Watchdog script                     | `0`          | Lifetime count of successful re-configurations, across all slots. Incremented by the deployed script when a tunnel is rebuilt.                                                                                            |
| `cfg_pia_wg_reconfig_fail` | Watchdog script                     | `0`          | Lifetime count of failed re-configuration attempts, across all slots. Incremented when the script aborts.                                                                                                                 |

The two counters are committed once per alert, never per check: `nvram commit` writes flash, and a tunnel that is broken for hours would otherwise commit every cooldown.

### 5.1. <a name='field-reference'></a>Field reference

| Field            | Merlin | Stock  | Default                      | Description                                                                                                                                                                                                                                                                             |
| ---------------- | :----: | :----: | ---------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `wgcN_addr`      |  Yes   |  Yes   | –                            | Local tunnel IP address assigned by the VPN server, in CIDR notation (e.g. `10.1.2.3`).                                                                                                                                                                                                 |
| `wgcN_aips`      |  Yes   |  Yes   | `0.0.0.0/0`                  | Allowed IP addresses.                                                                                                                                                                                                                                                                   |
| `wgcN_alive`     |  Yes   |  Yes   | `25` (seconds)               | Persistent keepalive interval.                                                                                                                                                                                                                                                          |
| `wgcN_desc`      |  Yes   | **No** | –                            | Slot's PIA region name, stored with a `pia-` prefix (e.g. `pia-aus_melbourne`) so the app's VPNs stand out among any others on the router. The watchdog strips the prefix (`REGION="${DESC#pia-}"`) before its region lookup, so the remainder must still match a real PIA region name. |
| `wgcN_dns`       |  Yes   |  Yes   | `"9.9.9.9, 149.112.112.112"` | Two DNS servers to use, actual values are set in the cfg-pia-wg app.                                                                                                                                                                                                                    |
| `wgcN_enable`    |  Yes   |  Yes   | –                            | `1` enables this slot, `0` disables it.                                                                                                                                                                                                                                                 |
| `wgcN_enforce`   |  Yes   | **No** | –                            | `1` enables the killswitch on this slot, `0` disables it. Blocks routed clients if the tunnel goes down. Stock exposes no UI to alter this - when running on stock this field will be ignored.                                                                                          |
| `wgcN_ep_addr`   |  Yes   |  Yes   | –                            | FQDN or public IP of the remote PIA WireGuard peer endpoint.                                                                                                                                                                                                                            |
| `wgcN_ep_addr_r` |  Yes   |  Yes   | –                            | Resolved numeric IP if `wgcN_ep_addr` is a DNS name (identical value if `wgcN_ep_addr` is already an IP). Set when the interface initialises.                                                                                                                                           |
| `wgcN_ep_port`   |  Yes   |  Yes   | `1337`                       | Endpoint port.                                                                                                                                                                                                                                                                          |
| `wgcN_fw`        |  Yes   | **No** | –                            | `1` enables the inbound firewall on this slot, `0` disables it.                                                                                                                                                                                                                         |
| `wgcN_mtu`       |  Yes   |  Yes   | `1420`                       | Maximum transmission unit.                                                                                                                                                                                                                                                              |
| `wgcN_nat`       |  Yes   |  Yes   | –                            | `1` enables NAT, `0` disables it.                                                                                                                                                                                                                                                       |
| `wgcN_ppub`      |  Yes   |  Yes   | –                            | PIA VPN server public key.                                                                                                                                                                                                                                                              |
| `wgcN_priv`      |  Yes   |  Yes   | –                            | PIA user's private key.                                                                                                                                                                                                                                                                 |
| `wgcN_psk`       |  Yes   |  Yes   | –                            | Reserved for a preshared key, not used by PIA.                                                                                                                                                                                                                                          |
| `wgcN_rip`       |  Yes   | **No** | –                            | Router's current external public IP address as seen by the internet.                                                                                                                                                                                                                    |

**Note: `wgcN_alive`:** Merlin sets this to 25 by default. Stock only defaults to 25 if the field is not explicitly set; the field itself is otherwise optional.

### 5.2. <a name='stock-vpnc-clientlist'></a>Stock `vpnc_clientlist`

On stock firmware, several WireGuard slot parameters are consolidated into a single nvram setting, `vpnc_clientlist`, rather than being stored as individual `wgcN_` values. This setting is a delimited string holding up to five VPN profiles, one per slot.

**Delimiters:**

- Records (profiles) are separated by `<`. The first record has no leading delimiter; each subsequent record is prefixed by `<`.
- Fields within a record are separated by `>`.

**Field schema** (applies to every record):

| Index | Field        | Meaning                                    |
| :---: | ------------ | ------------------------------------------ |
|   0   | description  | slot description (set to PIA region name)  |
|   1   | protocol     | always `WireGuard`                         |
|   2   | slot number  | maps to `wgcN_` (e.g. `5` = `wgc5_`)       |
|   3   | vpn username | ignore                                     |
|   4   | vpn password | ignore, WebUI sets to router admin pwd     |
|   5   | vpn state    | `1` = active, `0` = disabled               |
|   6   | vpnc_idx     | `10 - slot number`, maps to `vpncN_*`      |
|   7   | region       | ignore, always empty, purpose unconfirmed  |
|   8   | conn type    | ignore, always empty, purpose unconfirmed  |
|   9   | tunnel       | always `0`, purpose unconfirmed            |
|  10   | wan_idx      | always `0`, purpose unconfirmed            |
|  11   | source       | created by GUI = `Web`, app = `cfg-pia-wg` |

**Worked example:**

```text
$nvram show vpnc_clientlist
pia-aus_melbourne>WireGuard>5>>password>1>5>>>0>0>cfg-pia-wg<pia-aus>WireGuard>4>>password>0>6>>>0>0>cfg-pia-wg<pia-au_brisbane-pf>WireGuard>3>>password>0>7>>>0>0>cfg-pia-wg<pia-au_adelaide-pf>WireGuard>2>>password>0>8>>>0>0>cfg-pia-wg<pia-aus_perth>WireGuard>1>>password>0>9>>>0>0>cfg-pia-wg
```

| Index | Web UI slot 1     | Web UI slot 2 | Web UI slot 3      | Web UI slot 4      | Web UI slot 5 |
| :---: | ----------------- | ------------- | ------------------ | ------------------ | ------------- |
|   0   | pia-aus_melbourne | pia-aus       | pia-au_brisbane-pf | pia-au_adelaide-pf | pia-aus_perth |
|   1   | WireGuard         | WireGuard     | WireGuard          | WireGuard          | WireGuard     |
|   2   | 5                 | 4             | 3                  | 2                  | 1             |
|   3   | –                 | –             | –                  | –                  | –             |
|   4   | password          | password      | password           | password           | password      |
|   5   | 1                 | 0             | 0                  | 0                  | 0             |
|   6   | 5                 | 6             | 7                  | 8                  | 9             |
|   7   | –                 | –             | –                  | –                  | –             |
|   8   | –                 | –             | –                  | –                  | –             |
|   9   | 0                 | 0             | 0                  | 0                  | 0             |
|  10   | 0                 | 0             | 0                  | 0                  | 0             |
|  11   | cfg-pia-wg        | cfg-pia-wg    | cfg-pia-wg         | cfg-pia-wg         | cfg-pia-wg    |

### 5.3. <a name='the-three-numbers-that-name-one-profile'></a>The three numbers that name one profile

The single hardest thing to hold in your head about stock, and the cause of more wrong guesses during development than anything else. One WireGuard profile is referred to by **three different numbers**, and every one of them is used somewhere.

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
graph TD
    P["`One profile
*pia-aus_melbourne*`"]

    P --> S["`**Slot number** - 1..5
index 2 of the clientlist record`"]
    P --> R["`**Row index** - 0-based
position in vpnc_clientlist`"]
    P --> X["`**State index** - index 6
of the clientlist record`"]

    S --> S1["wgcN_* NVRAM keys<br/>wgc1_enable, wgc1_priv, ..."]
    S --> S2["the interface: wgc1"]
    S --> S3["nvram set wgc_unit=N"]

    R --> R1["nvram set vpnc_unit=ROW<br/>which profile stop_vpnc and<br/>restart_vpnc act on"]

    X --> X1["nvram set vpnc_default_wan=IDX<br/>the default connection"]
    X --> X2["vpnc_dev_policy_list index 3<br/>which tunnel a device is pinned to"]
    X --> X3["ip rule ... lookup IDX<br/>the routing table number"]
    X --> X4["vpncIDX_* runtime keys"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class P,S,R,X go
    class S1,S2,S3,R1,X1,X2,X3,X4 step
```

<p align="center"><em>One stock profile, the three numbers that name it, and where each one is used.</em></p>

**Worked example.** Two profiles, created by this app in the order wgc5 then wgc1:

```text
vpnc_clientlist=pia-aus_perth>WireGuard>5>>password>1>5>>>0>0>cfg-pia-wg<pia-aus_melbourne>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg
                                        ^slot 5       ^idx 5                                         ^slot 1       ^idx 9
                |----------------------- row 0 ------------------------| |------------------------- row 1 --------------------------|
```

So `pia-aus_melbourne` is **slot 1**, **row 1**, **index 9**. To stop it you write `vpnc_unit=1`; to make it the default connection you write `vpnc_default_wan=9`; to pin a device to it you write `9` into the policy record; its private key is in `wgc1_priv`; and its traffic goes to routing table `9`.

**Why `5 - slot` looked right for so long.** The web interface can only create profiles in the order wgc5, wgc4, wgc3, wgc2, wgc1, so on any list IT built, the row index and `5 - slot` give the same answer. The app lets a user pick any slot, so its lists are in creation order instead - and the moment they differ, `5 - slot` silently targets a profile that may not exist. Confirmed by watching what the web interface itself writes: with rows `[slot 5, slot 1]`, enabling wgc1 from the web interface wrote `vpnc_unit=1`.

Resolved by `vpncUnitForSlot` in `router_slot_service.dart`, which reads the list and returns the row - never arithmetic.

## 6. <a name='device-assignment-stock'></a>Device assignment (stock)

Device assignment decides how each device on your network reaches the internet: through one of the router's WireGuard tunnels, straight out of the internet connection, or wherever the router's default connection points. On stock firmware this is VPN Fusion. It's kept in NVRAM as a list of devices pinned to profiles, `vpnc_dev_policy_list`, and one default for everything else, `vpnc_default_wan`. The DEVICES screen reads and writes those lists itself, as the web interface would. It deletes the stale rules stock leaves behind, and adds the fail-closed guard, so a device pinned to a tunnel gets that tunnel or nothing ([6.8.10](#what-happens-when-the-tunnel-drops)). Merlin has no VPN Fusion device policy; there DEVICES reads and writes VPN Director's rules, as [6.10](#device-assignment-on-merlin) has, and this section is stock's.

How the screen works, step by step, is drawn in [App processing flow](#app-processing-flow) with the other screens. This section is what those steps rest on: how stock keeps each list, and what was measured about it.

| Step | What's behind it |
| --- | --- |
| [Opening DEVICES](#devices-opening) | the lists read: [6.3](#dhcp-staticlist) reservations, [6.4](#custom-clientlist) names, [6.6](#reading-the-two-device-json-files) the device files, [6.7](#cfg-device-list-the-router-and-its-mesh-nodes) the router and its mesh nodes, [6.8](#vpnc-dev-policy-list-the-assignment) the assignments, [6.9](#time-scheduling-disabling-a-device) Time Scheduling |
| [Choosing changes](#devices-choosing) | [6.8.7](#enabled-is-what-separates-on-the-internet-from-f) pinned to the internet versus following the default |
| [APPLY](#devices-apply) | [6.8.1](#how-a-change-is-written) how a change is written, [6.8.5](#service-calls) the service calls, [6.8.9](#assigning-a-device-with-no-dhcp-reservation-crea) reservations, [6.8.10](#what-happens-when-the-tunnel-drops) the fail-closed guard, [6.8.11](#stock-leaves-the-old-routing-rule-behind-measure) stale rules, [6.9](#time-scheduling-disabling-a-device) disabling a device |
| [Changing the default connection](#devices-default) | [6.8.8](#changing-the-default-connection-the-exact-sequen) the exact sequence, drawn there |

From DEVICES the app writes `vpnc_dev_policy_list`, `vpnc_default_wan`, `dhcp_staticlist` (a reservation), `custom_clientlist` (a device's name) and the Time Scheduling keys. It sets `vpnc_unit` and `wgc_unit` while it changes the default connection, and reads the rest. `scripts/clearall.sh` resets `vpnc_default_wan` and leaves the policy list alone. The code is `lib/widgets/device_assignment_screen.dart` and `lib/device_assignment_service.dart`.

Measured on hardware on 2026-09-06 and 2026-09-07, by diffing NVRAM before and after each web-interface action. `.claude/plans/plan_vpn_device_assignments.md` has the method. The reference starts with the key every device that isn't pinned follows.

> [!NOTE]
> Every IP address, hostname and MAC address in this section is invented, including in the sample records. Real values are never recorded in this repository.

### 6.1. <a name='vpnc-default-wan'></a>`vpnc_default_wan`

An integer naming the VPN that unassigned devices use. It is **index 6 (0-based)** of that profile's `vpnc_clientlist` record - the same number the `vpncN_*` runtime keys are indexed by, not the slot number and not `vpnc_unit`.

```text
vpnc_default_wan=9
vpnc_clientlist=pia-aus_melbourne>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg
                                                          ^ index 6 = 9
```

So `vpnc_default_wan=9` means slot 1, `pia-aus_melbourne`. `0` means the plain internet - no VPN.

### 6.2. <a name='shared-format'></a>Shared format

`dhcp_staticlist` and `custom_clientlist` are both single NVRAM strings using `<` as the record separator and `>` as the field separator. Names are stored **as typed**: measured 2026-09-28, the web interface wrote `DN-Test Name` with its space, and a name containing `'` and `&`, with no escaping into `custom_clientlist`. It refuses `<` and `>`, the two delimiters, and keeps at most 32 characters. (An earlier note here said the values were percent-encoded; the measurement says otherwise.)

### 6.3. <a name='dhcp-staticlist'></a>`dhcp_staticlist`

Four fields per record, always with a leading `<`:

```text
<MAC>IP>DNS>Hostname
```

| Idx | Field | Notes |
| ---: | --- | --- |
| 0 | MAC | Uppercase, colon separated |
| 1 | IP | The reserved lease |
| 2 | DNS | Per client DNS server, empty for most entries |
| 3 | Hostname | Optional, pushed into dnsmasq as the lease name |

Sample:

```text
<00:01:02:03:04:05>192.168.1.2>><05:04:03:02:01:00>192.168.1.30>>hostname2<FF:F0:E0:D0:C0:B0>192.168.1.40>>hostname5<0A:0B:0C:0D:0E:0F>192.168.1.60>>hostname6
```

Trailing fields are treated as empty if absent, so `<MAC>IP` alone is valid and the UI fills in `""` for DNS and hostname.

> [!NOTE]
> On 384.13 through the 386 branch, ASUS and Merlin briefly split hostnames into a separate `dhcp_hostnames` variable (`<MAC>hostname`). Current firmware is back on the reunified four-field layout, but any older script found on the forums may assume the split.

#### 6.3.1. <a name='reserved-or-not-the-distinction-the-screen-needs'></a>Telling a reserved address from a leased one

**Do not use the WebUI `IP Method` column as a design input.** It is not stable, and it does not mean what it appears to.

Observed 2026-09-07 on one network across a few hours, with no configuration change in between: the column first showed two values (`Automatic IP`, `MAC-IP Binding`) and later showed three, having reclassified some devices to `Static IP`. Those devices were **exactly the ones wired to an AiMesh node**, and none of them had a DHCP reservation - the LAN -> DHCP Server page listed only the four genuinely reserved devices throughout.

So `Static IP` is very unlikely to mean "this device is configured with a static address". The reading that fits the evidence is **"the router sees this address in use but has no current lease record binding it"** - which is what a client behind a mesh node looks like once the main router's view of that lease has aged or been relayed. That is an inference from one network, not a measurement.

What matters is the consequence, which does not depend on the inference being right:

- **A device can change `IP Method` on its own.** Anything derived from it would silently change with it.
- **`Static IP` does not imply a stable address.** Those devices are on ordinary DHCP leases; treating them as already-pinned means an assignment that stops working at some later lease renewal, with nothing to show for it.

**Use `dhcp_staticlist` membership instead**, which is authoritative, stable, and the thing the firmware itself keys the reservation on:

| Test | Means | Assigning it |
| --- | --- | --- |
| MAC is in `dhcp_staticlist` | reserved, the address is pinned | nothing extra to write |
| MAC is not | ordinary lease, the address can move | the app creates the reservation first, or the assignment decays at the next lease change |

Two states, not three. On the measured network that is four devices reserved and six not, rather than the seven-and-three an `IP Method` reading would have suggested.

> [!CAUTION]
> **Devices behind an AiMesh node are seen differently by the main router - RESOLVED 2026-09-08, and it does not block assignment.**
>
> AiMesh nodes report their **wireless** clients up to the main router; a device on a node's **ethernet** port is bridged transparently and never registers as a mesh client. The kernel says so directly - `<MAC> not mesh client, can't update it's ip` - for exactly the wired-behind-node devices the WebUI also labelled `Static IP`. One phenomenon, two symptoms: the AiMesh client table has no IP binding for them, so the client-tracking code cannot label them and cannot update them.
>
> **The app's own sources are unaffected**, checked on hardware for a wired-behind-node device:
>
> | Source | Has it? |
> | --- | --- |
> | `/jffs/nmp_cl_json.js` | yes - `online: 1`, `wireless: 0`, and **no `ip` field at all** |
> | `/tmp/nmp_cache.js` | yes, with the IP and the user's name for it |
> | `/proc/net/arp` | yes, on `br0` |
>
> So such a device can be listed and assigned. It also confirms the two-source design in [Reading the two device JSON files](#reading-the-two-device-json-files) is **necessary rather than tidy**: `nmp_cl_json.js` carries no address, so the IP has to come from `nmp_cache.js` for every device, not just these.
>
> The kernel messages themselves are cosmetic. They appear only in `dmesg`, never in `/tmp/syslog.log`, because `/proc/sys/kernel/printk` reads `5 4 1 7` - only priorities below 5 are forwarded, and these are informational.

> [!NOTE]
> **The guest network is a separate bridge** (`br1`, a different subnet) and is isolated from the LAN by design. **DECIDED 2026-09-08: guest devices are never offered for assignment.** They cannot reach the LAN, and routing them through a VPN slot is a different proposition from routing a LAN device.

Two behaviours confirmed 2026-09-06:

- **Removing a reservation in the WebUI is disruptive.** Deleting one entry there dropped a 5 GHz laptop hard enough to kill an RDP session running over it - the signature of `restart_net_and_phy`, which the WebUI calls and the app does not. The app never removes a reservation anyway, for the reason below.
- **A device keeps its address after its reservation is removed.** The tablet held the same IP on a plain lease afterwards, reappearing in the client list as `Automatic IP`. So removing a reservation does not immediately break an assignment keyed on that IP - it just stops guaranteeing it, and the breakage arrives silently at some later renewal. That is a worse failure than an immediate one, and it is an argument for the app never removing a reservation on unassign.

> [!NOTE]
> A real example of the fragile combination has been observed: a device with a **randomised MAC** (locally-administered bit set) that also holds a **reservation**. It looks pinned and is not; the reservation dies at the next MAC rotation and the assignment goes with it, silently.
>
> The WebUI does **not** flag this. Its `Device Type` column carries a vendor or DHCP-fingerprint string (`Microsoft`, `Sony Interactive Entertainment Inc.`, `android-dhcp-17`, and sometimes the literal `Loading manufacturer..`, a transient UI state that leaks into the client table the WebUI exports - which is where the observations in this section come from). It is not an enum and nothing in it identifies a randomised address, so the locally-administered-bit check is the app's own work, not something to read off the firmware.

> [!NOTE]
> **Nothing in the client list identifies the AiMesh node or the router itself** - the WebUI simply omits both from the export. So excluding them from the assignable list needs a signal from elsewhere; check what `/jffs/nmp_cl_json.js` carries for them before assuming.

---
### 6.4. <a name='custom-clientlist'></a>`custom_clientlist`

Up to nine fields per record. The **first record has no leading `<`**, so split on `<` and discard empty chunks rather than assuming index 0 is junk:

```text
Name>MAC>Group>Type>Callback>Keeparp>AppGroup>AppAge>AppGroupID
```

| Idx | Field | Notes |
| ---: | --- | --- |
| 0 | Name | User assigned display name |
| 1 | MAC | Uppercase |
| 2 | Group | Always written as `0` by the UI |
| 3 | Type | Icon index into the device type list in `client_function.js` |
| 4 | Callback | ROG device property, preserved on edit, otherwise empty |
| 5 | Keeparp | ROG device property, preserved on edit, otherwise empty |
| 6 | AppGroup | Parental controls / app tags, empty unless used |
| 7 | AppAge | Parental controls / app tags, empty unless used |
| 8 | AppGroupID | Parental controls / app tags, empty unless used |

Sample:

```text
hostname1>00:01:02:03:04:05>0>4>>>>><hostname2>05:04:03:02:01:00>0>60>>>>><hostname3>AA:BB:CC:DD:EE:FF>0>60>>>>><hostname4>FF:F0:E0:D0:C0:B0>0>9>>>>>
```

**Records are NOT a fixed nine indexes.** Measured 2026-09-06 on a six-record list, the counts were 9, 9, 9, 8, 6 and 6 - the WebUI writes some trailing empties and drops others, apparently depending on which firmware version created the entry. A parser that requires nine indexes rejects most of a real list.

```text
device1>AA:BB:CC:DD:EE:FF>0>60>>>>><device4>0A:0B:0C:0D:0E:0F>0>4>>>><RT-EFGH>05:04:03:02:01:00>0>24>>
```

Split on `<`, then on `>`, and treat any index past the end as empty. Group type `0` means unknown and gives a generic icon.

**A rename writes this key and nothing else (ID-261).** Measured 2026-09-28, three runs against the web interface: renaming a device changed `custom_clientlist` alone and called no `rc_service` at all, and the new name showed in the web interface and in DEVICES straight away. The device's record kept its other fields - `>0>20>>>>`, with type 20 its icon - and in one run moved to the end of the list; the list as the web interface wrote it then started with a `<`, so the leading-`<` rule above is not universal, and splitting and discarding empty chunks handles both. The app does the same (`setCustomName`, `lib/device_assignment.dart`): it renames a record in place, keeps every other field and record byte for byte, and gives a device with no record one shaped like the web interface's, `Name>MAC>0>type>>>>`, with the type from the device files so its icon stays. An emptied name removes the record, so the router shows its detected name again. Because the device files' `nickName` lags a rename until the router rewrites them, the app reads the name from `custom_clientlist` first.

### 6.5. <a name='practical-notes'></a>Practical notes

- **The two lists are independent.** A MAC can appear in one and not the other, and renaming in `custom_clientlist` does not change the DHCP hostname. The sample data above shows it both ways: `hostname4` is only in `custom_clientlist`, `hostname5` and `hostname6` only in `dhcp_staticlist`.
- **MAC is the only stable identifier.** Hostnames are not unique and are editable in one list without changing the other.
- **NVRAM has a hard size ceiling.** After `nvram set` you need `nvram commit`, and a silently truncated write is the usual failure mode once a list gets long.

### 6.6. <a name='reading-the-two-device-json-files'></a>Reading the two device JSON files

Both are plain JSON despite the `.js` extension - objects keyed by uppercase MAC, no wrapper, no trailing semicolon - so `jq` reads them directly.

> [!WARNING]
> **`/tmp/nmp_cache.js` mixes non-device keys in at the top level.** Measured 2026-09-08: alongside the MAC-keyed device objects it carries `maclist` (an ARRAY of every tracked MAC) and `ClientAPILevel` (the STRING `"5"`). A parser that assumes every value is a device object throws - `jq to_entries[] | .value.isGateway` failed with `Cannot index array with string` on exactly this. **Skip any entry whose value is not an object, and require the key to look like a MAC.**

Other traps in the same pair of files:

- `type` is an INTEGER in `nmp_cl_json.js` and a STRING in `nmp_cache.js`. The `nmp_cache` value is the user-set icon type and matches `custom_clientlist` index 3; the `nmp_cl_json` one is the raw detection.
- `name` is the auto-detected name; `nickName` is the user's and is already merged from `custom_clientlist`. So `nmp_cache.js` alone supplies the whole name chain when it is present.
- **`conn_ts` is not a last-seen time.** It reads `0` for every wired device, and the wireless ones share a value to within three seconds - the last reboot. It is a wireless association timestamp, not a last-seen time.
- **Superseded on stock by the router's live tables (ID-965): see [6.11](#how-the-router-refreshes-its-device-list), "What DEVICES does now". The rule below is still the one on Merlin, and the fallback on stock when the live read gives nothing.**
- **Liveness comes from `isOnline` in `/tmp/nmp_cache.js`, the web interface's own source, and from `nmp_cl_json.js` only for a device the cache does not list (ID-165).** Measured 2026-09-27 with a Wi-Fi tablet switched off, on for a moment, off, and on again, every 5 seconds: the cache changed within a second of the web interface each time, including the moment it was on. `/jffs/nmp_cl_json.js` is rewritten only every few minutes, to spare the flash, and was 8.5 minutes late going offline, 3 minutes late coming back, and never saw the moment at all. That reverses a 2026-09-08 rule, drawn from one snapshot of a games console ten minutes after it was switched off, when the cache still said online. A console can keep its network up in standby, so that reading may have been right, and on 2026-09-27 Andrew saw exactly that: a powered-off console, wired to a mesh node, stayed online in the web interface itself for almost an hour. The cache was matching what the router records. DEV-13 still checks a wired device that really leaves the network. `scripts/presence-probe.sh` and `scripts/webui-presence.ps1` measure it on any router.
- **What rewrites `nmp_cache.js` is a request for the client list, not the router on its own** (Merlin's source, and measured on stock on 2026-09-30 and 2026-12-20). So the 2026-09-27 reading above, taken with a web interface poll every 5 seconds, may have been measuring that poll, and a list read with no page open can be as old as the last request. See [6.11](#how-the-router-refreshes-its-device-list).
- **An offline device KEEPS its `ip` in `nmp_cache.js`**, so it stays assignable. The address is only genuinely unavailable when a device is unreserved, powered off, AND has not connected since the last reboot, because `/tmp` is rebuilt at boot.
- The router itself does not appear in `nmp_cache.js` at all. A mesh node does, indistinguishable from a client - see [`cfg_device_list` - the router and its mesh nodes](#cfg-device-list-the-router-and-its-mesh-nodes).
- **On stock, `nmp_cache.js` leaves out devices that are on, so stock reads liveness from the AiMesh client list too (ID-807).** Measured on stock 3.0.0.4.388_24386, 2026-12-03, 1.5 hours after a reboot: the cache held 8 devices, all on, and left out a tablet and a phone that were on (5 GHz, REACHABLE and STALE in the neighbour table, both with leases); `/jffs/nmp_cl_json.js` counted 10 on, and carries no address at all on stock (`ip: null`). `/tmp/clientlist.json`, the AiMesh client list, held exactly those 10, each with its address: `{<node MAC>: {"2G"|"5G"|"wired_mac": {<MAC>: {"ip", "rssi"}}}}`, the same devices the ASUS app showed as online. So ID-715's rule, a device missing from the cache is off, was right on Merlin and wrong on stock. On stock, when the AiMesh list names devices, a device is on when it is in that list or the cache says so, and off otherwise, which keeps ID-715's departed device off; its address comes from the list only when no other source has it (ID-986, 6.11). And with no address in the inventory, an offline device without a reservation has none after a reboot, which matches the ASUS app: it lists offline devices by MAC alone. Merlin's reading is unchanged. Not watched: how quickly the AiMesh list drops a device that leaves.
- **The earlier line on an offline device keeping its `ip`** held for Merlin, and on stock only for a device seen since the last reboot.

### 6.7. <a name='cfg-device-list-the-router-and-its-mesh-nodes'></a>`cfg_device_list` - the router and its mesh nodes

Read-only for this app, and the answer to "which entries in the device list are not really devices".

```text
cfg_device_list=<RT-ABCD>192.168.1.1>AA:BB:CC:DD:EE:FF>1<RT-EFGH>192.168.1.90>0A:0B:0C:0D:0E:0F>0
```

Records separated by `<`, fields by `>`: `name>IP>MAC>flag`. The flag is `1` for the router itself and `0` for a mesh node.

**Any MAC in this list is never offered as assignable.** One read covers the router and every node, by identity rather than by matching a model string or a name. The flag does not need interpreting - membership is the whole rule.

**A node that is off drops out of `cfg_device_list`, so on stock `cfg_relist` is read too (ID-807).** Measured on stock 3.0.0.4.388_24386, 2026-12-03: with the node off, `cfg_device_list` held the router alone, and the node was in the inventory as type 24 with `online: 0`, so DEVICES listed it as an offline device. `cfg_relist` holds every paired node whether it is on or not, `<MAC>MAC>MAC>time` (the node's three MACs), and every MAC in it is left out too.

This matters because a mesh node is otherwise indistinguishable from an ordinary client. Measured 2026-09-08: the node appears in `nmp_cache.js` with `isGateway: "0"`, exactly like a laptop, so that field is no help. `lan_hwaddr` and `label_mac` identify the router alone and say nothing about nodes.

A related field, not needed for exclusion but worth knowing: `nmp_cache.js` carries `amesh_isReClient` and `amesh_papMac` on devices connected THROUGH a node, where `amesh_papMac` is the node MAC. That identifies a device behind the mesh - which is assignable like any other (see [Telling a reserved address from a leased one](#reserved-or-not-the-distinction-the-screen-needs)) - not the node itself.

### 6.8. <a name='vpnc-dev-policy-list-the-assignment'></a>`vpnc_dev_policy_list` - the assignment

**SETTLED 2026-09-06** by `scripts/probe-device-assignment.sh`: eight WebUI actions, each diffed against a snapshot either side, with two control steps supplying the noise set. Records separated by `<`, indexes by `>`.

```text
enabled>IP>?>vpnc_idx>
```

| Idx | Field | Notes |
| ---: | --- | --- |
| 0 | enabled | `1` assigned, `0` not. **Both forms occur** - see below |
| 1 | **IP address** | the device LAN IP - **not its MAC** |
| 2 | ? | empty on every record observed, purpose still unknown |
| 3 | vpnc_idx | **index 6 of the target profile `vpnc_clientlist` record** - not the slot number, and not the row index |
| 4 | - | trailing empty, written unconditionally |

Worked example. Two profiles, wgc1 at clientlist index 6 = `9` and wgc5 at index 6 = `5`:

```text
vpnc_clientlist=pia-aus_melbourne>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg<pia-aus_perth>WireGuard>5>>password>0>5>>>0>0>cfg-pia-wg
vpnc_dev_policy_list=1>192.168.1.20>>9><1>192.168.1.22>>5>
```

`192.168.1.20` is on wgc1 and `192.168.1.22` is on wgc5. **Index 3 is the third of the three indexes a profile carries** - alongside the slot number and the clientlist row (`vpnc_unit`) - so resolving it needs the clientlist read first. Getting it wrong assigns the device to a different tunnel, or to one that does not exist.

> [!IMPORTANT]
> **Index 3 can point at a profile this app has no business touching.** The web interface allows up to **16 VPN profiles of any kind** - OpenVPN, WireGuard, PPTP, L2TP, or one of the built-in third-party providers - and they all share `vpnc_clientlist` and all get an index 6. So a policy record may name an OpenVPN profile just as easily as a `wgcN` one, and the app supports WireGuard only.
>
> Two rules follow, and the second is a correctness rule rather than a nicety:
>
> - The assignment picker offers **only** app-managed `wgcN` slots. A non-WireGuard profile is never an option.
> - A record pointing at a non-WireGuard profile is written back **byte-for-byte**. Rendering such a device as unassigned would silently destroy the user's existing assignment on the next write - it must be shown as belonging to a VPN this app does not manage, and left alone.

> [!IMPORTANT]
> **The record is keyed by IP, so a device whose address is unknown cannot be assigned at all.** `/jffs/nmp_cl_json.js` - the persistent device inventory, and the only source that lists offline devices - carries no `ip` field. The address therefore comes from `/tmp/nmp_cache.js` when that file exists, and otherwise from `dhcp_staticlist`, which holds MAC-to-IP for every reserved device whether it is online or not. A device that is both unreserved and absent from the cache has no address to write and none that could safely be invented, so it is listed but not assignable.

#### 6.8.1. <a name='how-a-change-is-written'></a>How a change is written

| Action | Before | After |
| --- | --- | --- |
| Assign one device | *(empty)* | `1>192.168.1.20>>5>` |
| Assign a second to the same tunnel | `1>192.168.1.20>>5>` | `1>192.168.1.20>>5><1>192.168.1.21>>5>` |
| **Move** `.20` from wgc5 to wgc1 | `1>192.168.1.20>>5><1>192.168.1.21>>5>` | `1>192.168.1.21>>5><1>192.168.1.20>>9>` |
| Unassign `.21` | `1>192.168.1.21>>5><1>192.168.1.20>>9>` | `1>192.168.1.20>>9>` |

> [!IMPORTANT]
> **A move is a delete plus an append, not an edit in place.** Record order is not stable across a change, so the app must rebuild the whole list from its own model and write it in one go, keyed on IP. Any code that patches the string positionally, or assumes a device keeps its index, will corrupt the list the first time a user moves a device.

> [!IMPORTANT]
> **A record being present does not mean the device is assigned.** On a freshly rebuilt router that had never had a `wgc` slot configured, the list already read:
>
> ```text
> 0>192.168.1.20>>0<0>192.168.1.21>>0<0>192.168.1.22>>0<0>192.168.1.23>>0
> ```
>
> Four records, all `enabled=0` and `vpnc_idx=0`, one for each device holding a **DHCP reservation** (the router itself and the mesh node excluded). Those records were left behind by assignments made and undone rather than seeded by the firmware - see [Placeholder records in the policy list](#placeholder-records-in-the-policy-list) - and the probe separately showed that unassigning can remove a record outright. **Both forms mean the same thing.**
>
> Two consequences, and the first is a security bug waiting to happen:
>
> - **Read index 0, never mere presence.** A parser that treats "in the list" as "assigned" reports every reserved device as being on a VPN when none of them are.
> - **Preserve records the app did not create.** Writing only the app's own assignments would drop the placeholders the firmware maintains. Rebuild the list from the existing one with the app's changes applied, rather than from the app's model alone.

#### 6.8.2. <a name='the-starting-state-before-any-vpn-exists'></a>The starting state, before any VPN exists

An **untouched router has an empty `vpnc_dev_policy_list`** - no records at all, not a list of zeros. The screen therefore has to render "every device is on the default connection" from an empty string. Records that look like placeholders are leftovers from assignments made and undone; two earlier readings of them are retracted in [Placeholder records in the policy list](#placeholder-records-in-the-policy-list).

What the WebUI shows in that state, observed on a rebuilt router with `wgc1` freshly created and nothing assigned (2026-09-07):

- **"Internet Connection" is itself an entry in the server list**, marked *Default Connection*, with **"Apply to all devices" ON**.
- The device picker offers **all** known devices, reserved or not.
- A newly created VPN profile starts with **no devices assigned**.

#### 6.8.3. <a name='reservations-are-created-by-any-assignment-and-n'></a>Reservations are created by ANY assignment, and never removed - MEASURED 2026-09-08

Assigning devices in the WebUI and then unassigning them again produced this, with the policy list left empty:

```text
dhcp_staticlist=<AA:BB:CC:DD:EE:FF>192.168.1.20>>hostname1<...>   # 4 named, typed by hand
                <0A:0B:0C:0D:0E:0F>192.168.1.21>>                 # 6 new, hostname EMPTY
vpnc_dev_policy_list=                                             # nothing assigned
```

Three things follow:

- **Assigning to the "Internet Connection" profile creates a reservation too.** It is not VPN-specific: binding a device to *any* profile pins its address, because every profile is keyed by IP. So the expensive path is reached by an action that does not look like it involves a VPN at all.
- **Unassigning does NOT remove the reservation.** This was previously an open sub-question answered only by inference; here the policy list is empty and all ten reservations remain. Reservations accumulate and are never cleaned up.
- **The reservation is created once and stays.** After a user has assigned devices even briefly, every one of them is reserved, so later assignments and reassignments write nothing to `dhcp_staticlist` at all. A router that has ever used VPN Fusion is likely to arrive in that state already.

#### 6.8.4. <a name='vpnc-dev-policy-list-tmp'></a>`vpnc_dev_policy_list_tmp`

Confirmed: it holds the **previous committed value** of `vpnc_dev_policy_list`. After every one of the eight steps, `_tmp` equalled the list as it stood before that step. It is the WebUI rollback copy.

The app writes it the same way: `_tmp` is set to the outgoing value, copied on the router, and then the list is set (`kSavePolicyListTmpCommand`, before both writers, APPLY and DELETE).

It is more than a rollback copy. **`restart_vpnc_dev_policy` adds rules only for the records that differ from `_tmp`** (ID-459). Until build 526 (2026-10-20) the app never wrote `_tmp`, and on 2026-10-20 the maintainer's router still held an 11-record `_tmp` from an old web-interface visit, while the list had 15. Watched once a second through two APPLYs:

- TABLET was pinned to wgc1 as `1>IP>>9>`, which `_tmp` already held, and the firmware added no rule at 100 for it.
- The three records `_tmp` lacked had their rules added again on every restart, a second copy each, which the stale-rule sweep then removed.
- The 10 records `_tmp` held unchanged gained nothing.

So ID-183's measurement, that every restart re-adds a rule for every record, was most likely this same comparison against an older `_tmp`. The sweep stays either way: it is what removes a moved device's old rule.

#### 6.8.5. <a name='service-calls'></a>Service calls

Exactly three, in this order, for an assignment change to a device that **already has a DHCP reservation**:

```sh
service stop_vpnc                    # the tunnel must be down first - see below
service restart_vpnc_dev_policy      # applies the new list
service restart_vpnc                 # brings the tunnel back
```

But when the device has **no reservation** and the firmware has to create one, the middle call becomes a chained pair and the cost changes completely:

```text
notify_rc restart_net_and_phy;restart_vpnc_dev_policy;
```

`restart_net_and_phy` restarts the network **and the physical layer**. Every switch port bounces, which takes down anything wired downstream - a second router, an AP, a switch, and everything behind it - and it renews the WAN lease, which on a residential connection usually means a new public address. Confirmed 2026-09-06: the LAN dropped at `20:11:41`, `udhcpc_wan` re-leased at `20:11:58`, and DDNS registered a new address at `20:12:08`. The `restart_vpnc_dev_policy`-only steps earlier in the same run caused none of that.

And for "apply to all devices", the same shape with the middle call swapped:

```sh
service stop_vpnc
service restart_default_wan          # applies vpnc_default_wan
service restart_vpnc
```

All of these go through `notify_rc`, which queues and returns immediately, so none of them is finished when the call returns - the same trap that produced the watchdog deploy race in 409. Verify by polling, do not sleep and hope.

#### 6.8.6. <a name='vpnc-default-wan-uses-the-same-identifier'></a>`vpnc_default_wan` uses the same identifier

Turning on "apply to all devices" for wgc1 set `vpnc_default_wan=9` - the clientlist index 6 again, not the slot. Turning it off set it back to `0`. So `0` means plain WAN and any other value is an index-6 identifier, which settles the open question in [`vpnc_default_wan`](#vpnc-default-wan).

#### 6.8.7. <a name='enabled-is-what-separates-on-the-internet-from-f'></a>`enabled` is what separates "on the internet" from "follows the default" - CONFIRMED 2026-09-08

Two records can both carry index `0` and mean different things:

```text
1>192.168.1.200>>0>    enabled, index 0  -> pinned to Internet Connection, IGNORES the default
0>192.168.1.73>>0>     disabled          -> follows the default connection
```

The router's own interface renders the difference, which is how it was confirmed: with the tunnels stopped so its device lists could be read, a device holding an ENABLED index-0 record showed as **selected** under Internet Connection, while every device holding a DISABLED record showed as a **greyed** selection there. Same list, same column, two states.

This matters because unassigning in this app writes the disabled form. A user who then looks at the web interface sees their device greyed under Internet Connection and may read that as "pinned to the internet" - it is not, it follows whatever the default connection is. The distinction is exactly the one that decides whether a device leaks or fails closed when a tunnel drops (3.3.6).

**The app models both since 421.** `DevicePolicy.isAssigned` is the enabled flag alone - index 0 does not disqualify a record - so `assignedIndexFor` returns `0` for a device pinned to the internet and `null` for one that follows the default. The per-device picker offers both as separate choices: *default*, which names what the default currently resolves to, and *Internet*, which pins and ignores the default from then on. Until 421 only the first existed, so a device deliberately pinned to the internet was displayed as following the default and rewritten as such on the next apply.

#### 6.8.8. <a name='changing-the-default-connection-the-exact-sequen'></a>Changing the default connection - the exact sequence, MEASURED 2026-09-08

Writing `vpnc_default_wan` does nothing on its own, and eleven probes were needed to find out why. The sequence below is the only one that works; every element is load-bearing and none of it is guessable.

```sh
nvram set vpnc_unit=<clientlist ROW of the target>
service stop_vpnc                 # stops the profile vpnc_unit names
service restart_default_wan       # tears the clients down AND resets the key to 0
nvram set vpnc_default_wan=<index 6 of the target>
nvram set wgc_unit=<SLOT number of the target>
nvram commit
service restart_vpnc              # starts the target, and THIS installs the routing
```

What the app does with it, in `_setDefaultConnection`: the same sequence, with a wait after each step, the switch to Internet, which has no target, the old default started again, and a read back before it says the change is made.

<a name='devices-default'></a>
<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    U["vpnc_unit = the new<br/>default's row; the old<br/>default's when the new<br/>one is Internet"] --> S1["stop_vpnc<br/>wait for that<br/>tunnel to go"]
    S1 --> S2["restart_default_wan<br/>wait for vpnc_default_wan<br/>to reset to 0"]
    S2 --> T{"New default"}
    T -->|"a tunnel"| S3["vpnc_default_wan =<br/>its index 6,<br/>wgc_unit = its slot,<br/>commit"]
    S3 --> S4["restart_vpnc<br/>wait for wgcN: this installs<br/>the LAN rules at 10000"]
    T -->|"Internet"| O
    S4 --> O{"Old default a tunnel,<br/>still switched on,<br/>and not running?"}
    O -->|"yes"| S5["vpnc_unit = its row,<br/>restart_vpnc"]
    O -->|"no"| RB
    S5 --> RB{"vpnc_default_wan and<br/>the rule at 10000 agree?"}
    RB -->|"yes"| OK["Default connection set"]
    RB -->|"no"| W["Warning: the router<br/>doesn't show it yet"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class OK go
    class W bad
    class U,S1,S2,S3,S4,S5 work
    class T,O,RB step
```

</div>

<p align="center"><em>Changing the default connection: the one change that stops and restarts tunnels, about a minute. Every step is load-bearing; 6.8.8 has the eleven probes that found the order.</em></p>

> [!IMPORTANT]
> **`vpnc_unit` is a pointer the firmware keeps between calls, and both services act on it.** Switching the default to the plain internet has no target profile, so there is no row to write - and until 458 the app wrote none and ran `restart_vpnc` anyway, which started whatever profile the pointer was last aimed at. Measured 2026-09-21: a MANAGE DISABLE had left it on wgc1's row, so returning the default to Internet started wgc1 - interface, routes and DNS rules up, `vpnc_clientlist` still reading disabled, and the WebUI still showing Disconnected. The teardown now names the OUTGOING default, and `restart_vpnc` runs only when there is a target to start (ID-172).

Three different numbers name the same profile here. For wgc5 in a two-profile list they are row `1`, index 6 `5`, slot `5`; for wgc1 they are `0`, `9`, `1`. Getting `vpnc_unit` wrong is the quiet failure - the wrong tunnel is stopped and restarted, nothing else complains, and the default is silently not applied.

What the default connection actually IS, once applied - a pair of rules at priority 10000, one per bridge:

```text
10000:  from all iif br0 lookup 5
10000:  from all iif br1 lookup 5
```

They are installed by `restart_vpnc` starting the target, not by writing the key.

> [!IMPORTANT]
> **`restart_default_wan` is a teardown, not a routing refresh.** It stops every WireGuard client - `wg show interfaces` comes back empty - and resets `vpnc_default_wan` to `0`. That reset is why writing the key first always failed: the value went in ahead of the thing that clears it. The app must never call it except as step 3 of this sequence.

> [!IMPORTANT]
> **`notify_rc` only queues.** Issued back to back the whole sequence completes in two seconds and fails, because `restart_default_wan` runs after the values have been written. Each step has to be waited for. The app polls rather than sleeping: the target leaving `wg show interfaces`, then the key reading `0`, then the target returning - which takes about six seconds in total against fifty-five for fixed sleeps.

Things that do NOT work, all measured rather than assumed:

- writing `vpnc_default_wan` alone - the key holds, no route changes
- `restart_vpnc_dev_policy` - applies device assignments, does nothing for the default
- `restart_vpnc` alone after writing the key - the key holds, no route changes
- writing the key before `restart_default_wan`, in any combination, stopped or running
- a `vpnc_clientlist` field - the list is byte-for-byte identical either side of a web-interface change

The cost is real and the app warns before doing it: the tunnels stop and restart, and anything using them loses its connection for the duration. A watchdog reports it only if its check happens to land inside the few seconds it takes (ID-191). Assigning a device does none of that.

#### 6.8.9. <a name='assigning-a-device-with-no-dhcp-reservation-crea'></a>Assigning a device with no DHCP reservation creates one

The device used for the final step had no reservation. Assigning it added one to `dhcp_staticlist`:

```text
<AA:BB:CC:DD:EE:FF>192.168.1.22>>
```

MAC, IP, empty DNS, **empty hostname**. That follows from the binding being by IP: the firmware has to pin the address before a policy on it means anything. Two consequences for the app:

- Assigning a device is not a read-only act on `dhcp_staticlist`. If the app writes `vpnc_dev_policy_list` itself, it must add the reservation too, or the assignment decays the moment the lease moves.
- For a device using **MAC randomisation** the reservation is pinned to the address it happens to be using now, so it breaks silently at the next rotation. Warn, or refuse.

> [!NOTE]
> **Creating the reservation is not expensive, as long as the app creates it.** Measured 2026-09-08: writing `dhcp_staticlist` and `vpnc_dev_policy_list` and then calling only `restart_dnsmasq` and `restart_vpnc_dev_policy` applies the assignment with **nothing bouncing** - the WAN address unchanged, no `restart_net_and_phy` in the syslog, a wired SSH session held. The WebUI reaches for the heavy call for this case and the app does not need to, so the reservation is created without ceremony and without a warning. The two-cost model that preceded this, and the Broadcom defect the heavy call provokes, are in [The two-cost model for applying an assignment](#the-two-cost-model-for-applying-an-assignment).

> [!IMPORTANT]
> **The WebUI disables the tunnel before changing its assignments.** Every observed WebUI sequence starts with `stop_vpnc`. That is the WebUI being careful rather than a rule of the firmware: the app changes assignments on a running profile and they take effect.

#### 6.8.10. <a name='what-happens-when-the-tunnel-drops'></a>What happens when the tunnel drops

**On its own, stock does not quite fail closed. With the app's fail-closed guard, a pinned device gets its tunnel or nothing** (ID-213, build 460 (2026-09-24)).

Measured with one device pinned to wgc1 and a ping running on it throughout (`.claude/testing/runsheets/2026-09-24_fail-closed*.md`), then confirmed end to end with the built guard on a freshly reset router (`2026-09-24_guard-check.md` beside it, run 3): 537 replies across a rebuild, a DISABLE, both tunnels stopped in the web interface and moves between tunnels, every one from a tunnel and none from the ISP.

| What happened to the tunnel | Without the guard | With the guard | Measured |
| --- | --- | --- | --- |
| Its server stopped answering: a PIA registration ageing out, interface still up | blocked - the router answers "Destination host unreachable" | blocked | 2026-09-20 (BRK-1), 2026-09-24 |
| The watchdog rebuilt it with `restart_vpnc` | about one second out through the default connection | blocked | 2026-09-24; for the build 491 (2026-10-03) design, 2026-10-03 |
| DISABLE in the app, or turned off in the web interface | out through the default connection for as long as it stays off: another tunnel, or the WAN in the clear when the default is Internet | blocked | 2026-09-08, 2026-09-21 (DEF-7), 2026-09-24; for the build 491 (2026-10-03) design, 2026-10-03 (`stop_vpnc`) |
| A reboot | out through the WAN until the tunnels start | blocked: the router's Network Services Filter holds from boot, until the boot hook puts the rules back (ID-348, build 488 (2026-10-01)) | 2026-10-01, watched from a pinned device (`scripts/check-reboot.sh`, a probe a second): 3 of 3 boots with nothing out of the WAN. Before build 488 (2026-10-01), 4 of 6 leaked, for 3 to 6 seconds each |

**A device that isn't pinned follows the default connection, and what happens to it depends on why the default VPN stopped** (ID-1283). The guard has no rule for it.

| The default VPN | A device that isn't pinned | Firmware | Rests on |
| --- | --- | --- | --- |
| Is up but not answering | No internet, name lookups included | Stock | Measured 2026-12-12, one run (ID-844, ID-847's BRK-12): the default's rules stayed, a PC's lookup timed out and its ping lost 3 of 3 |
| Is switched off | On the internet without the VPN | Stock | Measured 2026-12-28, one run: the default's rules went, and the route was the internet connection until the tunnel was back |
| Is deleted | On the internet without the VPN | Both | The app puts the default back to the Internet (`_releasePinnedDevices`), and its question says so |
| Is being rebuilt or restarted | May be on the internet without the VPN for about a second | Stock | Inferred: no record of it was found for the default. Measured on 2026-09-24 for another tunnel, whose device went out through the default for about a second |
| Is switched off | On the internet without the VPN | Merlin | Inferred: Merlin takes the tunnel's kill switch away with it (ID-567, 6.10) |
| Is down, being rebuilt or restarted, while switched on | Held if that tunnel's own kill switch is on, and otherwise out by the internet connection | Merlin | Inferred from Merlin's source and 6.10's readings. The app's guard covers only pinned devices: `wanted()` in `lib/merlin_guard.dart` adds nothing for the devices of a whole-network rule |

Why it leaks. The firmware's rule for a pinned device is `100: from <ip> lookup <table>`, and the table is not a small one: it carries a copy of the router's own routes, including `default via <ISP gateway> dev <WAN>`. While the tunnel is up its two `/1` routes are more specific and win. When the tunnel goes, those routes go with the interface, and what is left in the table sends the device straight out of the WAN. When the firmware removes the rule as well - DISABLE does - the device falls to the default connection's rules at 10000 instead. On 2026-09-24 the two paths could be told apart by a ping's TTL, because they answered in the same 11 ms: 58 through the Melbourne tunnel, 56 through the ISP. TTL only distinguishes paths against a reference like that - a UK server answered with 56 through its tunnel - so a runsheet that needs to tell paths apart puts the tunnels in regions with clearly different times.

What does NOT close it, both measured on 2026-09-24:

- **A blackhole route in the slot's table.** The firmware rebuilds that table on every restart, so the route is gone after the first rebuild - and while it lasted, the copied WAN default at metric 0 beat it at metric 1000 anyway. Worse, the rule that pointed a device at that table outlived the tunnel, so DISABLE then sent the device out through the ISP in the clear rather than through the default connection's tunnel.
- **Anything in the firewall.** `restart_vpnc` rebuilds the FORWARD chain, so counting or dropping rules added there were gone at the exact moment they were needed.

What does: **rules, because the firmware only ever removes the rules it made itself, and a routing table of the app's own** (ID-364, build 491 (2026-10-03), the shape of Merlin's kill switch). Per pinned device, two rules:

```text
90:  from <ip> lookup <200 + slot>    the guard's own table for that tunnel
91:  from <ip> blackhole              whatever that table can't route is dropped
```

And per tunnel with a pinned device, one table, `200 + slot`, holding the tunnel's default and the router's local routes, and nothing else:

```text
default dev wgcN                      while the tunnel is up
<the LAN and guest bridges, loopback, the router's WireGuard and OpenVPN servers, copied from main>
```

**The table is defined by what it never holds: a route out of the WAN.** Local routes are copied from main by device, a whitelist (`dev (br|lo|wgs|tun)`), so an interface nobody thought of is left out, which fails closed. A route on a `tun` device that is a default or wider than /8 is left out too, and taken out if it is there, because an OpenVPN client of the router's own uses `tun` devices and takes the whole internet that way (ID-932). Nothing via the WAN can match. Every guard run also takes out anything in the table it wouldn't have put there, whatever put it there. Main holds host routes to the router's own DNS servers via the WAN beside its default and the WAN subnet (measured 2026-10-03), and none of them is copied, so a pinned device's traffic to those servers goes through its tunnel like everything else.

**When the tunnel stops, the kernel takes its routes out of every table, the guard's included, so a pinned device reaches rule 91 with nothing having to run.** Measured 2026-10-03: after `stop_vpnc` the interface was gone within 0.26 s and its route in the guard's table with it, and the device was refused; with rule 91 removed, its traffic went out of the WAN. That covers a rebuild, a DISABLE and a tunnel switched off in the web interface by construction, whatever the timing. After `restart_vpnc` the interface was back within about a second, and the table stayed empty, so the device stayed refused, until the guard's next run refilled it.

Measured the same day for the table itself, by `ip route get ... iif br0` for an address nothing on the LAN used: the internet, the WAN gateway and the router's DNS servers went through the tunnel; the LAN, a guest bridge and the WireGuard server's peers stayed local; and with the table's default gone, the internet and DNS were refused and the LAN still answered.

Builds 460 to 490 used the same two priorities with a different shape: rule 90 looked up the firmware's own table with `suppress_prefixlength 0`, which refuses the copied WAN default but not the WAN host and subnet routes in that table, so rules 88 and 89 named each of those addresses (ID-347), and a cron entry ran the guard every minute to keep them current (ID-316). It held, but it was 72 rules for six devices, it went stale whenever the router's DNS servers or WAN changed, and at every watchdog tick the cron's run met the watchdog's own in the same second, which crashed the firmware's `asd` daemon (ID-361). The guard's first run takes rules 88 and 89 out and replaces the old rule 90, and the app takes the cron entry out.

**One script owns them**, `/jffs/cfg-pia-wg/guard.sh` (`lib/fail_closed_guard.dart`). It works out the wanted set afresh from `vpnc_dev_policy_list` every time - an enabled record whose index names a WireGuard profile - and adds or removes rules until the router matches, so a pin made or removed in the web interface is followed at its next run. It takes a `mkdir` lock, so two runs never add the same rule: the lock holds the run's process number, and another run takes it only when that process is gone or is no longer `guard.sh` (ID-929). Until build 617 (2026-12-19) a lock was broken after 10 seconds whoever held it, while a run that changes the Network Services Filter waits up to 15 seconds for the firewall alone. A run that has waited a minute on a live one asks for another through `soon` and stops, printing `busy`. A lock with no number, an older version's, keeps the 10 seconds. And it adds the drop rule first, so a half-added guard fails closed rather than open. Priorities 90 and 91 are the guard's alone; the stale-rule sweep is confined to 100 and names it in every delete, because the rule at 90 has the same `from <ip> lookup <table>` shape and an unqualified delete removes whichever comes first.

**It runs when something happens, never on a timer.** Protection doesn't depend on it running: a missed event, an empty table or a tunnel that never came back leaves a device blocked, never let out. A run restores service. Who calls it:

| When | Caller | Why there |
| --- | --- | --- |
| During and after every APPLY | `DeviceAssignmentService.apply` | the list it has just written is the list to guard: once straight after it is written, before the firmware installs its own rules, so a moved device is never on its old tunnel's guard or on none (ID-292), and again at the end |
| Before DISABLE or DELETE stops the tunnel | `RouterSlotService._requireGuard` | a reboot clears the rules, and this is when they matter. If the guard then holds fewer devices than are pinned, or couldn't be run, the action stops there with nothing changed, the slot's watchdog included (ID-931) |
| After DELETE moves devices to Internet | `_releasePinnedDevices` | the guard held them while the tunnel stopped; on the internet by design, they must not stay blocked |
| At boot | `S50downloadmaster start` | a reboot clears every rule. The tunnel was already up when stock first called the hook, at 29.6 s of uptime (measured 2026-10-03), so the boot run fills the tables too. The guard writes this hook itself whenever any device is pinned (ID-315) |
| On every `firewall-start` | `S50downloadmaster firewall-start`, which runs `guard.sh soon` in the background and returns at once | stock raises it at boot, on `restart_firewall`, `restart_vpnc_dev_policy`, `stop_vpnc` and `restart_vpnc`, on a WAN reconnect and on `restart_net_and_phy` (measured 2026-08-31 and 2026-10-03): every event known to wipe the rules, empty a table or change what a table copies. An apply in the web interface's VPN Fusion starts with `stop_vpnc` (6.8.9), so a pin changed there is followed, though that hasn't been watched end to end |
| After a watchdog rebuild, once the new tunnel has a handshake | the watchdog script, `guard.sh soon` | the rebuild's `restart_vpnc` empties the table, and this makes sure a run follows it |
| UPDATE WATCHDOG VERSION | `RouterWatchdog.redeployScripts` | installs the current guard and boot hook, the guard first, so the hook never calls a guard older than itself |
| UNINSTALL | `uninstallFromRouter`, first | left behind, the rules would block pinned devices with no app left to explain it |

**`soon` turns a burst of events into one run.** Each request writes its process ID to `/tmp/cfg-pia-wg-guard.next`, waits 10 seconds, and runs only if no newer request came in meanwhile, so a burst costs one run, 10 seconds after its last call. Ten, because the bursts measured on 2026-10-03 had gaps of up to nine seconds inside them: a WAN reconnect called the hook 8 times over 18 s, `restart_net_and_phy` 10 times over 26 s, and `restart_vpnc` three times within 2 s. Runs one to two seconds apart crash `asd` at 9 to 13% a run (ID-361), so the spacing matters twice over. Stock waits for the hook - `app_init_run.sh` runs each init script in the foreground (read from stock's source, 2026-10-03) - so the hook sends the guard to the background with its output closed, and anything slow there would hold up the VPN.

**Every run records itself.** `/tmp/cfg-pia-wg-guard.last` holds one line, replaced each run: the router's time, what asked for the run (`soon`, `clear`, or `run`), and `guarded N of M, servers N, failed N` as that run counted them. A run that fails writes it too. `cat /tmp/cfg-pia-wg-guard.last` answers when the guard last ran and what it held. The router log can't: the guard writes there only when it adds or takes out a rule, so a run that changes nothing leaves no trace in it (ID-823, 2026-12-03, after a last run time was given from the log). `/tmp` is empty after a reboot until the boot run writes it. Merlin's `merlin-guard.sh` writes the same file with the time and its mode alone (`run`, `boot`, `table`, `hold`, `clear` and the rest), since its counts are made inside subshells; its `watch` loop never ends, so `boot`, which starts it, is the run recorded.

**It answers with what it holds, and the callers act on it (ID-931).** A run prints `guarded N of M`, counted from the kernel, and `unheld <name> <address>` for each device it couldn't hold. `ensure()` returns that as a `GuardResult`, on stock and on Merlin. DISABLE and DELETE stop on one that isn't complete, with no way past: trying again runs the guard again. APPLY has written the pins by then, so it ends in an error that names the devices, in both logs. With nothing pinned, a guard that fails stops nothing.

**Cut short, it still blocks (ID-930).** The part of `guard.sh` that checks its own last line also adds rule 91 for every device the whole script would hold, so after a reboot a damaged script leaves them with no internet rather than on the default connection. Measured on stock, 2026-12-19, by `check-claims.sh` GUARD-damaged, with the line taken out as the control. The app replaces the script at its next connection.

**It needs Download Master enabled (ID-934).** At each first connection to a stock router with a pin, a watchdog or a chosen DNS carrier, the app runs `app_get_field.sh downloadmaster Enabled 1` and warns unless the answer is exactly `yes`, on the main menu and in both logs.

**UNINSTALL has its own list of the rules (ID-935).** `kStockGuardRules` and `kMerlinGuardRules` give each priority the scripts use and the whole text of its rule, so UNINSTALL can take them out when a script is missing, and a rule of the user's at the same priority stays. `guard_rules_test.dart` fails when a script uses a priority the list lacks.

**The guard never causes the event it listens to unless something changed.** A firewall restart raises `firewall-start`, which runs the guard, so the guard asks for a firewall restart only when it has changed the Network Services Filter's list (below), and the run that restart raises finds nothing to change. Asking whenever the filter read back short, as builds 488 (2026-10-01) to 490 (2026-10-01) did, would loop. Measured 2026-10-03 (GRD-9): with a pinned device's entries taken out of the list and the firewall, the router's next firewall restart ran the guard, which put them back and asked for one restart of its own, and the calls stopped there, two in all. A wiped rule 90 was back 11 seconds after a firewall restart.

**The hook depends on Download Master staying enabled.** On `start` and `firewall-start`, stock's `app_init_run.sh` runs a package's script only while `app_get_field.sh <package> Enabled` says `yes` (read from stock's source, 2026-10-03; `yes` on the test router). Turned off in the router's USB applications, Download Master silently takes the guard's boot run and every event run with it, as it always took the boot run. The Network Services Filter still holds TCP and UDP. `scripts/check-claims.sh` checks the setting.

What it costs, against a run every minute:

- **About ten seconds without internet after a tunnel restart**, until the coalesced run refills the table. Fails closed. Measured 2026-10-03 (GRD-9): 12 seconds from starting the tunnel to the device's traffic going through it.
- ~~**A WireGuard server peer added after the guard's last run** has no route in the tunnel tables until the next event, so a pinned device's replies to it go into the tunnel, and its remote access fails closed until then.~~ Covered since build 605 (2026-12-03) by the VPN servers' rule at 80 (ID-815, below), which doesn't depend on any table being refilled. Main holds these as one host route per peer.
- **A pin changed in the web interface** takes effect at the router's next event rather than within a minute. An apply there starts with `stop_vpnc`, which raises one, so it should follow within seconds (Andrew's call, 2026-10-03: the README says so).

What it does not cover:

- **Devices that follow the default connection.** By design: pinning is how a device is protected. When the default is itself a tunnel, the devices following it still fall through while it is off, and the alert email says so.
- ~~**Addresses the slot's table routes to the WAN directly**~~ - covered since build 480 (2026-09-30) (ID-347), and by construction since build 491 (2026-10-03): the guard's table holds no route out of the WAN at all. The router's own DNS servers, the PIA endpoint and the ISP's subnet are host and subnet routes via the WAN in the firmware's table for the slot, and `suppress_prefixlength 0` only refused the `/0` default, so the rule 90 of builds 460 (2026-09-24) to 479 (2026-09-30) sent a pinned device to them outside its tunnel even while the tunnel was healthy. Measured as a leak on 2026-09-30, when `ip route get 1.1.1.2 from <pinned device> iif br0` went out the WAN with the tunnel up and stopped.
- **`restart_net_and_phy`** clears policy rules, ours included (measured 2026-09-10), and the guard's run comes 10 seconds after the hook's last call of its burst, about 36 seconds in. Meanwhile the Network Services Filter holds TCP and UDP; pings can get out unless SECURE STARTUP is on (below). `restart_wan_if` does the same: measured 2026-12-19 on stock 3.0.0.4.388, three restarts sampled about every 20 ms, the rules were gone for about 12 seconds and a pinned device's route was the WAN for 1.4 seconds of them, with the filter's two rules there in every sample (ID-936; check-claims `PINNED-*`).
- **IPv6.** Not measured on a router with IPv6 enabled. The guard, like the filter, is IPv4 only.
- ~~**The first seconds after a boot, on stock**~~ - covered since build 488 (2026-10-01) by the Network Services Filter (ID-348), below. A reboot clears the rules, and stock runs no add-on code until `/opt` mounts, which is after the WAN is up. Until the boot hook puts the guard back, the firmware's rule 100 sends a pinned device to its slot's table, and with the tunnel not yet up that table's copied default sends it out of the WAN. Watched from a pinned device on 2026-09-30 (`scripts/check-reboot.sh`, probing by IP address; that night's version probed once a second while answers came, but only every 2 to 3 seconds while blocked, so a leak shorter than that could fall between probes. It now probes once a second throughout): 4 of 6 boots leaked, for 3 to 6 seconds each (the sixth on 2026-10-01, probed once a second throughout), about a minute after the reboot was sent. The guard is back within about a second of stock's first call to the hook, so no speed-up in the guard closes this. What does, measured the same night: listing the device in stock's Network Services Filter (`fw_lw_enable_x=1`, `filter_lwlist`), which the firmware applies itself before the WAN is up, as `-A FORWARD -s <ip> -i br0 -o eth0 -j DROP`: WAN only, so the tunnel still carries the device. With it on, 0 of 4 boots leaked; and with the guard's rules removed and the tunnel stopped by hand, so the kernel routed the device to the WAN, 18 probes left by the WAN without the filter and none with it.
- ~~**A WAN route the firmware adds between guard runs**~~ - covered since build 488 (2026-10-01) by the Network Services Filter (ID-348), below, and since build 491 (2026-10-03) there is nothing to go stale: the guard's table copies no WAN route, so a new DNS server, ISP subnet or PIA server changes nothing in it. Measured 2026-10-01, under the rules 88 and 89 of builds 480 (2026-09-30) to 490 (2026-10-01), which named the addresses the slot's table sent out the WAN when the guard last ran: after the router's DNS servers were changed, the firmware put a WAN route for the new server into the table within 6 seconds, and a pinned device's route to it went out of the WAN until the guard's cron run 48 seconds later.
- **Pings, after a boot and after `restart_net_and_phy`, unless the user blocks them.** The Network Services Filter can hold ICMP only for the whole LAN (`filter_lw_icmp_x` builds one `-i br0 -o <WAN> -p icmp --icmp-type N -j DROP` for every device), so it isn't part of pinning: it's **SECURE STARTUP** in SETTINGS, off by default (ID-356; until build 490 (2026-10-01) a switch in DEVICES). A ping already running when it goes on carries on: the rule sits after the firewall's `RELATED,ESTABLISHED` accept, and Windows `ping -t` keeps one conntrack entry alive by reusing its ID, so only a ping started after that entry's 30-second timeout meets the DROP (measured 2026-10-01).

**The router's own VPN servers' clients: rule 80 (ID-815, build 605 (2026-12-03)).** Stock fills a tunnel's table with a copy of main when the tunnel starts, so a VPN server's client routes (`10.6.0.2 dev wgs1`) are in it only if the server was already up. Measured on stock 3.0.0.4.388_24386, 2026-12-03, with wgc5 the default connection: at boot wgc5 started first (interface 38, `wgs1` 39) and table 5 had no client routes; restarting wgc5 with the server up put all three peers' routes into it; `service restart_wgs` took them out of table 5 again and only main got them back. So whenever a tunnel is the default connection (`10000: iif br0 lookup <table>`), the LAN's replies to a phone on the router's WireGuard server went into the tunnel, and the phone reached the router and nothing behind it. The guard's own tables lose them the same way until its next run, and `restart_wgs` raises no `firewall-start`.

The guard now holds one rule per server's client range, ahead of every tunnel rule:

```text
80: from all to <range> lookup main suppress_prefixlength 0
```

- **Only a client route is used.** `suppress_prefixlength 0` ignores main's default, so an address in the range with no route in main falls through to the rules below it, the tunnel or the guard's refusal, and never leaves by the WAN. Measured the same day: the phone's address went by `wgs1` with table 5 still short of it, an unused address in the range went by `wgc5`, and through a further `restart_wgs` the rule stayed and every once-a-second sample said `wgs1`.
- **Ranges come from the server settings, not from live routes**, so a client that connects later, a PPTP client's `ppp` interface included, is covered. WireGuard: `wgsN_addr` and `wgsN_cM_addr`. OpenVPN: `vpn_server_sn` and `vpn_server_nm`, and the same per unit. PPTP: the first address of `pptpd_clients`. IPSec: index 14 of `ipsec_profile_1` and `_2`, three octets, read from stock's own IPSec page (`Advanced_VPN_IPSec.asp`, 388_24386). Each is widened to its /24, so a client added later in the same range is covered; a wider range is kept as configured, and anything wider than /8 is ignored. A configured server that is off costs a rule that matches nothing.
- **A range that overlaps a route main sends out of the WAN is left out**, since the rule would send that traffic out of the WAN; the app log says which and asks for a range of its own.
- **Rules aren't tied to an interface**, so a server restart leaves them in place; a reboot clears them, so the guard keeps the boot hook while a range is held and the default connection is a tunnel, with nothing pinned.
- **IPSec is probably not affected**, since strongSwan's policies route by themselves; the rule is harmless there. Inferred, not measured. **IPv6 isn't covered.**
- **Merlin needs none of this**: it adds `90: to 10.6.0.N lookup main` for each of its WireGuard server's peers as the server starts (measured 2026-11-14), ahead of the app's Merlin rules at 9990 and up.

`check-claims.sh` SRV-1 asks the kernel where a LAN device's reply to each client route goes; SRV-broken takes the rule out and empties the default connection's table of the client routes, and must see the replies go elsewhere, asked for an address assigned to nothing, since an assigned device goes by the guard's own table (ID-1336); SRV-back expects a guard run to put it right.

**The second layer: the router's Network Services Filter (ID-348, build 488 (2026-10-01)).** Rules live in the kernel, so two windows are gaps no rule can close: stock runs no add-on code until after the WAN is up, and `restart_net_and_phy` clears the rules until the guard's next run. The Network Services Filter is the firmware's own: kept in NVRAM, applied by the firewall at boot before the WAN is up, and rebuilt by the firmware itself on every firewall restart, `restart_vpnc` included (measured: a rule added to the firewall by hand is gone after one; these aren't). The guard lists each pinned device there, the orphans included, as `<ip>>>>>TCP` and `<ip>>>>>UDP`, which the firmware builds as

```text
-A FORWARD -s <ip>/32 -i br0 -o eth0 -p tcp -j DROP
-A FORWARD -s <ip>/32 -i br0 -o eth0 -p udp -j DROP
```

Out of the WAN only, so the tunnel still carries the device. The rules: the app changes only its own entries, remembered as `ip/PROTO` in `cfg_pia_wg_lwlist`. One exception, since ID-377: an entry that record doesn't list, but in exactly the form the app writes, for a device in DEVICES' list (`vpnc_dev_policy_list`, pinned or not), is claimed as the app's in any run that pins something, and named in the router log and the app log. A settings restore or a reset can empty the record and leave the entries, measured on stock on 2026-10-12. They then read as the user's, so the filter was refused for all twelve pinned devices and stayed refused. By the next day one of those devices had been set to Internet and kept its entries, since nothing recorded them as the app's to take out. Claimed, an entry for a pinned device does exactly what the app's own would; one for a device that isn't pinned is taken out, as it would have been at the unpin. The cost, accepted by Andrew on 2026-10-13: an entry made by hand in exactly that form, for a device in DEVICES, is treated the same way. He confirmed the router's web page accepts one with no port or destination, so it can happen, and README 5.4.1 tells a reader to give a hand-made entry a port or a destination to keep it theirs. Nothing is claimed in a run refused for any other reason, in a run that pins nothing, or by UNINSTALL's clean-up. The app turns the filter on only when it's off and holds nothing but the app's entries (`cfg_pia_wg_lw_on` remembers that it did), and off again only if it did and the list is empty; it refuses, and says why in the app log, when the filter is an allow list (`filter_lw_default_x=DROP`, where listing a device would let it out), when it's off with the user's own entries in it, or when the firewall is off; and it warns when the filter has a timetable. A change is committed to NVRAM, so it survives a reboot, and is applied by asking for one firewall restart, and only then (ID-364). The result is read back from `iptables -S FORWARD`, not the settings, and the guard prints `filter held N of M`; a restart the service queue dropped shows as missing rules until the router's next firewall restart builds them from NVRAM. A run with nothing to change reads the chain once (ID-362). UNINSTALL takes the app's entries out and puts the filter and its ICMP setting back as the app found them, running the same shell function directly in case `guard.sh` is gone.

Measured on stock, 2026-09-30 and 2026-10-01: with the guard's rules removed and the tunnel stopped by hand, so the kernel routed the device to the WAN, 18 probes left by the WAN without the filter and none with it, by hand and again with the app's own entries. After the router's DNS servers changed, the kernel routed a pinned device to the new server via the WAN for 14 seconds, and every probe to it in that time was blocked. Three reboots in a row, a probe a second: nothing out of the WAN. 80 entries built 80 rules; 17 devices need 34.

Before the guard this section said the fail-closed arrangement was to point the default connection at the same tunnel the devices were pinned to. DEF-7 (2026-09-21) measured that arrangement failing open on DISABLE, and it no longer matters: the guard gives the same result whatever the default is.

#### 6.8.11. <a name='stock-leaves-the-old-routing-rule-behind-measure'></a>Stock leaves the old routing rule behind - MEASURED 2026-09-10

**Writing the assignment is not applying it.** An assignment becomes a policy routing rule, `from <device IP> lookup <index 6>`, and the routing table number is the profile's index 6. Moving a device writes the new rule but **never removes the old one**, and both sit at **priority 100**:

```text
100:    from 192.168.1.51 lookup 9      <- wgc1, stale
100:    from 192.168.1.51 lookup 5      <- wgc5, the assignment just made
```

At equal priority the kernel evaluates in insertion order, so the older rule matches first and the new one is never reached. The result is a device whose traffic keeps leaving through the tunnel it was moved off, while `vpnc_dev_policy_list`, the web interface and this app all correctly say otherwise. Nothing in the visible state is wrong; the assignment simply has no effect.

Confirm which tunnel a table belongs to by reading it - `0.0.0.0/1 dev wgcN` names the interface:

```sh
ip rule show | grep <device IP>
ip route show table <n>
```

Measured on hardware: **no service call clears the stale rule.** `restart_dnsmasq`, `restart_vpnc_dev_policy`, `restart_vpnrouting0`, `service "restart wgc5"`, and a full `stop_vpnc` / `restart_vpnc` cycle with `vpnc_unit` set to the target row all leave it in place. Only `restart_net_and_phy` clears it, by tearing down the whole rule set and rebuilding it - and that bounces every switch port and re-leases the WAN, dropping every wireless client on the network.

**So the app deletes the rule itself**, after `restart_vpnc_dev_policy`, for each device whose assignment changed:

```sh
ip rule del from <device IP> lookup <old index 6>
```

Three points of care, all covered by `staleRuleTables` in `lib/device_assignment.dart`:

- **Unassigning needs it too.** Sending a device back to the default connection leaves its rule behind exactly the same way, so the device stays on the old tunnel. Every per-device rule for that address goes.
- **A duplicate of the CORRECT rule is also stale.** Repeated applies can add the same rule more than once; one copy is kept and the rest deleted.
- **The default-connection rules must never be touched.** Those are `from all iif br0 lookup <index 6>` and its br1 twin, at priority 10000, and they are what sends unassigned devices to the default (see "Changing the default connection"). They do not name a device address, so a per-device sweep must match on the address rather than on the table number.

---

> [!IMPORTANT]
> **The table is not always a number.** A device pinned to the plain internet - `vpnc_dev_policy_list` index 6 of `0` - gets `from <ip> lookup main`, not a numeric table. Measured 2026-09-11: a device moved to Internet and then to wgc5 held both rules, with `main` listed first and winning.
>
> ```text
> 100:    from 192.168.1.51 lookup main  <- Internet, stale, matched first 100:    from 192.168.1.51 lookup 5     <- wgc5, correct, never reached
> ```
>
> So a device that had ever been pinned to Internet stayed on the WAN through every later reassignment until the router was rebooted. Any sweep of these rules has to match the table by NAME rather than by number. The `from` address is what keeps that safe: the global `32766: from all lookup main` and the priority-10000 `from all iif br0` rules name `all`, never a device, so a per-device sweep can never reach them.

> [!IMPORTANT]
> **`vpnc_default_wan` is a key, not a policy record, so nothing that rewrites the policy list touches it.** Deleting the profile the default connection names leaves the key pointing at an index no record carries. Measured 2026-09-11: every device following the default then reported as `profile 9`, and unassigned traffic was being aimed at a profile that no longer existed.
>
> `restart_default_wan` resets the key to `0` as it runs, so returning the default to the plain internet needs no write at all - the teardown half of the sequence is the whole of it. The app does this as part of DELETE, and moves the devices that were pinned to that profile onto the internet rather than onto the default, which is what the web interface does. Sending an explicitly pinned device to the default would put it on whatever tunnel the default happens to name, which nobody chose.
>
> And nothing is started after it. Until build 463 (2026-09-24) DELETE followed the teardown with `restart_vpnc`, which starts whatever `vpnc_unit` names: the row of the slot being deleted. It restarted the tunnel DELETE had just stopped, and left it running with no profile (ID-209, the same fault as ID-172).

#### 6.8.12. <a name='every-routing-rule-the-app-touches'></a>Every routing rule the app touches

The app's only routes are in its own tables, 201 to 205, one for each tunnel with a pinned device (6.8.10), and it adds no firewall rules of its own: the Network Services Filter's are the firmware's, built from NVRAM. What it touches is `ip rule`, the list the kernel reads top down, lowest priority number first, to decide which routing table a packet uses. This is the whole list, read from `ip rule show` on the maintainer's stock router, with what the app does to each and the hardware test behind it. README 5.4 links here.

| Priority | Rule | Made by | What the app does | Why |
| --- | --- | --- | --- | --- |
| 0 | `from all lookup local` | kernel | never touches | the router's own addresses |
| 88, 89 | `from <ip> to <X> lookup <200 + slot>`, `from <ip> to <X> blackhole` | the app's fail-closed guard, builds 480 (2026-09-30) to 490 (2026-10-01) | adds none; removes any it finds | they named each address the firmware's table sent to the WAN (ID-347); the guard's own table holds none, so they aren't needed (ID-364, 6.8.10) |
| 90 | `from <ip> lookup <200 + slot>` | the app's fail-closed guard | adds one per pinned device; removes it when the device is unpinned, moved or its slot deleted; replaces one into any other table, as builds 460 (2026-09-24) to 490 (2026-10-01) made; UNINSTALL removes all | a pinned device uses the guard's own table for its tunnel, which holds the tunnel's default and the router's local routes and no route out of the WAN (6.8.10) |
| 91 | `from <ip> blackhole` | the app's fail-closed guard | the same as 90, added first; alone for a device pinned to a profile that no longer exists | whatever the table can't route is dropped, so a pinned device fails closed |
| 100 | `from <ip> lookup <table>`, or `lookup main` when pinned to Internet | the firmware, on `restart_vpnc_dev_policy` | never adds; deletes stale copies after every APPLY and after DELETE moves devices to Internet, naming priority 100 in every delete | the firmware never removes an old rule and re-adds one per record on every call, so without the sweep a moved device keeps using the tunnel it left (6.8.11) |
| 1000 | `to <dns> iif lo lookup <table>` | the watchdog's DNS probe | adds one for the length of one lookup and removes it, one probe at a time across all slots; each run first sweeps its own slot's, left by a run that was killed | aims the probe through the tunnel it is testing (ID-078); one at a time, because two probes in the same second shared a route and one asked through the other's tunnel (ID-193) |
| 1002 | `to <address> iif lo lookup <10 - slot>` | the app's ENABLE check on stock (`router_slot_service.dart`, ID-396) | adds one for the length of one ping and removes it | aims the ping through the tunnel being enabled, so the check tests that tunnel and not the WAN |
| 1003 | `to <address> iif lo lookup <10 - slot>` | NETWORK's lookup on stock (`kTunnelLookupPriority`, `network_lookup.dart`) | adds one for the length of one lookup and removes it, read back with `ip route get` first | asks PIA for the tunnel's public address through that tunnel |
| 1010, 1011 | `from all to <dns> iif lo lookup <wgcN, 201 or the guard's 201 to 205, or main>`, then `from all to <dns> iif lo prohibit` | the app's guard, Merlin's `merlin-guard.sh` (ID-594; table 201 holds only the active WAN's default route) and stock's `guard.sh` (ID-753; the chosen tunnel's guard table, 201 to 205, or `main` for the internet connection), for the user's choice of what carries the router's own lookups | adds the pair for each of the router's own DNS addresses while a choice is made, and rebuilds table 201 as the WAN's gateway changes; removes them when the choice is the firmware's, and at UNINSTALL | the choice is in `/jffs/cfg-pia-wg/dns-carrier`; with the chosen tunnel down its table has no route, so the `prohibit` refuses the lookup and it does not fall to the firmware's rules below or to the main table (measured 2026-11-29, `.claude/testing/measurements/2026-11-29_dns-and-reboot/2026-11-29_carrier-live-test.txt`: "Network is unreachable", and answered again when the tunnel was up). A new choice restarts stubby on Merlin, whose old connections took the other route. On stock the addresses are the DNS Server setting (the router's own programs ask it as ordinary DNS, `/etc/resolv.conf` lists it first and stubby last), a tunnel carries nothing until `ntp_ready` is 1 (the Merlin deadlock of ID-769), and the guard keeps the carrier's table and the pair on each of its runs (boot hook, firewall-start); measured 2026-11-29 on 3.0.0.4.388_24386: with the pair made by hand and then by the guard, `ip route get` said the tunnel's device, a lookup was answered through it, with it stopped the route was "Network is unreachable" and the lookup refused, and after a reboot with wgc1 chosen the clock came at 31 s, the rules and the route in the same sample and both tunnels by 51 s (`.claude/testing/measurements/2026-11-29_dns-and-reboot/2026-11-29_stock-reboot-carrier-wgc1-timeline.txt`) |
| 1016-1029 | `from all to <dns> iif lo lookup <table>` | the firmware, per DNS address of each running slot | never touches | the router's own lookups ([ROUTER-DNS.md](ROUTER-DNS.md#the-router-rules)) |
| 10000 | `from all iif br0 lookup <table>`, and `br1` | the firmware, when the default connection is a tunnel | never edits; replaced only through the default-connection sequence (6.8.8) | where unassigned devices go |
| 32766, 32767 | `from all lookup main`, `lookup default` | kernel | never touches | the router's fallback |

Two safety rules hold the list together. Every per-device rule names a device address, never `all`, so no sweep of per-device rules can reach the default connection or the router's own. And the app's two priorities, 90 and 91, are used by nothing else, while the sweep of the firmware's rules is confined to 100: the guard's rule at 90 has the same `from <ip> lookup <table>` shape, and an unqualified `ip rule del` removes whichever matching rule comes first.

The hardware tests behind the table, all on stock with devices moved between wgc1 (table 9) and wgc5 (table 5):

| Date | Test | What it showed |
| --- | --- | --- |
| 2026-09-08 | the device-assignment runsheet, eleven probes | a policy record becomes a rule at 100; the default connection is the pair at 10000, installed only by `restart_vpnc` at the end of an exact sequence; a stopped tunnel's rule goes with it |
| 2026-09-10 | a device moved from wgc1 to wgc5 | the old rule stays beside the new one at 100 and wins on insertion order, while every list says wgc5; no service call clears it, only `restart_net_and_phy` |
| 2026-09-11 | a device moved from Internet to wgc5 | the `lookup main` rule left behind wins the same way, so the sweep matches the table by name, not number |
| 2026-09-19 | runsheet AN-2026-09-19_001 | on stock, the firmware's rules at 1016-1029 aim the router's lookups by the highest-numbered slot sharing an address, so the probe needs its own rule at 1000 (Merlin has no such rules; see 6.10) |
| 2026-09-21 | DEV-17 and two `ip rule show` dumps around a reboot | four copies of one device's rule after a morning of applies, one after the reboot: `restart_vpnc_dev_policy` re-adds a rule for every record each time, so the sweep covers the whole list (ID-183) |
| 2026-09-24 | runsheets FC, FG and FR | a rebuild and a DISABLE let a pinned device out; a route in the slot's table and anything in the firewall are wiped by the firmware; rules at 90 and 91 survive both and block every reply (6.8.10, ID-213) |
| 2026-10-03 | the four measurements for ID-364, in `.claude/plans/plan_kill-switch-redesign.md` | which events call the boot hook with `firewall-start`; a stopped tunnel's route leaves the guard's table by itself within 0.26 s, so the device is refused with nothing running, and without rule 91 it goes out the WAN; the table's routing for the internet, the WAN gateway, the router's DNS servers and the LAN; at boot the tunnel is up before the hook's first call |

### 6.9. <a name='time-scheduling-disabling-a-device'></a>Time Scheduling (`MULTIFILTER_*`) - disabling a device

**DEVICES disables a device's internet with the router's own Parental Controls, not a rule of its own** (ID-261, Andrew's decision), so a disabled device shows in the web interface and can be enabled there too. It is Parental Controls, Time Scheduling, with a client's pull-down set to **block**. Measured 2026-09-28 over four runs (`.claude/testing/runsheets/2026-09-28_devices-rename-block.md` and its `.bak-run1`, `.bak-run2`).

Five keys, four of them parallel lists with one entry per device in the order the devices were added, separated by `>`:

| Key | Holds | Measured |
| --- | --- | --- |
| `MULTIFILTER_ALL` | **Enable Time Scheduling**, the one switch for every entry: `1` on, `0` off. Off, nothing is blocked whatever the entries say | turning it on alone wrote only this key and called `restart_firewall` |
| `MULTIFILTER_MAC` | each device's MAC | `AA:..>BB:..` with two devices |
| `MULTIFILTER_DEVICENAME` | each device's name, as typed | `Tablet>Console` |
| `MULTIFILTER_ENABLE` | each device's pull-down: `0` disable, `1` time, `2` block | `2>0` for block, then disable |
| `MULTIFILTER_MACFILTER_DAYTIME_V2` | each device's schedule, `>` between devices, `<` within one | a new entry gets `W03E21000700<W04122000800` |

`MULTIFILTER_BLOCK_ALL` is **Enable block all devices**, and blocks every device on the network, not only the listed ones. The app never touches it.

What `restart_firewall` does with a device at block, for its MAC:

```text
-A FORWARD -i br0 -m mac --mac-source <mac> -j PControls
-A PControls -i br0 -m mac --mac-source <mac> -j DROP
-A WGNPControls -i br1 -m mac --mac-source <mac> -j DROP
```

So the device loses the internet and every tunnel, and keeps its LAN: a blocked tablet could not load a web page and could still open the NAS. An SSH session on another device was not disturbed by the restart. An entry at `0` gets no rule. No `ip rule` changes, so a disabled device pinned to a tunnel keeps its pin and its fail-closed guard (rules 90, 91 and 100 were all in place throughout). A block survives a reboot: the three rules were back afterwards. Undoing it in the web interface put every key and rule back.

What the app does (`applyBlocks`, `lib/device_assignment.dart`; `DeviceAssignmentService.apply`):

- **Disabling** sets a device's existing entry to block, keeping its schedule, or adds an entry at the end with the web interface's default schedule. Every other entry is left as it was.
- **Enabling again** removes an entry whose schedule is that default - one the app, or a plain block in the web interface, put there - and sets any other back to `0`, so a schedule someone set up by hand is kept.
- **The switch.** Time Scheduling goes on when anything is disabled and off when no entry is left. Turning it on also brings any schedules that were set up and left off into force, so when there are some, APPLY names them and asks first (Andrew's decision). `schedulesSwitchedOn` finds them.
- **Writing:** the five keys, `nvram commit`, then `restart_firewall` through the service queue. The same stale-write check as the other lists: the five keys are re-read before anything is written, and a change made elsewhere since the read refuses the apply.
- **The VPN assignment is kept** while a device is disabled (Andrew's decision); choosing a connection again enables it.
- **A random MAC escapes it**, as it escapes a pin, and APPLY says so for a device whose address looks randomised.

### 6.10. <a name='device-assignment-on-merlin'></a>Device assignment on Merlin (VPN Director)

On Merlin there's no VPN Fusion list to write. A device is sent to a tunnel by a VPN Director rule, and the default connection is a rule for the whole network. DEVICES reads those rules into the same state it builds on stock, so the screen is the same on both, and writes its changes back to them (ID-557). Everything here was measured on 3004.388.13_0 between 2026-11-12 and 2026-11-14, and checked against Merlin's source at that tag (`release/src/router/libovpn/amvpn_routing.c`, `release/src/router/rc/wireguard.c`).

**Where the rules are.** `/jffs/openvpn/vpndirector_rulelist`, one file, records each begun by `<`, fields `enable>description>local IP>remote IP>interface`, interface `WGC1` to `WGC5`, `OVPN1` to `OVPN5` or `WAN`. No trailing newline: the web page writes none, and one would end up in the last rule's interface name. The page refuses `<`, `>`, `'` and `%` in a description and stops at 32 characters; DEVICES does the same.

**How DEVICES reads them.** A rule for one address with no remote address is a device's: to a slot, a pin to that slot's profile; to `WAN`, a pin to the internet; switched off, the device follows the default. The enabled rule for the LAN's network (`lan_ipaddr` and `lan_netmask`) is the default connection; with none, the default is the internet. A range, a remote address or OpenVPN is the user's own, and passes through untouched. Profiles are built from `wgcN_desc` and `wgcN_enable`, with stock's index of `10 - slot`, so a device's index means the same on both firmwares.

**How DEVICES writes them.** A device's own rule is switched, keeping its description; a new one is named for the device. The file is written beside the live one with `printf`, renamed over it and read back, then `service restart_vpnrouting0` applies it, within seconds and without restarting a tunnel. The edit alone does nothing; the call is what applies it. Merlin renumbers on each apply, a rule's number following its place among its slot's records, so DEVICES finds rules by what they say, never by number.

**A lower slot always wins.** VPN Director numbers its rules in fixed ranges: WAN 10010 up, then each slot in a block of 200, wgc1 11210 up to wgc5 12010 up. The kernel takes the lowest number first, so any rule for a lower slot beats any rule for a higher one, a whole-network rule included. A device pinned to a slot above the default's would be ignored without a word, so DEVICES refuses it before writing anything, and refuses a default change that would leave an existing pin above it. README 5.2.1's advice, the main VPN and default on wgc5, means the refusal never comes up.

**Merlin's own kill switch, and where it stops.** With a slot's kill switch on, Merlin adds `prohibit` for each of its devices at 12214 + slot, from early in boot. It holds a device while the tunnel is down, rebuilding or the router is restarting: `check-reboot.sh` saw a routed device leak for 8 seconds at a reboot with it off, and three reboots with none with it on (2026-11-14). It doesn't hold in two cases:

- **The slot switched off.** `wgcN_enable=0` takes the kill switch away with the slot, by design in `amvpn_set_killswitch_rules()`, so the device's `lookup` falls through to the next rule: the WAN, or another slot's whole-network rule (ID-567).
- **A whole-network rule on a higher slot.** That rule, at 12011 for wgc5, comes before wgc1's kill switch at 12215, so with wgc1 stopped its devices go out through wgc5 (`check-claims.sh` KS-wgc1-stopped, 2026-11-14).

**The app's guard closes both, and three more gaps.** `merlin-guard.sh` (`lib/merlin_guard.dart`) reads the rules file and:

- gives each device sent to a tunnel a `prohibit` at the top of its slot's range, 11010 + 200 x slot + 199 (11409 for wgc1), after every Merlin rule for that slot and before every rule for any other. Merlin deletes only its own `lookup` rules there and its kill-switch numbers, so the rule stays through DISABLE and a tunnel's restart. At 12300, behind the whole-network rule, it didn't hold; at 11409 it did (2026-11-14);
- exempts the router's own address from a whole-network rule, `9990: from <router's LAN address> lookup main`. Without it, that rule's kill switch cuts the router off from its own LAN while the tunnel is down, about two minutes at every boot and at each rebuild: no DNS from dnsmasq, no web page, no SSH, no app (measured 2026-11-14);
- tidies each tunnel's table as Merlin starts it. Merlin copies the main table into a slot's table at its start, so the table gains the router's DNS servers by the WAN and another slot's DNS server routes. A routed device then reached Cloudflare's 1.1.1.2 from the home address (ID-574), and with two slots on Quad9, one slot's devices looked names up through the other (2026-11-13: the routes and the connection table agreed). Every route not through the tunnel, the LAN or the WireGuard server goes, except to the tunnel's endpoint. The same copy is what left the watchdog's name check without a route (ID-572).

It runs after every DEVICES APPLY, before every DISABLE, with a watchdog deploy, at boot from Merlin's `services-start` (before the WAN is up), and as each tunnel starts from `wgclient-start`, with the slot as its argument.

**The WAN coming up clears every rule.** `add_multi_routes()` (rc/wan.c) runs `ip rule flush` each time the WAN comes up, and Merlin then puts back only its own: its kill switch at once, its WireGuard server's rules as the server restarts, VPN Director's as each tunnel starts. At boot that is after `services-start`, so the guard's rules were there 21 s after boot and gone at 31 s, and with nothing to put them back, gone after both tunnels started too (2026-11-14, `check-claims.sh` KS-wgc1-stopped and KS-wgc1-disabled failing after the reboot). Every hook Merlin offers before the flush is useless here: `wan-event connected` and `firewall-start` both run before it in `wan_up()`. So `wgclient-start` runs the whole guard, not just the tidy, which covers a WAN reconnect while the router is up; and at boot, where the tunnels can wait minutes for NTP, `services-start` leaves a watch running that puts the rules back whenever it finds them missing, until two minutes after the clock is set or half an hour. Both say what they did in the syslog, as `merlin-guard:` (ID-582). UNINSTALL takes its rules out, and its lines out of both hooks. `check-claims.sh` checks it: KS-wgcN-disabled, KS-wgcN-stopped, MRL-addrs-wgcN and MRL-dns-wgcN all failed on 388.13_0 before the guard and passed after one APPLY (2026-11-14).

**DNS.** Each slot has a `DNSVPN<unit>` chain in the nat table, units 6 to 10 for wgc1 to wgc5, rewriting a routed device's lookups to the slot's DNS servers, and a `RETURN` for a device with a WAN rule. The chains are put back in slot order on every slot start, lowest first, so a device in two slots' rules is rewritten by the lower slot's, the slot that routes it. The router's own route to a slot's DNS servers belongs to the first slot to start, which is wgc1 after a boot but can change at any restart. It is one route in the main table, not a rule (stock's are `iif lo` rules at 1016 to 1029, and the highest-numbered slot sharing an address wins there).

Measured on 388.13_0 on 2026-11-20, one run each, the router having wgc1 (Quad9) and wgc5 (the default connection, Cloudflare) with DoT and DNS Director on, and two test slots made for the purpose, wgc2 and wgc3, sharing wgc1's DNS addresses with an unreachable endpoint (all keys unset and the router put back afterwards, nothing committed to flash):

- **The default connection's DNS.** A whole-network rule in `DNSVPN10` rewrote every lookup from the LAN not matched earlier to wgc5's first DNS server, and the rule's counter rose 12 packets in 30 seconds while DNS Director's `DNSFILTER` rule stayed at 0. The connection table showed a device's lookup, addressed to the router, answered by that server to wgc5's tunnel address, and a routed lookup from an unpinned address to that server went out through wgc5. So with a tunnel as the default, devices that aren't pinned use the default slot's DNS servers through that tunnel, not the router's DoT Server List, unlike stock (ROUTER-DNS.md section 2). With the internet as the default, the paragraph's "none has plain DNS forced to the router" was measured again the same day, once: the default's rule was switched off in `vpndirector_rulelist` and applied as the app does (`restart_vpnrouting0`, then the guard). The whole-network rule left `ip rule` and `DNSVPN10` kept only the pinned device's rewrite, and a new UDP lookup from an unpinned device was answered by the router itself. The LAN was quiet, so `DNSFILTER`'s counter rose only 2 packets in 25 seconds, and flows already in the connection table kept the old tunnel rewrite until they expired. Everything was put back (the rule file byte for byte, `ip rule` identical to the baseline). A simulated route for an unpinned device to a slot's DNS address still went through that slot's tunnel with the default off, because the main table's route to the address isn't conditional on the default.
- **The router's own programs.** `/etc/resolv.conf` is a link into `/rom` that names `127.0.0.1`, so they ask dnsmasq, which forwards to stubby and so to the DoT Server List; stubby's connections to it were in wgc5's tunnel, as the DoT list was also wgc5's DNS. `/tmp/resolv.conf` holds the DNS Server setting, and nothing reads it. Stock links `/etc/resolv.conf` to the file the DNS Server setting writes.
- **The hold on the router's own DNS addresses (ID-636, ID-652, ID-653), measured 2026-11-22.** With the slot that holds a shared address stopped and no rule, 465 connections to each address left by the WAN in 30 s; the leak path is the route Merlin adds at WAN-up for the router's DNS addresses (`rc/wan.c`, "add wan dns route via wan interface"), which stays when the slot's own route goes with its interface (`stop_wgc` runs `wgclient-stop` before it deletes the interface). The guard (`merlin-guard.sh`, mode `hold`) puts `iptables -t raw -I OUTPUT -d <addr> ! -o wgc+ -j DROP` for each address both the router and a slot with a server list: the DoT list while DNS-over-TLS is on, `wan0_dns` while it is off (the other carried nothing, measured with the two set to different addresses). The raw table because the filter table's rule is absent for 0.35 to 0.6 s at every firewall rebuild (8 to 31 connections out per rebuild with the slot stopped) and a blackhole route is beaten by the WAN route Merlin re-adds at the same metric; the raw rule survived `restart_firewall` and `restart_wan_if` with none. Armed only once `ntp_ready` is 1: time sync resolves its server through the router's resolver (`rc/ntp.c`, `nslookup`) and `start_wgcall` waits for the clock (`_wait_time_sync`), so held from boot the clock took 274 s against 105 s with one of two addresses held, and never with both. A real boot with the guard's own code armed it as the clock was set, the tunnels were up at about 177 s, and 298 and 293 packets were refused in between. The takeover is one `ip rule to <addr> iif lo lookup wgcN` per running sharing slot at 1050 minus N, because Merlin's `ip route add` for a slot's DNS address fails once a route exists, so only the first slot to start has one; a stopped slot's table is flushed and the lookup falls to the next rule. A rebuild without a DoH server looks names up through the router's resolver, so the watchdog calls `merlin-guard.sh lift N` and `restore` (a lift expires after ten minutes, counted from the time since the router started, so setting its clock can't stretch it). Hooks: `wgclient-start` (`table N`), `services-start` (`boot`, which watches for the clock) and `service-event-end` for `restart wan_if`, `wan_dns`, `stubby`, `dnsmasq` and `dnspriv`, which the web page's DNS Apply runs. One router, one WAN, 388.13_0; other versions and dual WAN were not measured.
- **Sharing.** Started in the order wgc1 (at boot), wgc2, wgc3, all three using 9.9.9.9 and 149.112.112.112: the one route in the main table stayed on wgc1, the later slots adding none.
- **A stopped slot.** With wgc1 stopped, wgc2 and wgc3 still running: no route to either address in the main table, and the router's route to 9.9.9.9 went out through the WAN. Restarting wgc3 gave it the route; restarting wgc2 afterwards changed nothing, and nor did starting wgc1 last. With wgc3 stopped, restarting wgc2 gave it the route. So a vacated route goes to the next sharing slot to start, whatever its number, and a running slot never takes one over.
- **DNS-over-TLS off.** Two command-line attempts were not measurements. Setting `dnspriv_enable=0` and running `service restart_dnspriv` and `restart_dnsmasq` stopped stubby but left `/tmp/resolv.dnsmasq` at `server=127.0.1.1`, so the router's own lookups failed until DoT was switched back on. Setting it and running `service restart_wan_if 0` without quoting the argument did nothing (`service` takes one quoted argument). With `service "restart_wan_if 0"`, which restarts the WAN: stubby stopped, `/tmp/resolv.dnsmasq` became the DNS Server setting (`server=<addr>` for each), `/etc/resolv.conf` stayed `127.0.0.1`, and the router's own lookups were ordinary UDP port 53 to those addresses, from wgc5's tunnel address because the DNS Server setting and wgc5's DNS were the same addresses and the router's route to them is wgc5's. Unpinned devices' rewrite (`DNSVPN10`) kept counting (1 to 8 packets in 20 seconds). After the WAN came back, `ip rule` matched the baseline without the guard being run. Restored the same way with DoT on: stubby running, `/tmp/resolv.dnsmasq` back to `server=127.0.1.1`, both tunnels handshaking. I didn't time the outage.
- **A slot with no handshake** (the test slots' endpoint answers nothing) held the route: the router's route to 9.9.9.9 pointed into a tunnel that answers nothing. No lookup was sent through it.
- **The leak, by packet (same day, wgc1 stopped and started again, nothing else running on 9.9.9.9).** One lookup sent from the router to 9.9.9.9 with wgc1 up showed in the connection table with the tunnel's address as its source. With wgc1 stopped, the router's route to 9.9.9.9 was `via` the WAN gateway and the same lookup showed the WAN address as its source, with the answer coming back to it: sent from the home address and answered. Everything was put back: `ip rule` identical to the baseline, and `iptables -t nat -S` identical apart from the order of the wgc1 and wgc5 `MASQUERADE` rules in `POSTROUTING`, which swapped because wgc1 started after wgc5 (two independent rules on different interfaces; the order comes back on the next start of either).
- **DNS Director.** With it switched off (`dnsfilter_enable_x=0`, `service restart_dnsfilter`) and the default on wgc5, `DNSVPN10`'s whole-LAN rewrite stayed, and new lookups from two unpinned devices were answered by wgc5's DNS server, the whole-LAN rule's counter rising 10 packets in 30 seconds. With the default on the internet and DNS Director on, new lookups from unpinned devices were answered by the router (the catch-all `DNSFILTER` rule, a few packets in 30 seconds); with DNS Director off as well, `DNSFILTER` had no rule and an unpinned device's lookups, addressed to the router, were answered by the router. A flow already in the connection table kept its old rewrite while it was refreshed (conntrack keeps a flow's NAT), which showed in one long-lived flow in each run.
- **What the DNS rewrite covers (2026-11-22, ID-661).** `PREROUTING` jumps to each `DNSVPN` chain for `-p tcp --dport 53` and `-p udp --dport 53`, with no destination match, so a device's port 53 traffic to any server is rewritten, not only to the router's address. From a PC covered by the default slot's whole-network rule (`DNSVPN10`'s first rule, 554 packets before and 579 after the probes, no per-device rule moved): UDP and TCP 53 to the router, and UDP and TCP 53 to `8.8.4.4`, each appeared in the connection table rewritten to wgc5's DNS server and answered from wgc5's tunnel address; a TCP connection to port 443 of another address was not rewritten and left from the tunnel's address; three TCP connections to port 853 never started, and `DNSFILTER_DOT`'s counter in the filter table's `FORWARD` chain (`-i br+ -p tcp --dport 853`, `REJECT` for any destination but the router) rose from 927 to 936 during the three probes. `ip route get` for each destination from that PC named wgc5. DNS Director was on and DoT was on. Not measured: a device pinned to a slot other than the default (its chain has the same two jumps), DoT with DNS Director off, and any probe with the internet as the default connection.
- **Repeats and the clean version (same day).** With the old DNS flows deleted from the connection table first and only flows made in the next 25 seconds listed: default on the internet with DNS Director on, unpinned devices' lookups were answered by the router and the device pinned to wgc5 by wgc5's server; with DNS Director off as well, unpinned devices were still answered by the router. With the default moved to wgc1 (Quad9), every device's lookups, unpinned ones and the one pinned to wgc5, were answered by 9.9.9.9 (the lower slot's whole-network rule wins, as 6.10 says). The first-to-start runs were repeated in both directions: after wgc1, the holder, stopped, restarting wgc2 gave it the route, and after wgc2 stopped, restarting wgc3 gave it to wgc3, and then back again.
- **A lookup into a slot with no handshake.** With the route held by wgc2, whose endpoint answers nothing, one lookup from the router to 9.9.9.9 appeared in the connection table with the tunnel's address as source and no reply, and `nslookup` printed nothing in 9 seconds: sent into the tunnel and not answered. Cleanup note: stopping the test slot wgc3 left its `MASQUERADE` rule in `POSTROUTING`, which had to be deleted by hand.
- **Merlin's source** (tag `3004.388.13`, `rc/wireguard.c` and `rc/wan.c`) says why. `_wg_client_dns_setup` runs `ip route add <dns> dev wgcN` in the main table for each of a slot's DNS addresses, which fails when a route to the address exists, so the first slot to start keeps it. Stopping a slot deletes its interface, which takes the route with it, and flushes only the slot's own table, so nothing hands the route to another slot. `update_resolvconf` writes `/tmp/resolv.conf` from the WAN's DNS and `/tmp/resolv.dnsmasq` from the same, or only `server=127.0.1.1` when DoT is on; the call that would add the slots' DNS servers to it, `write_wgc_resolv_dnsmasq`, is commented out. That is why the DoT-off list held the DNS Server setting and not a slot's servers, and why only a WAN event rewrites it.

DNS Director's chain is appended after VPN Director's, so a routed device keeps its tunnel's DNS with DNS Director on (2026-11-14); a device with a WAN rule or none has plain DNS forced to the router.

**The same as stock.** Disabling a device (6.9) writes the same `MULTIFILTER_*` keys and firewall rules on Merlin. Renaming writes `custom_clientlist`, as on stock; Merlin's page also leaves a reserved device's `dhcp_staticlist` name alone.

**Not covered.** Devices that follow the default aren't pinned, so switching the default's slot off sends them to the internet, as on stock (stock measured on 2026-12-28, one run; on Merlin inferred from ID-567's five readings of a switched-off slot's rule falling through). DISABLE's and DELETE's confirmations say so when the slot is the default, on both firmwares, and say "if" when the router's answer is missing or cut short (ID-1302). DELETE moves each device sent to the slot to the Internet, as it does on stock: its rule goes to WAN and the whole-network rule is switched off if the slot carried the default, then `restart_vpnrouting0` and the guard run, and the kernel's rules are read back (ID-606; until build 581 (2026-11-16) nothing was moved, so each device kept its rule and the guard's `prohibit` and stayed offline behind a slot that was gone, against the confirmation's promise). A slot deleted in the web interface leaves its devices pointed at it, held offline by the guard; DEVICES names each "wgc3 (deleted)", and the widget names them as held offline. A change made on Merlin's VPN Director page: `restart_vpnrouting0` runs no custom script (rc/services.c at 388.13), so the guard catches up only at the next tunnel start, boot or app action. Until then a device the page took off a tunnel keeps its `prohibit` and stays offline, and one it added has Merlin's kill switch but no hold for its slot switched off (2026-11-14: `11409` for a device whose rule the page had switched off, still there until the guard ran). README 5.4.1 says to make device changes in DEVICES, as it does on stock for another reason (ID-586).

### 6.11. <a name='how-the-router-refreshes-its-device-list'></a>How the router refreshes its device list

DEVICES reads the router's device files (6.6), and they are often out of date: a device that has left still reads online, and one that has joined is missing. This section records what makes those files current, so that a REFRESH button could do what the web interface's Refresh button does (built on stock in ID-965: see "What DEVICES does now" at the end of this section). It was written on 2026-12-20 from Merlin's source and from the machine code of ASUS's prebuilt scanner, with a log line Andrew reported and a measurement already in our records. It was first written without running anything on a router; the same day a read-only test on stock measured much of it, and those results are marked **Measured** below. **Stock's source is closed, so every statement about stock is inferred from Merlin unless it says otherwise.**

Each statement says what it rests on:

- **Source:** read in Merlin's repository at tag `3004.388.13`, the file named.
- **Machine code:** read from the disassembly of `networkmap`, the scanner, which Merlin ships prebuilt for each model (`release/src/router/networkmap/prebuild/<model>/networkmap`; the public tree has its headers and none of its `.c` files). Its variable names and messages are in the file, but the logic was read from instructions and not run, so it is less certain than source.
- **Measured** (with its date), **Reported** (what Andrew saw, quoted, not read by us from the router), **Inferred** and **Not known**.

**Two layers, so two places a list can be stale.** The scanner keeps a table of devices in shared memory and updates it. The web server builds `/tmp/nmp_cache.js` from that table when something asks it for the client list (source: `httpd/web.c`, `ej_get_clientlist` and `get_client_detail_info`; shared memory key 1001, `SHMKEY_LAN` in `networkmap.h`). DEVICES reads the file, so it is stale when the scanner's table is, and also when nobody has asked the web server since the table changed.

**Who writes each file.**

- `/tmp/nmp_cache.js`: the web server alone (source). `ej_get_clientlist` writes it (`web.c:10342`) and so does `get_clientlist_ex` (`:38591`, which names hosts in the port-forwarding table); no other file in the tree names it, and the scanner's binary doesn't contain the name. A request for the client list rewrites it, except that while `refresh_networkmap` or `rescan_networkmap` is `1` and the file exists, the request is answered with the file as it is and nothing is rewritten (`:10276`), and while the scanner isn't running the answer is an empty list and nothing is written (`:10285`). On AiMesh builds a device's `isOnline` is the scanner's own `online` flag, replaced by the AiMesh node list's where that list knows the device; on builds without AiMesh every listed device is `"1"` (`:9961-9975`, `:10147-10232`).
- `/jffs/nmp_cl_json.js`: the scanner (machine code: the path and "Write to DB file!" are in it), and the web server when a client is deleted from the list (source: `web.c:23293`). Measured 2026-09-27: rewritten every few minutes (6.6).
- `/tmp/clientlist.json`, the AiMesh client list: the web server reads it (source: `web.c:9521`, `:9852`) and nothing in the public tree writes it. The scanner names it too (machine code: its "CFG filter" messages). Not known: what writes it, and what keeps it current.

**What Merlin's Refresh button runs (source).**

1. `www/device-map/clients.asp`: the button sets `parent.manualUpdate = true` and submits a form to `/apply.cgi` with `action_mode=refresh_networkmap`. It is hidden when the scanner is switched off (`networkmap_enable` 0).
2. `httpd/web.c:13141`: if the scanner is running, the handler does these in order: `nvram set refresh_networkmap=1`; `killall -SIGUSR1 networkmap`; `notify_rc start_lltdc`, if built with `RTCONFIG_JFFS2USERICON`; `notify_rc start_miniupnpc`, if built with `RTCONFIG_UPNPC`; then it redirects. If the scanner isn't running it does nothing. `start_lltdc` starts `lld2c br0` unless that is already running (`rc/services.c:4054`).
3. The scanner handles the signal (next list).
4. Meanwhile the page asks `/update_clients.asp` for the client list every 3 seconds. While `refresh_networkmap` is set, each request is answered from the old file. Once the scanner has cleared it, each request builds the list from the scanner's table (`get_client_detail_info`), sets `nmp_wl_offline_check=1` (`web.c:9857`) and rewrites the cache.
5. The page shows a spinner while `networkmap_fullscan` is `1`.

**What the scanner does with SIGUSR1 (machine code).**

- Scan running (`networkmap_fullscan` is `1`): nothing. It prints "Fullscan is already in process!" when debugging is on.
- More than `sig_refresh_interval` seconds since it last stamped a scan start: it stamps the time and sets the state to `0`, and its main loop then starts a scan. The variable's initial value is **600**, ten minutes. Both an accepted refresh and a scan's start stamp the time.
- Within that interval: it sets `networkmap_repeat_refresh` and no scan follows. The main loop only clears `refresh_networkmap` ("networkmap repeat refresh >> nvram_unset(refresh_networkmap), waiting UI call"). **A Refresh pressed less than ten minutes after the last scan therefore does not scan.**
- A scan (state `0`): re-reads `/proc/net/arp` into its table, sets `networkmap_fullscan` to `1` in nvram, sends an ARP request to each address of the LAN's subnet, one for each pass of the main loop, up to 254, then sets it to `2` ("Finish full scan"). With `refresh_networkmap` set, it first restarts `asusdiscovery` (`killall -9 asusdiscovery`, then `asusdiscovery &`) and prints "Flush arp!" when debugging is on, and then clears the flag. Whether the flag changes what the scan finds, rather than what else runs with it, is not established: "Flush arp!" is a debug message, and no real flush was found.
- Apart from refreshes, it checks its devices on a timer: `check_clients_interval`, initial value **300** seconds, runs `brctl showmacs br0 > /tmp/nmp_brctl_table` and keeps an `offline_time` for each device missing from the bridge's table (messages "regularly_check_devices" and "brctl table not mac ... offline_time"). What it then does with that time was not read. When the web server has set `nmp_wl_offline_check` and a scan has finished, it runs a wireless check (message "web server trigger wireless list offline check") using `ip neigh`, `/tmp/allwclientlist.json` and the wireless driver's station list. What it then does with them was not read.
- A scan took five seconds on stock (**measured** 2026-12-20, two scans). The socket timeout is 5 or 10 ms for each address (machine code).

**Other ways the web interface asks (source).**

- `action_mode=update_client_list` (`web.c:13156`): sets `rescan_networkmap=1` and sends SIGUSR1, and starts nothing. `httpApi.updateClientList()` (`www/js/httpApi.js:1370`) posts it, from `clients.asp` five seconds after the page opens and from the bandwidth monitor page. The `networkmapdRefresh` form in `index.asp` sends it when the client list view opens and every 3 minutes while it stays open (`client_function.js:2232-2236`).
- `findasus.cgi` with `refresh_networkmap` (`web.c:20311`, from `find_device.asp`): sends SIGUSR1 and nothing else.
- `service restart_networkmap`: the Network Map page's switch for turning the scanner off and on uses it (`index.asp`, form `stopNetworkmapd`). It stops the scanner (`killall_tk networkmap`) and starts it again (`rc/services.c:18550`, in builds with `RTCONFIG_DISABLE_NETWORKMAP` only). **Measured** on stock, 2026-12-20: rc accepted `service restart_networkmap` and logged it, the scanner kept its process and did not scan, so on stock it does nothing. That fits the handler existing in Merlin's source only in builds with `RTCONFIG_DISABLE_NETWORKMAP` (inferred). The router's watchdog starts the scanner again if it isn't running (`rc/watchdog.c:7184`).

**What stock showed.**

- **Reported**, 2026-12-20, stock 3.0.0.4.388_24386: pressing Refresh in the web interface (Network Map, Clients, Refresh) put this line in the router's log: `Dec 20 11:44:03 rc_service: httpds 1324:notify_rc start_lltdc`. It fits step 2 above: `httpds` is the web server, and `start_lltdc` is one of the calls the handler makes. **Inferred:** stock's handler is Merlin's. The flag and the signal write nothing to the log, so their absence says nothing. Only this line was reported, and Merlin issues `start_miniupnpc` next when built with UPnP client support: whether stock's build lacks it or the line wasn't looked for is not known.
- **Measured**, 2026-09-30, stock 3.0.0.4.388_24385 as the run sheet names it (its R10 and R10b; the sheet is kept on the maintainer's machine under `.claude/testing/`): at 12:47:55 `/tmp/nmp_cache.js` had last been written at 12:42:59, five minutes earlier, while `/jffs/nmp_cl_json.js` had been written at 12:47:27 and `/tmp/clientlist.json` at 12:47:55. The first web interface poll in that log starts at 12:49:11. At 13:21:17, with the web interface's Network Map open in a browser (R10b's step 2), the cache had been written at 13:21:15, and when a wired device was unplugged it changed 3 seconds after the inventory (13:22:37 against 13:22:34). That fits "the cache is rewritten when a page asks for the list". It doesn't prove it: one router, and whether a page was open at 12:47 isn't recorded.
- **Measured**, 2026-12-20, stock 3.0.0.4.388_24386, one router. A probe read the files, flags and processes once a second for 18 minutes (`.claude/testing/measurements/2026-12-20_devices-live-list/2026-12-20_refresh-probe.sh`, kept on the maintainer's machine; it only reads). Every web page and the ASUS app were closed, and the web interface's connection count stayed 0 until a page was opened on purpose at 13:15:56. Times are the router's. Andrew switched a Wi-Fi phone's Wi-Fi off and on twice (the router logged it leaving at 13:04:04 and 13:11:11 and joining at 13:07:33 and 13:14:05), and switched a wired device, an Android TV behind an AiMesh node, off and on, whose power times are not known because its tables also show it leaving and returning by itself (see the last bullets); the signals and flags were sent from SSH, nothing was saved to flash.
  - **The cache is rewritten only when a page asks.** `/tmp/nmp_cache.js` kept its time of 12:40:48 until 13:15:56, 35 minutes, through a scan, four signal and flag stimuli, a restart request and the devices going and coming. It was rewritten in the second the page opened, and every 3 to 4 seconds while the page stayed open, until 13:17:14.
  - **SIGUSR1 alone** (13:01:29): `networkmap_fullscan` went 2, 1 at 13:01:30 and 2 at 13:01:35, a five-second scan. The Wi-Fi phone's neighbour entry went STALE, DELAY, REACHABLE in those seconds, which is the scan's ARP request being answered. `asusdiscovery` did not start and the cache did not change.
  - **The gate.** The same signal 30 seconds later changed nothing, and nor did `refresh_networkmap=1` with the signal 90 seconds after the scan. With the flag and the signal at 13:11:43, 614 seconds after the first scan, the flag was cleared in about 2 seconds, `networkmap_fullscan` went 2, 1, 2 over five seconds, `asusdiscovery` ran from 13:11:45 to 13:11:54 as two processes, and the inventory was rewritten at 13:11:49. So the gate is between 90 and 614 seconds, which fits 600. The web interface's Refresh at 13:16:05, 262 seconds after that scan, started no scan either, so it is over 262.
  - **The web interface's Refresh** (13:16:05) started no scan, and wrote `rc_service: httpds 1324:notify_rc start_lltdc` to the router log, the same process number as the line Andrew reported in the morning. `lld2c` ran from 13:16:06 to 13:16:13.
  - **The scanner's own cycle, every 5 minutes** (13:03:46, 13:08:47, 13:13:48, and 12:58:45 by the inventory's time): `asusdiscovery` ran for about five seconds and `/jffs/nmp_cl_json.js` was rewritten. The wired device's `online` in the inventory changed only at those ticks (1 to 0 at 13:03:50, 0 to 1 at 13:08:50, 1 to 0 at 13:13:48) and never at a scan: at the 13:11:45 scan its ARP entry was cleared three seconds in, and its inventory flag stayed 1 until the 13:13:48 tick.
  - **The wired device's inventory flag followed its bridge-table entry (`brctl showmacs br0`) at the next tick, three times of three.** The entry went at 13:03:24 and the flag at 13:03:50; the entry returned at 13:08:09 and the flag at 13:08:50; the entry went at 13:13:34 and the flag at 13:13:48. The bridge ages an entry out after 300 seconds without a frame (`ageing_time` 30000 centiseconds, read 2026-12-20), so a device whose power is cut, with no goodbye, can stay on in the inventory for up to 5 minutes for the bridge and then up to 5 more for the tick. Inferred from the three matches and the scanner's `brctl` messages (machine code). The ARP entry did not decide it: a scan cleared it at 13:11:48, two minutes before the flag changed.
  - **The Wi-Fi phone's `online` in the inventory never changed**, in two off periods of 3.5 and 3 minutes (association gone 13:04:04 and 13:11:11 by the router's log, neighbour entry gone 13:05:28 and 13:11:52, gone from the AiMesh list 13:04:26 and 13:11:28), including across the 13:13:48 tick. Both periods were shorter than the bridge's 300 seconds, which is what the flag follows (above), and the second test below agrees. The inventory was rewritten one second after `nmp_wl_offline_check` was set over SSH at 13:02:28, so the scanner reacts to that flag at once; the flag was gone before the probe's next sample.
  - **The AiMesh list** (`/tmp/clientlist.json`) was rewritten every 10 to 20 seconds with no stimulus. It followed the phone: it dropped it 22 and 17 seconds after the router logged the phone leaving, and listed it again 26 and 24 seconds after the router logged it joining. What writes it is not known. The wired device was not in it at the start, though the router's other tables had it, and was listed 21 seconds after it came back at 13:15:20.
  - **Second test, 13:37 to 13:52, the same probe.** The phone's Wi-Fi went off at 13:37:47 by the router's log; the wired device's plug was cut at about 13:37, its last frame at about 13:37:12 by the bridge's ageing. Their bridge entries aged out at 13:42:22 and 13:42:12. Every web page was closed until the step says otherwise.
    - `nmp_wl_offline_check=1` over SSH at 13:42:01, no page: the inventory was rewritten within a second, and both devices' flags stayed 1, since their bridge entries had only just gone.
    - `refresh_networkmap=1` and SIGUSR1 at 13:42:54, the gate open (the last scan was at 13:11:45): a scan from 13:42:56 to 13:43:00, and at 13:43:04 both flags went 1 to 0, 50 seconds before the 5-minute tick at 13:43:54. Both ARP entries went at 13:43:11. **So a scan makes the inventory current in about ten seconds, once the bridge entries have aged out.** Before that it can't: the scan at 13:11:45 left the wired device online (above).
    - A page opened at 13:44:02 rewrote the cache at 13:44:03, and it said both devices were offline by 13:44:06. Andrew saw neither listed.
    - The devices came back (phone 13:46:00, TV 13:46:31). A request from the page, still open in a tab, at 13:47:33 made the cache say both were online at once, while the inventory said offline until the tick at 13:48:55. **A page request makes the cache current in seconds, ahead of the inventory.**
    - **The stale window.** Both devices off again (the phone's association gone 13:49:59, the TV's neighbour entry gone 13:50:34), and a fresh page opened at 13:51:12: the cache said the phone was offline at 13:51:16, four seconds after the request, and the TV still online. Andrew saw the same on the page: the TV online, the phone offline. So a Wi-Fi device is corrected by a page request in seconds, and a wired device whose power was cut is shown online until its bridge entry ages out and a scan or a tick follows. Not followed past 13:52: the TV's entry would have aged out at about 13:54:30 and its flag changed at the tick of 13:58:57 (inferred).
  - **`service restart_networkmap`** (13:12:49): see above, it did nothing.
  - The flags `nmp_wl_offline_check` and `refresh_networkmap` were cleared before the probe's next sample after each stimulus but one (`refresh_networkmap` at 13:11:44), so for the others only their effects were seen. At the end the flags were empty and the scanner was running.

**What this does to earlier readings (inferred, not tested).**

- 6.6's measurement of 2026-09-27 (ID-165) ran with `scripts/webui-presence.ps1` asking the web server for the client list every 5 seconds, with `appGet.cgi` and `hook=get_clientlist()`. The hook dispatcher at `web.c:21495` looks a name up in the same handler table as `ej_get_clientlist` (`:38194`), so each poll would have rewritten the cache. That this dispatcher is the one `appGet.cgi` uses was not traced. If it is, "the cache changes within a second of the web interface" measured the poll, and the cache may not follow the router on its own at all, which would also fit the stale lists seen in daily use. The 2026-12-20 measurement above supports it: 35 minutes with no rewrite and no page. It was not run with that 5-second poll.
- 6.6's stock finding of 2026-12-03 (ID-807: the cache held 8 devices and left out two that were on) could have either cause, a file left from the last request or an incomplete scanner table. The two were not separated.

**What a REFRESH button would have to do (inferred; not built; ID-965).**

1. Make the scanner's table current: send SIGUSR1 to `networkmap`, with `refresh_networkmap` set first as the web page does. This scans only if ten minutes have passed since the last scan, so the button can't promise one. `restart_networkmap` is no way past it: on stock it does nothing (measured).
2. Make a file we read current. `nmp_cache.js` can only be rewritten by the web server answering a request for the list, and the app has the router's SSH login, not its web login (`webui-presence.ps1` asks for the web login). So either the app asks the web server with a web login, or it reads what the scanner reads (`ip neigh`, `brctl showmacs br0`, `/proc/net/arp`, the wireless station lists, the DHCP leases) in place of the cache. Neither has been tried as a refresh. Measured 2026-12-20, with no refresh at all: the AiMesh list followed a Wi-Fi device within about 30 seconds, and the neighbour, ARP and bridge tables changed within seconds to minutes.
3. Don't wait on the inventory or the cache for a device that has just gone. Both lag the bridge table's 300-second ageing, and the inventory then waits for a scan (ten seconds, if the gate is open) or the next 5-minute tick. A page request corrects a Wi-Fi device in about 4 seconds, but needs the web login (measured).
4. The fastest signals seen, none used as a refresh yet: the Wi-Fi station list (the router's log of the phone leaving and the list agree to the second), the AiMesh list (about 20 seconds for a Wi-Fi device), and the neighbour table (the TV's entry went about a minute after its last answer: REACHABLE at 13:49:32, gone at 13:50:34). A device that has no neighbour entry because it is idle, as the wired device had at the start of the first test, isn't covered by the last.

**What DEVICES does now (ID-965, stock only; Merlin keeps the old reading until it is measured).** Each statement says what it rests on: the app's code (`lib/device_liveness.dart`, `lib/device_assignment_service.dart`), or **Measured** on stock 3.0.0.4.388_24386 on 2026-12-20, one router, one run unless it says more.

- **Online no longer comes from the cache file.** Measured: the cache file's age was 18,507 seconds (five hours) when the app's own liveness command read it, with the web interface closed. DEVICES takes a device's `online` from the router's live tables, first match winning: (1) a Wi-Fi station list (`wl -i <radio> assoclist`, for each name in `nvram get wl_ifnames`, which was `eth6 eth7`) or an AiMesh Wi-Fi band in `/tmp/clientlist.json` (its `wired_mac` entries are not counted): on; (2) a neighbour entry (`ip neigh show`) that is REACHABLE: on, FAILED: off; (3) a STALE, DELAY or PROBE entry (the last two are what an entry passes through in the seconds after a device stops answering): the answer to an ARP request sent in the same read; (4) the cache's `isOnline`, only while the file is under 120 seconds old by the router's clock and only for a device nothing above covers; (5) otherwise off. The inventory file's `online` is never used. A device last seen in a Wi-Fi list within ten minutes and in none now is off at once, because its neighbour entry outlives its association by up to a minute (6.11 above; the app remembers the sightings for the session). Guest networks (`br2` here) are not read.
- **The ARP request.** BusyBox's `arping -I br0 -c1 -f -w1 <address>` exits 0 on a reply and 1 on none (**measured**: a neighbour answered in 56 ms, exit 0; an unused address, exit 1). It is sent, in parallel, to each STALE, DELAY or PROBE entry on `br0` that is in no station list and not on an AiMesh Wi-Fi band, so no phone's radio is woken. The AiMesh list's wired entries are dropped first with `sed` (**measured**: 13 MACs, 3 of them wired, 10 left). The router's BusyBox has no `stat`, so the cache file's time is read with `date -r <file> +%s`.
- **One round trip.** The 15-second check is the tunnel check and the live read in one SSH call (`DeviceAssignmentService.quietRead`), which writes nothing to either log; the full read on opening, pulling down and after APPLY carries the same read and applies the same rule. A read that gives no clock, or none of the three tables, is not used, and the list is left as it was.
- **REFRESH** (`refreshScan`): if `pidof networkmap` finds the scanner, `nvram set refresh_networkmap=1; killall -USR1 networkmap`, then it watches `networkmap_fullscan` (it leaves 2 if the scan was accepted, and returns to 2 when it ends) and `refresh_networkmap` (unset by the app after ten seconds if the scanner has not cleared it), and writes one line to the app log and one to the router's. **Measured** with the same commands, 2026-12-20: press 1 (the last scan was over an hour before) took `networkmap_fullscan` 2 to 1 within a second and back to 2 at about 8 seconds, and the flag was gone within a second; press 2, ten seconds after the scan ended, left it at 2 and the flag was gone within a second, which fits the ten-minute gate (inferred; one run). The earlier scans took 5 seconds, so the app waits up to 15.
- **On the emulator against the router, 2026-12-20, one run each** (the app's own build, its screen read as text, the router's tables sampled every 3 seconds). A games console shut down from its front button, wired: its neighbour entry went REACHABLE to STALE 11 seconds later, DELAY at 20, PROBE at 24 and was gone at 27, and its row left the online rows about 23 seconds after the shutdown; powered on, the router's entry returned (DELAY, then REACHABLE 6 seconds later) and the row was back 9 seconds after the router first saw it. A phone's Wi-Fi switched off, on the router's own radio: the station list dropped it at once, the AiMesh list 20 seconds later, and the row left the online rows 39 seconds after the switch-off, because the AiMesh Wi-Fi band still counted it as online until then (rule 1). Switched on, the station list had it within a second, the AiMesh list 3 seconds later, and the row was back 8 seconds after the switch-on. The idle NAS stayed online throughout. A scan took the REFRESH spinner about 11 seconds; the second press, declined, about 6. Pulling the list down logged the same REFRESH line as the button (once by accident, declined).
- **The screen against the router's tables, same day:** 12 devices in both, none disagreeing, and the devices shown offline in no table.
- **Found in that run and fixed the same day:** DELAY and PROBE had counted as online (rule 2), so a device that had just stopped answering could show online for the few seconds its entry spends in them (no flicker was seen in the one shutdown); they are now asked like STALE, and only REACHABLE counts without an answer. And a device online but not yet in the cache, the AiMesh list or a reservation had shown no address for a short while, with "connect this device once to assign it" and no picker, although the neighbour table had one; a device's address was then the AiMesh list's, else the neighbour table's, else the cache's (which can be hours old), else its reservation's, and a quiet read fills an address a device lacks. That order put a wrong address on screen (measured 2026-12-21, ID-986): three devices given a static address each kept the old DHCP one in `/tmp/clientlist.json`, rewritten at 15:40:11, while the neighbour table had them REACHABLE at the new one and the cache and `dhcp_staticlist` agreed. One reading of one router; how long the list holds the old address is not known. The address a device is on is now the neighbour table's, a REACHABLE entry first when a MAC has two, else the cache's, else the reservation's, and the AiMesh list's only when no other source has one, since the list was added for the 5 GHz devices the cache left out (ID-807). A pin is written for that address, so the old order would have written it for an address the device no longer used. Merlin passes no AiMesh list, so nothing changes there.
- **Inferred, not measured:** a true unclean power cut (a plug pulled, nothing shut down) should show offline in about the time a shutdown did. A dead device answers no ARP request whether it shut down or not, and the app does not use the bridge table's five-minute entry, which stayed in place throughout the shutdown test while the row went offline. The ten minutes of the old rule was the inventory file's lag.
- **Compared with the web interface once, not three times of day (Andrew, 2026-12-20):** TESTING.md's DEV-26 is retired, since the Clients tab reads the cache this replaces and cannot say the app is wrong. With every device powered on, Andrew exported the Clients list as a CSV: 18 clients, and the DEVICES screen, read as text on the emulator, showed all 18 online, none missing, none extra, every online row with an address (one run). The four other rows were the retired device, one stale record and two guest-network addresses (Andrew's reading of them), all offline: guest networks are not read.
- **Deleting a stale device record over SSH (ID-971, stock 3.0.0.4.388_24386, 2026-12-20, one run each, on two stale records of Andrew's).** The scanner program names a handler for SIGUSR2 (`delete_sig_on`, which sets a delete flag; the web server first puts the MAC in the scanner's shared memory, which a shell can't write) and one for SIGALRM that sets the state to 3, `SIGNAL clean share memory client list`; Merlin's source sends neither from anywhere (read). Its `main` loads `/jffs/nmp_cl_json.js` into memory at start (disassembly). A name held only in `custom_clientlist` was removed with `nvram set` and a commit, and stayed gone. For a record in the inventory file and the scanner's table, editing the file alone was written back within 30 seconds (after a scan I had started, so the 5-minute write was not tested alone); killing the scanner with SIGKILL, replacing the file by rename in the same command, and letting the router start it again (it did, within about 30 seconds) left the record out of the first write and the 5-minute write after it (21 records of 22). `/tmp/nmp_cache.js`, which DEVICES also reads, kept the record until it was edited the same way, and the web server builds it again from the scanner's table when a page asks. Not tested in that run: a reboot, Merlin, SIGTERM (its handler was not read to its end), and what SIGALRM does; the first three are in the next bullet, SIGALRM still is not.
- **What the app does, as built (`buildDeleteRecordsCommand`, `lib/device_delete.dart`; run on fixture files in a shell, and on the router once, 2026-12-21, as TESTING.md's DEV-29).** One command over SSH: it writes an edited copy of each file (the inventory and the cache, a record removed by `sed` on its MAC) into `/jffs/cfg-pia-wg`, and refuses, changing nothing, unless each copy is non-empty and has exactly the right number fewer `"mac":"` records. If the inventory holds any of the MACs it sends the scanner SIGTERM, waits up to six seconds for its pid to go, sends SIGKILL if it has not, then renames the copy over `/jffs/nmp_cl_json.js` and the cache copy over `/tmp/nmp_cache.js`; a record held only by name restarts nothing. SIGTERM first is Andrew's decision (2026-12-20), so the scanner can close itself; whether it does is what DEV-29 records (`stopped=term` or `stopped=kill` in the log line). The router starts the scanner again, and the app polls `pidof networkmap` for up to 90 seconds before it says the router needs a restart; it never starts the scanner by hand.
- **DEV-29 on the router (stock 3.0.0.4.388_24386, 2026-12-21, one run, one record of Andrew's: an offline phone with a random MAC, not pinned, not reserved).** The scanner exited on SIGTERM inside the six seconds (`stopped=term`, no SIGKILL), both files went from 21 to 20 records one second later, and the router started the scanner again 26 seconds after the stop, with a new pid. The scanner's own five-minute writes, at 5 and 10 minutes after its restart, kept 20 records without the device. After a reboot (uptime 69 seconds when read) the inventory file still had 20 records without it and the cache was empty until something asked for it. The cache copy equalled the old cache minus the record, byte for byte; the inventory differed in `conn_ts` on every record, and in `type` (10 to 0) and `wireless` (2 to 0) on two other offline Apple devices, whose icons Andrew found unchanged in the web interface; the command's `sed` touches one record, so that is inferred to be the scanner's own re-save after its restart, which was not separated from the delete (one observation). The app log showed the delete, the SIGTERM stop and the scanner's return, and five `pidof` lines reported as failed commands while the scanner was down, which the wait no longer logs.
- **After a router restart, offline devices have no address (measured 2026-12-21, one reboot; the screen's own source list is above).** Read 19 minutes after the reboot: the inventory has 20 records and none has an `ip`, the cache has 10 records (what the scanner has seen since it started, built when a page or a read asks), and the DHCP lease file (`/var/lib/misc/dnsmasq.leases`, read 01:27) has 9 entries, all for devices that connected after the reboot, and none for the 11 other inventory devices; `df` puts `/var` on a `tmpfs`, so the file is in memory and a reboot empties it (measured, one reboot; the entries' times read as 1 January because the router's clock was not yet set when they were granted). DEVICES showed 10 rows with an address, and the ASUS Android app showed the offline devices by MAC alone, so the router itself holds no address for them until each connects again; before the reboot the rows had addresses, from a cache that had been built while the scanner ran, and still had them after the delete's scanner restart. A device with no address cannot be pinned, so its row says `connect this device once to assign it`. A device with a DHCP reservation keeps its address and picker, because `buildDeviceList` takes an address from the live tables, the cache or the reservation and from nothing else (`lib/device_assignment.dart`, the `ip:` of `LanDevice`). The one offline row that kept both, Andrew's tablet, is pinned to wgc1, and read at 01:27 it is in neither the lease file, the cache nor the neighbour table: its address is its `dhcp_staticlist` entry (`MAC>address>>name`), and the pin is `vpnc_dev_policy_list` `1>address>>9>`. The pin does not give the row its address; the reservation does, and the app creates the reservation when it pins a device (`reservationsToCreate`), which is why a pinned device always has one.
- **Not known:** whether a wired device that is on and idle but answers no ARP request (an Android TV in standby, for one) is called off by this rule, as it is by the web interface; whether the 15-second ARP requests to idle wired devices matter on a router with many; what the neighbour table does on a router with IPv6 on.

**Not known.**

- Whether stock's web server and scanner behave as Merlin's. The one datum is the log line above, and whether stock's `networkmap` is the same version as the prebuilt one read here is not known.
- Exactly what the scanner's own table, the one the web server reads, holds between scans. It can't be read from the shell; what the cache and the inventory showed in the second test fits it following the bridge for wired devices and a live wireless check for Wi-Fi ones.
- Whether the 600 and 300 second values change while the scanner runs. They are initial values; writes to them were not looked for.
- Whether a signal changes anything DEVICES reads. Measured: it doesn't change `nmp_cache.js`, and a scan rewrote the inventory without changing a device's flag.
- Whether the 2026-09-27 reading followed the poll, as above. Likely, since the cache isn't rewritten without a page (measured 2026-12-20); not tested with that poll running.
- What writes `/tmp/clientlist.json`, and how current it is.
- What `networkmap_fullscan` value `3` and the message "Clean share memory client list!" are for, and what makes the scanner clear its table.
- What triggers the scanner's `ping -c1 -w1 -s32` command.
- What the ASUS phone app runs to refresh. The web page's own calls are above; the phone app's wasn't read.
- Whether a page request ever corrects a powered-off wired device before its bridge entry ages out. One request, at 13:51:12, didn't: the TV stayed online.
- When the wired device was on. It is an Android TV on a Wi-Fi smart plug, so Andrew's off is a power cut with no shutdown and no goodbye to the network, and the plug app's history may have the exact times. The router's log marks its returns to the second (kernel: `<MAC> not mesh client, can't update it's ip` at 13:08:09 and 13:15:19, matching the probe) and its leaving before the test (`can't delete it` at 12:50:40 and 12:59:03), but logged no leaving between 13:00 and 13:15, and nothing records its power. Its bridge entry went at 13:03:24, 300 seconds after a last frame at about 12:58:24, and its ARP entry at 13:01:48, all before Andrew's first power action (13:08:00 in the schedule), so it was already silent, which fits an Android TV's standby (inferred). Whether its returns at 13:08:09 and 13:15:19 match the plug's actions is not known. Its `online` flags measure network activity, not power. Whether an idle device that is still on drops out the same way is not known.
- Merlin on a router: nothing here was run on one.

## 7. <a name='watchdog-details'></a>Watchdog details

Deploying a watchdog writes three things to the router, plus the settings in [Watchdog NVRAM fields](#watchdog-nvram-fields):

1. a slot-specific shell script, `/jffs/cfg-pia-wg/watchdog_wgcN.sh`
2. two `cru` entries — the periodic check and a nightly log rotation
3. reboot persistence for those entries, which differs by firmware ([Cron entries](#cron-entries))

The app then runs the script once by hand, as `watchdog_wgcN.sh deploy`, so the watchdog is live immediately rather than at its next scheduled tick.

`/jffs/cfg-pia-wg` is the app's own directory on both firmwares. It also holds a copy of PIA's CA certificate, and on stock the user-installed `jq` and `mailsend-go` binaries. The folder is 755 and the files in it 700, or 600 for data, so only root can read or change them; the app puts older ones right at each first connection, and the scripts write under `umask 077` (ID-925). Two places outside it stay open, and the firmware decides that: `/tmp`, and the init folder on the USB disk, which on a disk formatted as NTFS has no permissions of its own (measured 2026-12-19). It is deliberately **not** `/jffs/scripts`, which is Merlin's hook directory and does not exist on stock.

Watchdogs run per slot and concurrently — two slots can each have their own, with independent intervals and email settings.

### 7.1. <a name='shell-script'></a>Shell script

Each run asks one question: is this tunnel carrying traffic?

First, though, it waits for the clock. Until NTP has set it (`ntp_ready=0`), every certificate looks "not yet valid", so PIA, the CA download and the alert email would all fail, and Merlin starts no WireGuard client at all. A run then logs "Waiting for the router's clock" and stops. After a reboot on 2026-11-14 NTP took 11 minutes, and until then each run reported a dead tunnel, an ERROR and a failed email (ID-583). Firmware without the setting carries on.

1. **Handshake.** `wg show wgcN latest-handshakes` — a handshake newer than 300 s means the peer is answering. This is the only firmware-independent liveness signal, and it is the primary one.
2. **Ping fallback.** If there is no recent handshake, ping the two configured targets *through the interface* (`ping -I wgcN`), by default `8.8.8.8` and `1.1.1.1`. This is a Merlin fallback: on stock the router's own traffic is not routed into `wgcN`, so a failed ping there says nothing.

> [!NOTE]
> Ping alone used to be the whole test. On stock it fails even when the tunnel is perfectly healthy, which produced reconfigure after reconfigure — and enough PIA token requests to get the account temporarily refused. The handshake check is what fixed it.

A healthy check writes the time to `/tmp/watchdog_last_ping_success_wgcN`, resets the backoff counter and exits.

A failed check reconfigures: fetch a PIA token, fetch the region's server list, ping every candidate and take the lowest latency, generate a fresh keypair, register the public key with `addKey`, write the 16 `wgcN_*` values, and restart the interface. Full flow in [What a reconfigure does](#what-a-reconfigure-does).

#### 7.1.1. <a name='backoff'></a>Backoff

PIA answers **HTTP 403** after sustained re-registration and clears on its own after tens of minutes. Retrying at a fixed interval is what provokes and prolongs that, so the wait grows with each consecutive failed attempt and resets on success:

| Consecutive failures | Wait before the next attempt |
| ---: | --- |
| 1 | 2 min |
| 2 | 4 min |
| 3 | 8 min |
| 4 | 16 min |
| 5 | 30 min |
| 6 | 60 min |
| 7 and beyond | 90 min — the cap |

The counter in `/tmp/watchdog_backoff_wgcN` counts attempts **actually made**, not checks that found a fault: a run the backoff turns away leaves it untouched, so a rung means the same thing whatever the check interval. The wait is counted from the time since the router started (`/proc/uptime`), so setting the clock neither stretches nor skips it (ID-1181). A run inside the wait logs `Backing off after N failed attempts: Xs of Ys elapsed` and exits — a long silent gap in the log otherwise reads as a watchdog that has stopped.

#### 7.1.2. <a name='email-alerting'></a>Email alerting

Optional, per slot, and sent from the user's own SMTP account — nothing is routed through a third party. Merlin uses BusyBox `sendmail` over `openssl s_client`; stock uses `mailsend-go`, since BusyBox sendmail is not viable there.

Four events send mail:

| Event | Subject | Notes |
| --- | --- | --- |
| Deploy | `<subject>: SUCCESS - wgcN:pia-<region>` | The `deploy` run always mails, **even when it finds the tunnel already healthy** - it is the user's proof that alerting works, at the moment they set it up rather than months later during an outage. It reports `Event: watchdog deployed` whichever path it took, counts as neither a successful nor a failed reconfigure, and omits the outage and attempt rows - there was no outage. Where the tunnel was already up no addKey ran either, so the endpoint comes from `wgcN_ep_addr`/`_ep_port` with no server name or latency. |
| Reconfigure succeeded | `<subject>: SUCCESS - wgcN:pia-<region>` | Outage duration, kill-switch state, the new server and its latency, attempt number. |
| Recovered without a rebuild | `<subject>: RECOVERED - wgcN:pia-<region>` | A healthy check that finds failed attempts on record in `/tmp/watchdog_backoff_wgcN`: the tunnel came back between two attempts, so nothing was rebuilt and no SUCCESS follows. Sent once, because the same check clears the record. Outage duration, how many attempts failed, kill-switch state; no `WHAT TO DO` and no log. It closes the FAILED alerts already sent (ID-628, 2026-11-18: four FAILED emails while PIA's New Zealand servers did not answer, then nothing). |
| Reconfigure failed | `<subject>: FAILED - wgcN:pia-<region>` | Adds a `WHAT TO DO` block and the last ten lines of the router-side watchdog log, so the evidence travels with the alert. |

A fifth, the **test email**, is sent by the app from the watchdog configuration screen and uses the same layout.

A sixth, the **fault email**, `<subject>: ERROR - wgcN:pia-<region>`, is sent when a script on the router is damaged or reports a script error, by the slot's own settings and spaced by the backoff ladder while the fault lasts. It is short and sent from code near the top of the script, so a script cut short can still send it: see [Scripts that check themselves](#scripts-that-check-themselves).

Times carry a **numeric UTC offset** (`+1000`), never a zone name. `%Z` prints whatever the zone is *called*, and cron inherits `TZ` from init - on ASUS that is `/etc/TZ`, a POSIX string like `UTC-10DST,...` which literally names the zone "UTC" while offsetting by +10. Every cron-fired alert therefore labelled a correct local time as UTC, while manual and app-fired ones said AEST, because a dropbear login shell sets no `TZ` at all and falls back to `/etc/localtime`.

An alert that **could not be sent** is counted in `/tmp/watchdog_unsent_wgcN` and reported by the next email that does get through (`2 earlier alert(s) could not be sent, the most recent at ...`). An alert about lost connectivity can be undeliverable for the reason it fired - one on 2026-09-06 failed with `lookup smtp.gmail.com ... server misbehaving` - and a stale alert arriving hours later is worse than a line of context on a live one. The cause that day is not known. It was not the default connection: traffic the router creates never follows it, the watchdog resolves through `/etc/resolv.conf` (the WAN's DNS first on the test router), and on 2026-09-14 a test email was sent while a tunnel's encrypted DNS was blocked. So that the next one explains itself, a failed send also logs `Email diag: resolv.conf [...] via <interface>; <SMTP host> resolves to [...]` - the nameservers in `/etc/resolv.conf`, the interface the first one is reached through (never the whole route, which names the WAN address and would travel in the next failure email's log excerpt), and what the SMTP host resolved to at that moment.

Every message is HTML only, on both firmwares (ID-885): a banner, two tiles, `WHAT HAPPENED`, `WHAT TO DO` (failures), `CHECKS AFTER THE REBUILD` (SUCCESS), `TIMELINE`, `ROUTER`, `HISTORY`, `ROUTER LOG` (failures) and an ending, ordered answer first, action second, evidence last. One set of pieces in `lib/watchdog_email_html.dart` makes both the test email in Dart and the shell functions the watchdog script writes it with, and `test/unit/email_script_test.dart` fails if the two differ. A two-part message was tried first and Gmail showed it broken, because mailsend-go quoted-printable-encodes its whole body, so there is no plain-text part; the rare fault email stays plain text. The words come from the app's language files (`lib/l10n/`), put into the script when it is built, in the language picked for that watchdog; the router's log stays in English (`lib/watchdog_email_words.dart`). In Arabic, the page reads from the right: `_asRead` turns the same pieces round for the app and the script alike, and the router's log and its own values, such as its uptime, stay left to right (ID-1050). `HISTORY` reports the lifetime counters from [Router WireGuard NVRAM fields](#router-wireguard-nvram-fields). Worked examples are in [README.md, Email alerts](README.md#531-email-alerts).

> [!NOTE]
> The failure email's router-log excerpt can contain the PIA **username** (`Requesting PIA token for user ...`). It never contains the password or the token — the script logs the token's length only.

### 7.2. <a name='when-the-script-runs-and-when-it-does-nothing'></a>When the script runs, and when it does nothing

Most runs do nothing, which is the point. The expensive path costs a PIA token and a key registration, so everything before it exists to avoid taking it.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TD
    CRON["`cron fires
*every N minutes*`"] --> DETACH
    DEPLOY["`app runs it with 'deploy'
*immediately after SAVE*`"] --> LOAD

    DETACH{"started by cron?"}
    DETACH -->|yes| REEXEC["re-exec detached,<br/>wait for PPid = 1"]
    REEXEC --> STAGGER["`wait 15 s x (N - 1)
*wgc1 at once, wgc5 at 60 s*`"]
    STAGGER --> LOAD
    DETACH -->|no| LOAD

    LOAD["read settings from NVRAM"] --> ENABLED{"wgcN_enable = 0<br/>and not a deploy?"}
    ENABLED -->|yes| STOP1["exit 0 - the user turned<br/>this tunnel off"]
    ENABLED -->|no| WAITED{"waited, and its<br/>schedule is gone?"}
    WAITED -->|yes| STOP4["exit 0 - paused or<br/>removed meanwhile"]
    WAITED -->|no| SETS{"no watchdog<br/>settings, and not<br/>a deploy?"}
    SETS -->|yes| STOP5["exit 0 - nothing<br/>left to watch"]
    SETS -->|no| CLOCK{"clock set by NTP,<br/>or a deploy?"}
    CLOCK -->|no| STOP6["exit 0 - certificates<br/>can't be checked yet"]
    CLOCK -->|yes| IFACE

    IFACE{"`is wgcN up?
*ip -o link show up*`"}
    IFACE -->|no| WAN
    IFACE -->|yes| HS{"handshake<br/>within 300s?"}
    HS -->|yes| DNS{"does the slot's DNS<br/>server answer?"}
    HS -->|no| PING{"ping through wgcN?"}
    PING -->|yes| DNS
    PING -->|no| WAN
    DNS -->|"yes, or only<br/>one miss so far"| OK["record success,<br/>reset backoff, exit 0"]
    DNS -->|"nothing,<br/>twice in a row"| WAN

    WAN{"is the WAN up?"}
    WAN -->|no| STOP3["exit 0 - not our problem,<br/>and no alert"]
    WAN -->|yes| BACKOFF{"inside the<br/>backoff window?"}
    BACKOFF -->|yes| STOP2["log why, exit 0"]
    BACKOFF -->|no| RECONF["`RECONFIGURE
*see the next section*`"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class CRON,DEPLOY,OK go
    class STOP1,STOP2,STOP3,STOP4,STOP5,DETACH,REEXEC,STAGGER,LOAD,ENABLED,WAITED,SETS,IFACE,HS,PING,BACKOFF,WAN step
    class RECONF work
```

</div>

<p align="center"><em>One watchdog run: the checks that let most runs end without doing anything.</em></p>

**Why each gate is there.**

The **detach** exists because ASUS's curl refuses to run with `crond` in its process ancestry - see [`curl` refuses to run from cron](#curl-refuses-to-run-from-cron). Without it the watchdog can never fetch a token, and therefore can never recover a tunnel.

The **stagger** keeps the watchdogs from starting together. Every slot's cron entry fires on the same minute, and several runs packed into a few seconds crash the firmware's `asd` security daemon, whose restart restarts the firewall. Measured 2026-09-27: four at once gave 13 crashes in 20 rounds, and four spaced 15 s apart gave none in 48 runs. One slot on its own never crashed it, whether run in the foreground or detached as cron does. So a cron run waits 15 s for each slot below it. A deploy and a run by hand are never delayed. A rebuild takes about a minute, so it can still overlap the next slot's check; that only happens when a tunnel is actually broken. The guard is routing rules and the app writes no firewall rules, so a firewall restart leaves both alone (GRD-6 measures it).

The **router resolver line** comes after the checks, on every run: one lookup through the router's own resolver at `127.0.0.1`, logged as "Router resolver OK" or "Router resolver FAILED" (ID-194). It is never a gate. A dead dnsmasq or stubby takes names away from the router's own lookups and, on stock, from every unpinned device; on Merlin only from those that use the router's resolver, which are the unpinned devices only while the default connection is the internet (with a tunnel as the default they use its DNS servers, measured 2026-11-20, 388.13). The line's wording follows the firmware (`lib/dns_wording.dart`, ID-640). It is not the tunnel's fault, and rebuilding the tunnel would not bring it back.

**No guard run.** Until build 491 (2026-10-03) every check ran `guard.sh` first, so a reboot or a pin changed in the web interface was caught within one interval. That run met the guard's own per-minute cron run in the same second at every tick, and runs a second apart crash `asd` (ID-361). The guard now runs on the router's events instead, and a check that finds nothing wrong has nothing to give it (ID-364, [What happens when the tunnel drops](#what-happens-when-the-tunnel-drops)). A rebuild does: it asks for one run once the new tunnel has a handshake (7.3).

The **enable check** stops the watchdog undoing a decision the user just made. A tunnel switched off in the web interface looks exactly like a tunnel that dropped.

The **two stand-downs after it** (ID-240) catch a watchdog that stopped being wanted while this run was already going. A cron run waits out its stagger, up to 60 seconds, and the script is already open while it waits, so a DISABLE or DELETE in that minute took effect on the router while the waiting run carried on, checked the tunnel just switched off, and could have rebuilt it. Found in a router log on 2026-09-27: wgc2's watchdog running after wgc2 had been deleted. So a run that waited checks that its schedule is still in `cru l`, and any run other than a deploy checks that the slot still has watchdog settings. The enable check alone could not catch either: a deleted slot's `wgcN_enable` is empty, not `0`.

The **handshake** is the primary liveness test and the only firmware-independent one. `ping -I wgcN` is a Merlin fallback: on stock the router's own traffic is not routed into the tunnel, so a failed ping there says nothing at all. Ping alone used to be the whole test, and it reconfigured healthy tunnels often enough to get the PIA account temporarily refused.

The **two handshake waits differ on purpose.** After bringing a slot up, the app's ENABLE polls for a handshake every 2 seconds, five times: about 10 seconds, because a person is watching. A dialog that sits there for a minute reads as a hang, and the user can simply press ENABLE again. The watchdog's rebuild polls every 2 seconds for up to 20 seconds, because nobody is watching: the next check is minutes away, and calling a working tunnel failed costs a needless second rebuild, another PIA token and an alert email nobody needed. Both windows are generous against what the router actually does. Measured 2026-09-19 across four days of syslog: of nine rebuilds, four had completed a handshake about 4 seconds after the restart, before the script logged its result; the larger ages in that log come from the next scheduled check and reflect WireGuard rekeying, not the first handshake. The rule, then: the interactive path favours a fast answer, the unattended one favours a correct answer. The watchdog's poll landed with CHANGELOG ID-063 in build 453 (2026-09-19); before that a rebuild was called successful as soon as the interface came up, whether or not the server ever answered.

**One guard run at a time.** A run takes a lock, and a second waits up to a minute for a live one. One that has held it for three minutes is stuck in a command that never returns: it and that command are ended, and the next run takes the lock (ID-1181). A pinned list that reads empty while a block is in place is read three more times before any block is taken away (ID-1172).

The **backoff** is what stops a genuinely broken tunnel hammering PIA. It climbs 2, 4, 8, 16, 30, 60 minutes and stops at a ceiling of 90.

The **WAN check** is last before the expensive path, and it exits SILENTLY. If the router has no internet, a tunnel being down is neither surprising nor something an email can help with.

A run is ended when the router stops answering it. On stock, `nvram get wgc1_dns` in a run of build 626 (2026-12-23) had not returned 11 hours later (seen once), and nothing was logged or emailed. Stock's BusyBox has no `timeout`, so each run starts a second, detached process that looks every quarter of a minute for an `nvram get` belonging to that run. One that has waited 60 seconds is killed, the run exits, and an `ERROR` line in the router log and the watchdog's log says so (ID-1095). The next run checks as usual. It was seen to work on stock with a stand-in `nvram` that never answers (2026-12-24). It starts below the part that reports a damaged script, which has to stay short (7.9), so a run that is emailing a fault isn't covered.

### 7.3. <a name='what-a-reconfigure-does'></a>What a reconfigure does

Reached only when everything above has failed. Every step can abort, and an abort sends the failure alert and increments the failure counter.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TD
    A["`check the router's copy of PIA's CA cert
*against the one in the script;*
*written again if it differs*`"] --> B
    B["`POST for a session token
*with the PIA credentials from NVRAM*`"] --> C
    C["`fetch the region's server list
*refused unless it carries PIA's signature;*
*then the last list that passed is used*`"] --> D
    D["ping every candidate,<br/>take the lowest latency"] --> E
    E["generate a fresh WireGuard keypair"] --> F
    F["`register the public key
*addKey on the chosen server, port 1337*`"] --> G
    G["write the wgcN_* values<br/>to NVRAM"] --> W
    W["wait for the router's<br/>service queue to be free"] --> H
    H["`restart the tunnel
*stock: restart_vpnc*
*Merlin: stop, start,*
*restart routing*`"] --> T
    T{"is the tunnel on<br/>the new server's key?"}
    T -->|"no, the first time"| W
    T -->|yes| K
    K{"wgcN up, and<br/>a handshake<br/>within 20s?"}
    K -->|yes| GS["`ask the guard for one run
*stock: guard.sh soon*`"]
    GS --> OK["Reconfig SUCCESS<br/>count it,<br/>send the<br/>recovery alert"]
    K -->|no| FAIL["abort<br/>count it,<br/>send the<br/>failure alert"]
    T -->|"no, twice"| FAIL

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class OK go
    class FAIL bad
    class A,B,C,D,E,F,G,W,H,T,K,GS step
```

</div>

<p align="center"><em>A rebuild, from the PIA certificate to a handshake on the new server, and the two ways it ends.</em></p>

**A fresh keypair every time is deliberate.** PIA's `addKey` binds a public key to a session; reusing an old one after a server change gives a tunnel that comes up and carries nothing.

**PIA's server list is only used if it carries PIA's signature (ID-325, build 497 (2026-10-14)).** PIA sends the list as one line of JSON, a blank line, and a base64 RSA signature over the JSON's bytes. The key and the method are PIA's own, from its desktop client (`pia-foss/desktop`, GPL-3.0 like this app): `Environment::defaultRegionsListPublicKey` in `daemon/src/environment.cpp`, a 2048-bit RSA key, checked by `verifySignature` in `common/src/openssl.cpp` with SHA-256 and PKCS#1 v1.5. `JsonRefresher::readReply` in `common/src/jsonrefresher.cpp` splits the download after the last `}`. The app and the watchdog carry the same PEM text, from one constant, `kPiaServerListKeyPem`.

**Why check it, when addKey is already pinned to PIA's CA?** Because a forged list can do harm without a forged server. addKey trusts only PIA's CA (ID-309), so a forged list can't put a non-PIA server in the tunnel or take the token. What it can do is list real PIA servers from another country under the region the user chose, so traffic leaves from a country nobody chose. Forging it needs a mis-issued public certificate and a place on the network path, or a compromise of PIA's list hosting.

**What happens when a list fails.** Andrew's decision, 2026-10-13: refuse it, and fall back to the last list that passed. Someone who can forge the list can already stop rebuilds by serving garbage, so refusing gives them nothing new; the cost of refusing falls on PIA's side - a key change, a change in how the list is signed, or a bug in the check - and the fallback takes most of it away.

- **On the router**, the watchdog checks the list with the router's own `openssl dgst -sha256 -verify`, and reads only the JSON the signature covers. A list that passes is kept, exactly as downloaded, in `/jffs/cfg-pia-wg/pia_servers_verified.txt`, shared by every slot, with the date it passed beside it in `pia_servers_verified.date`. A list that fails is refused and the kept one is used, checked again first; the log says so, and so does the alert email the rebuild sends anyway, in a SERVER LIST section giving the date of the list in use. A router that has never had a list pass refuses outright.
- **On the phone**, `PiaService.fetchRegions` does the same with pointycastle, which the app already carried through dartssh2. The kept list is `pia_servers_verified.txt` in the app support directory. When the kept list is in use, CREATE, STANDALONE and the WATCHDOG form's region picker each say so in a warning before the picker opens.
- SETTINGS -> REMOVE CACHED PIA SERVERS deletes both kept lists. Until a new list passes, a list that fails is then refused outright.

**How it is proved.** `scripts/check-claims.sh` lifts the deployed watchdog's own check out and runs it on PIA's list as it arrives and on copies with one region moved to another country or the signature taken off (SIGLIST), and in `full` mode makes three real rebuilds meet a list tampered with as it lands: the kept list must be used, with no kept list nothing must be, and with the check taken out the tampered list must be used (SIG-fallback, SIG-refused, SIG-nocheck). The automated tests run the watchdog against PIA's real list, saved on 2026-10-14, with the test machine's openssl, and were seen to fail with the check taken out. **Measured on the stock test router, 2026-10-14:** `quick` and `full` passed every check, with the router's own openssl, SIG-nocheck included.

**PIA's login service can be down while the rest of PIA is up.** Measured 2026-09-28: the token endpoint answered every request, even a deliberately wrong login, with HTTP 504 after about 61 s - Cloudflare's page for PIA's server behind it not answering - while the server list answered in half a second and PIA's own Android app logged in. So a failed token request is not always the user's credentials. The script aborts on a 5xx, and on curl's own 15 s timeout (exit 28), with "PIA's login service isn't answering ... This is at PIA's end; the watchdog will try again.", which is the line the failure email carries, and the backoff retries it on schedule. The app gives the same request 20 seconds and says the same thing (`kPiaTokenTimeout`, `lib/pia_service.dart`). A 401 or 403 is still a refused login (ID-245, ID-253).

**The restart is the fragile part.** It goes through `notify_rc`, so it is queued rather than run, and a router busy with something else throws it away after 15 seconds without a word - the config is written perfectly and nothing acts on it. So the script waits for the queue first, clears a marker left by a process that has gone, and afterwards checks the tunnel is on the new server's key. If not, it tries once more; skipped twice, it fails and says the router skipped the restart (ID-214). See [The router's service queue](#the-routers-service-queue-and-how-it-wedges).

**Emails are a branch of this flow, not a separate one.** `send_alert` is called from exactly two places: the success at the bottom, and `abort` anywhere above it. Both carry the same facts - what happened, what to do, the router, the history, and the last ten log lines - so a failure and its recovery read as two halves of one story. Detail in [Email alerting](#email-alerting).

#### 7.3.1. <a name='what-reaches-the-script'></a>What reaches the script

Every value typed into the app reaches the router one of three ways, and each is closed off differently:

- **Into NVRAM.** Written with `nvram set key='value'`, the value in single quotes (`shellSingleQuote`), so nothing in it is read as shell. The script reads it back with `"$(nvram get ...)"` and uses it as a quoted variable, which the shell never parses again.
- **Into the script itself.** Only the DoH URL and address are built into the script's text, inside double quotes, where `$` and backticks would run. So the URL is limited to the characters a URL needs, and the script is built only from a pair that passes the form's own check (`checkDohPair`). A pair that fails is left out, and the run logs that encrypted DNS is set but cannot be used.
- **Into a shell again, on the router.** On Merlin, BusyBox `sendmail -H` hands its helper command to a shell, and the SMTP host is part of it. The form checks it, the test email checks it again, and the script sends nothing from a stored server that is not a plain host and port.

Each field is also checked for its own shape before it goes (`lib/input_checks.dart`), because a wrong but harmless-looking value can do real damage: a `<` or `>` in a description splits the router's VPN list and corrupts every profile, and a slot DNS or check target that is a real address but the wrong one makes the watchdog rebuild a healthy tunnel, or decide the WAN is down and repair nothing.

### 7.4. <a name='cron-entries'></a>Cron entries

A `cru` (`crontab`) entry drives the configurable periodic health check. An additional job rotates the watchdog router log file at midnight. To avoid filling the JFFS partition, all logging is stored in `/tmp`. Watchdog logs do not persist after a reboot or power loss.

```bash
*/5 * * * * /jffs/cfg-pia-wg/watchdog_wgc1.sh #watchdog_wgc1#
0 0 * * * mv /tmp/watchdog_wgc1.log /tmp/watchdog_wgc1.log.old && touch /tmp/watchdog_wgc1.log #watchdog_log_rotate_wgc1#
```

`cru` entries do not survive a reboot, so both lines are also written somewhere that runs at boot — and that is the one place the two firmwares differ:

| Firmware | Boot hook |
| --- | --- |
| Merlin | `/jffs/scripts/services-start`, created and made executable if absent |
| Stock | `/opt/etc/init.d/S50downloadmaster` — a script stock already runs at boot and on a firewall restart, which the app replaces. On `start` it puts these lines back and runs the fail-closed guard; on `firewall-start` it asks the guard for one run (ID-364, 6.8.10). Stock calls it only while Download Master is enabled in the router's USB applications |

Stock has no user-script hook of its own, so the app **replaces** `S50downloadmaster` wholesale with its own template (`lib/s50_template.dart`), carrying across only the `cru` lines it finds between the `# ********** REPLACEMENT START/END **********` markers of the previous copy. Whatever else the file held is discarded.

> [!IMPORTANT]
> **Every other way of doing this on stock was tried first, over several weeks, and none of them held.** Stock offers no user-script hook, no `services-start` equivalent, and nothing else in `/opt/etc/init.d` that the firmware guarantees to run. Replacing this means repeating that search, so it is not a tidy-up job.
>
> **It does replace a working Download Master installation.** A real `S50downloadmaster` is 52,525 bytes and the app template is around 700, measured either side of an install 2026-09-07. Harmless for the documented setup, where Download Master is installed and then left alone; not harmless for someone who actually downloads with it. [README.md, Enabling prerequisites](README.md#41-enabling-prerequisites) says so, without going into how.
>
> Reinstalling or updating Download Master restores the original and removes the app boot persistence with it, so the two overwrite each other in both directions. Anything that re-runs the installer needs the watchdog re-deployed afterwards.
>
> Separately in the app's favour: Download Master running alongside a VPN set to start at boot has been observed to hang the tunnel and the router startup outright.
>
> **Keep this low-key in user-facing text.** Describe the requirement and the consequence, not the mechanism - see the working agreement in `.claude/CONTEXT.md`.

The deployed copy is LF-terminated: the repo template `scripts/S50downloadmaster-TEMPLATE.sh` is CRLF, and a CRLF shebang makes the router's kernel refuse to exec it. `test/unit/s50_template_test.dart` fails if the two drift apart.

#### 7.4.1. <a name='the-routers-service-queue-and-how-it-wedges'></a>The router's service queue, and how it wedges

**In one paragraph.** The app changes nothing on a router by itself. Everything it does - enabling a tunnel, applying a device assignment, changing the default connection - is a request for the firmware to restart one of its own services, and the firmware takes those requests through a queue. That queue can jam. When it does, the router stops acting on anything it is told while still reporting success, so the app appears to work perfectly and changes nothing at all. This section is how that happens, how to recognise it, and what `lib/router_service_queue.dart` does about it.

**Why it is worth a section of its own.** A jammed queue is the most misleading failure this project has met. Nothing errors. The app says the tunnel is up, the logs read normally, and every command appears to succeed - while the router quietly discards all of it, including a request to reboot. The first time it happened it took ninety minutes and a power cycle, and the cause was invisible until someone thought to read one NVRAM key.

The mechanism, then the trap, then what the app does.

The router runs one service action at a time, and it uses a single NVRAM key as the whole of its bookkeeping.

Every `service <name>` call goes through `notify_rc`. It writes what it is doing into `rc_service`, writes a pid into `rc_service_pid`, and clears both when the action finishes. A later call that finds `rc_service` already set waits for it - `rc_service: waitting "<name>" via ...` - and after 15 seconds gives up and **throws itself away**: `rc_service: skip the event: <name>`.

A short wait is ordinary. The key is doing its job, and the second call runs a moment later.

**A service that never finishes is the problem.** It never clears the key, so every event sent to the router from then on is discarded, silently, for as long as the router stays up.

Measured 2026-09-10. `service restart_vpnc` hung at 17:40:25 and the router spent ninety minutes discarding everything sent to it:

- Four watchdog reconfigures fetched a PIA token, registered a key and wrote a complete tunnel config that nothing acted on. Each ended `wgc1 did not come up after reconfiguration`.
- The app reported `router command failed (exit 1)` with no hint as to why.
- A `reboot` request was discarded too. The web interface said the router was rebooting; it was not. **A power cycle was the only way out.**
- After the power cycle the key was empty at boot and cleared itself normally from then on, so this is a wedge rather than how the firmware behaves.

**Telling a wedge from ordinary work is the hard part.**

Clearing the key by hand fixes it. The difficulty is knowing when to: clearing a key that a running service still needs is the same mistake in the other direction.

**The obvious test does not work.** `rc_service_pid` looks like it answers "is it still working?" and it does not. It names `notify_rc`, the process that puts the job in the queue and then exits immediately. The job itself runs somewhere else. So within about a second of **every** call, finished or not, the pid names a process that is gone.

Measured 2026-09-12: an eighteen-step hardware run logged `cleared stale rc_service marker` after every single service call, because the app was reading the key its own call had just set, finding the pid gone, and calling it a ghost. Two things followed from that. The step meant to wait for a call to finish returned in about a second without waiting for anything. And the warning fired so often that it stopped meaning anything, which is the surest way to miss the one time it is real.

**So the app asks a different question: has anything changed?** A service that is genuinely working clears its own key when it finishes. One that has hung never will. Time is the only honest signal left.

**What the app does**, in `lib/router_service_queue.dart`:

| Situation | What happens |
| --- | --- |
| The key is empty | Carry on. This is the normal case. |
| The key is set, and clears within 10 seconds | Wait for it. Something was running and it finished. Nothing is cleared and nothing is logged. |
| The key CHANGES while being watched | The queue is moving, so it is working. The ten seconds start again from the new value. |
| The same key sits unchanged for 10 seconds, pid gone | A ghost. Clear it, warn in the app log, and write the detail to the router's syslog. |
| The key is set and its pid really is alive, past the timeout | `RouterServiceWedgedException`. The app cannot fix this one, so it names the service and says to power cycle. Rare, because of the pid behaviour above. |

Ten seconds is longer than any service this app issues takes, and the wedge it guards against lasted ninety minutes - so waiting costs nothing and guessing costs everything.

The check runs **before** each service call as well as after, because a wedge clears for one call only: that call sets the key again, and the next one waits on whatever it left behind.

Related, and the same kind of mistake: an interface seen up ONCE is not up. The app reported "wgc1 enabled" a second after `restart_vpnc` because it caught the interface mid-restart, then ran the deploy script against a tunnel on its way back down. Two consecutive sightings are required.

Full evidence in `.claude/testing/runsheets/2026-09-10_rc-service-stuck-runsheet.md`.

#### 7.4.2. <a name='the-second-init-script-and-how-both-are-made-rec'></a>The second init script, and how both are made recoverable

`S50asuslighttpd` sits beside `S50downloadmaster` in `/opt/etc/init.d` and is run by the same triggers - at boot, and again on **every VPN up or down**. It contains `sleep` calls, and with a VPN set to start at boot they stall the boot until the tunnel is disabled by hand. Nothing in it is wanted here, so a watchdog deploy replaces it with a stub that returns immediately whatever trigger it is given (`scripts/S50asuslighttpd-TEMPLATE.sh`, embedded as `kS50AsusLighttpdTemplate`, chmod 700).

Both scripts are copied to `<path>.old` before the app writes over them, so a router can be returned to how it was found - and so the uninstall feature has something to rename back. The copy is guarded three ways, and each guard is load-bearing:

| Guard | Why |
| --- | --- |
| the file must exist | an empty `.old` would later be restored over a working setup |
| `.old` must not already exist | a second deploy would overwrite a good backup |
| the file must not already be the app's | otherwise the app's own copy is saved as though it were the router's; if `.old` is missing by then the original is already gone, and a false backup is worse than none |

The third test is a string match: `REPLACEMENT START` for `S50downloadmaster`, `auto-generated by cfg-pia-wg` for the stub. Taking the backup is best-effort - a router that will not take the copy still gets a working watchdog, because failing the deploy over a backup would trade the feature for the ability to undo it.

The stub is rewritten on every deploy rather than once, so a firmware update that restores the original is undone the next time a watchdog is deployed.

Every write of `S50downloadmaster` goes through the same check (ID-785). A write that adds a schedule takes the backup first when the file isn't already the app's, and a write that only takes a slot's lines out writes nothing to a file that isn't the app's, since none of the app's lines are in it. Until 2026-12-12 a watchdog DELETE or DISABLE, or the clean-up after a failed deploy, rewrote the file whatever it was: run on a router whose own script had been put back by an uninstall, it wrote the app's hook over it with no `.old`, and the next uninstall, finding the app's header and no backup, deleted it. That is how a router lost its `S50downloadmaster` on 2026-11-30.

The app can put all of this back. SETTINGS carries an uninstall that restores each script from its `.old` copy and deletes `/jffs/cfg-pia-wg` - in that order, so a failure at the last step still leaves a router that boots the way it originally did. Where no `.old` exists the app's own copy is removed rather than left behind, and the confirmation says which of the two happened for each script. The cron schedules and every NVRAM key the app wrote go with it. **The tunnels are deliberately untouched**: the `wgcN_*` keys and the profiles belong to the user, and the Manage screen's DELETE is what removes those.

#### 7.4.3. <a name='what-an-uninstall-leaves-behind'></a>What an uninstall leaves behind

The uninstall in SETTINGS removes the app from the router, not the user's VPNs. It restores both boot scripts from their `.old` copies, removes every watchdog `cru` entry, unsets the fifteen NVRAM keys the app writes, and deletes `/jffs/cfg-pia-wg`. Tunnel configuration (`wgcN_*`) is deliberately untouched: the tunnels keep working and stay manageable from the router's own web interface.

> [!NOTE]
> **A disabled default connection does NOT block traffic.** Observed 2026-09-10 with the app fully uninstalled including its NVRAM settings, the router rebooted, the default connection set to wgc5, wgc5 DISABLED, no other WireGuard client enabled, and every device assigned to that disabled slot: LAN traffic left via the WAN rather than being blocked. The default connection names where unassigned traffic SHOULD go; it is not a kill switch, and stock has none - see [What happens when the tunnel drops](#what-happens-when-the-tunnel-drops) for what fail-closed behaviour actually takes, and [Email alerting](#email-alerting) for how the app words it. A user who wants fail-closed behaviour needs the default connection pointed at a tunnel that is actually up.

Both replacement scripts carry `# <name> - auto-generated by cfg-pia-wg; *do* *not* edit.` as their second line, and the uninstall will not delete a file without it. That header was added to `S50downloadmaster` in 428: it had been recognised by its REPLACEMENT markers, which the restored original does not carry either - so a SECOND uninstall saw a file it did not recognise and deleted the router's own script. Reported 2026-09-10.

### 7.5. <a name='usb-storage-for-download-master'></a>USB storage for Download Master

Stock has no user-script hook of its own, so the app takes over an init script that Download Master installs (see "The boot hook, and why it is Download Master"). Download Master in turn installs onto a USB stick, which makes the stick's filesystem a prerequisite of the whole boot-persistence mechanism.

Download Master writes `asusware.arm` and `Download2` to the root of the partition, so it has to be writable with a few hundred MB free.

| Format | Supported | Notes |
| --- | :-: | --- |
| **ext4** | yes | No file-size cap, native Unix permissions for the package install. Technically the best, but it cannot be made on the router |
| ext2 / ext3 | yes | Fine; 8 GB file-size cap |
| **NTFS** | yes | **Recommended in the README.** Read and write both supported, and it is the one format here that both Windows and the router's own Format tool can create |
| FAT32 | yes | Mounts, but the 4 GB file-size cap is a problem for large downloads |
| FAT16 | yes | 2 GB limit, avoid |
| HFS+ | partial | ASUS marks it with an undefined asterisk; treat as read-only |
| **exFAT** | **NO** | **Will not mount.** The most common failure by a distance: any modern stick over 32 GB that Windows formatted is exFAT by default |

**A single primary partition on an MBR table.** ASUSWRT's `fdisk` cannot create or edit GPT, and the installer has a long history of not offering a target that is not the first partition. OS-encrypted volumes (BitLocker, FileVault) are not supported.

The router's own Format tool only offers NTFS, FAT and HFS, so an ext4 partition has to be made elsewhere - `parted` and `mkfs.ext4` on Linux, or a partition tool such as MiniTool Partition Wizard on Windows.

Authoritative source: [ASUS Plug-n-Share Disks Compatibility List](https://www.asus.com/us/support/faq/1047043/).

### 7.6. <a name='watchdog-nvram-fields'></a>Watchdog NVRAM fields

All watchdog configuration is stored on your router's NVRAM. Defaults are as follows:

```bash
# slot specific
wgcN_wd_check_interval=5
wgcN_wd_email_enabled=0
wgcN_wd_email_from=
wgcN_wd_email_lang=en            # the language of this watchdog's emails: one of the codes in kAppLanguages, such as en or zh_Hant
wgcN_wd_email_subject=cfg-pia-wg alert
wgcN_wd_email_to=
wgcN_wd_primary_ip=8.8.8.8
wgcN_wd_secondary_ip=1.1.1.1
wgcN_wd_smtp_pass=
wgcN_wd_smtp_server=
wgcN_wd_smtp_user=
# global (the NVRAM field reference describes each of these)
cfg_pia_wg_password=
cfg_pia_wg_user=
cfg_pia_wg_sdate=
cfg_pia_wg_reconfig_ok=0
cfg_pia_wg_reconfig_fail=0
```

(where `N` is the slot number 1-5)

### 7.7. <a name='sample-cfg-pia-wg-output'></a>Sample `cfg-pia-wg` output

Standalone configuration file, suitable for importing into various WireGuard clients/routers:

```none
[Interface]
PrivateKey = <freshly generated private key>
Address    = <client IP/32 assigned by PIA>
DNS        = 9.9.9.9, 149.112.112.112
MTU        = 1420

[Peer]
PublicKey           = <server public key from PIA>
Endpoint            = <server IP:port from PIA>
PersistentKeepalive = 25
AllowedIPs          = 0.0.0.0/0
```

### 7.8. <a name='curl-refuses-to-run-from-cron'></a>`curl` polices who calls it and what it fetches

Two separate checks, both silent, both in the same binary. The caller check came first; the URL check was measured on 2026-09-19 while testing encrypted DNS for the watchdog.

#### 7.8.1. <a name='the-url-check'></a>The URL check

`/usr/sbin/curl` **refuses any URL whose host is an IP literal**, and the refusal is as quiet as the caller one: exit status 0, no output at all, nothing on stderr, with the only trace a line in `/jffs/curllst` reading `Invalid DL URL(<address>)`. It applies to `--doh-url` as well as to the request URL, which is how it was found.

Measured 2026-09-19, stock firmware, curl 7.84.0:

| Command | Result | `/jffs/curllst` |
| --- | --- | --- |
| `curl https://serverlist.piaservers.net/...` | `http=200` | nothing |
| `curl --doh-url https://1.1.1.2/dns-query https://example.com` | *(no output)* | `Invalid DL URL(1.1.1.2)` |
| `curl https://1.1.1.2/` | *(no output)* | `Invalid DL URL(1.1.1.2)` |
| `curl --doh-url https://dns.quad9.net/dns-query https://example.com` | `http=200` | nothing |
| `curl --doh-url https://security.cloudflare-dns.com/dns-query --resolve security.cloudflare-dns.com:443:1.1.1.2 https://example.com` | `http=200` | nothing |

The last row is the one that matters, and it is the pattern the watchdog already uses for `addKey`: **a hostname in the URL, with `--resolve` supplying the address.** That satisfies the check while still sending the request to an address of the app's choosing.

> [!CAUTION]
> **Retracted 2026-09-30: `--doh-url` does nothing at all on this `curl`.** The rows above were read as "the lookup went over DoH" because the downloads succeeded, and a download succeeds just as well over ordinary DNS. There was no negative control. MRL-8 supplied one: with the router's resolvers routed into a dead tunnel, the "encrypted" lookups failed exactly as ordinary ones did. Then, on stock (curl 7.84) and Merlin (curl 8.17) alike, `--doh-url https://nothing.invalid/dns-query --resolve nothing.invalid:443:127.0.0.1` - a DoH server that cannot answer - still fetched the page (`301`, exit 0). So from ID-076 (build 454 (2026-09-19)) to build 476 (2026-09-30), every lookup the watchdog logged as encrypted was ordinary DNS.
>
> Since build 477 (2026-09-30) (ID-307) the watchdog does the lookup itself: an RFC 8484 DNS query POSTed with `curl --data-binary` to the DoH server's hostname, `--resolve` pinning it to the address on the form - this request shape was measured working on stock 2026-09-30 - and the binary answer read with `openssl base64 -A` and `awk`, because stock has no `hexdump`, `od` or `xxd`. The address found goes to the real request as `--resolve`. Proved on stock the same day both ways round: with the DoH server pointed at nothing, every lookup was logged as failed and done in the clear; with all of the router's ordinary DNS blocked on the WAN (ports 53 and 853), every PIA name and the SMTP host were still found.

If ASUS ever extend the check to `--resolve`, or to hostnames the firmware does not recognise, the escape hatch is to install our own `curl` beside `jq` and `mailsend-go` - recorded as a BACKLOG FTR, not built, because it means shipping and maintaining a TLS stack.

#### 7.8.2. <a name='the-caller-check'></a>The caller check

`/usr/sbin/curl` on stock ASUS firmware inspects its own process ancestry at startup and **refuses to run if `crond` appears anywhere in the chain**. The rejection is silent in every way that matters: exit status 0, no HTTP status, no response body, and nothing on stderr. The only trace is a line in `/jffs/curllst`.

Measured 2026-09-09, stock firmware, curl 7.84.0. Identical command, one minute apart, from a cron job that ran the same script three ways:

| Caller | `%{http_code} exit=%{exitcode}` | `/jffs/curllst` |
| --- | --- | --- |
| `crond` -> `sh -c script` -> `curl` | *(empty)* | `Invalid caller(crond)` |
| `crond` -> `sh script` -> detached child reparented to init -> `curl` | `200 exit=0` | ancestry ends at `/sbin/init`, no rejection |
| `crond` -> `sh -c script` -> busybox `wget` | `rc=0` | not logged |

The consequence is that **a watchdog invoked directly by cron can never fetch a PIA token**, and therefore can never reconfigure a tunnel by itself. Every successful reconfigure observed before this was found came from the app running the script over SSH, where the parent is `dropbear`.

The fix is at the top of `watchdog_wgcN.sh`. A run with no argument, which is how cron invokes it, re-execs itself with the argument `detached`, backgrounds that copy and exits immediately. The child waits for its `PPid` to become 1 - the parent exiting is what reparents it to init - and then continues with `RUNMODE` set back to `cron`, so nothing downstream knows the difference. A `deploy` run, which is the app running the script over SSH, is not detached: its ancestry is fine, and detaching it would throw away the output the app shows the user. Nor is a `foreground` run, which is a cron check that stays attached, for tests and for running it by hand over SSH: without it the script returns at once and the log is read before anything is in it, which is what failed every rung of BRK-6 on 2026-09-20 (ID-199).

`exit 0` with no status, no body and no stderr is this failure and nothing else, and the watchdog's token-fetch error message reports all three. Seeing that combination again means the detach has stopped working.

> [!WARNING]
> `/jffs/curllst` is world-readable (mode 666), survives reboots, and records **the full command line** of every `curl` invocation. It is rotated to `/jffs/curllst.1`. There is no way to disable it. Until build 487 (2026-10-01) that included the `-u <user>:<password>` of the PIA token request; since then the login goes to `curl` on stdin as a config (`-K -`, from a here-document, because `printf` and `echo` are programs on stock rather than shell builtins and their arguments would show in `ps`), and curllst holds only `-K -` (measured 2026-10-01). The watchdog still empties it (`echo -n > /jffs/curllst`) after every `curl`, on the success paths and in `abort()`. Never paste this file anywhere without redacting it.

### 7.9. <a name='scripts-that-check-themselves'></a>Scripts that check themselves

On 2026-10-29 an update from ABOUT left `watchdog_wgc5.sh` at 7,940 of its 49 KB. The app wrote it in pieces straight over the live file, the SSH connection dropped after the second piece, and the size check that caught it could only throw, with the damaged file already in place. Cron ran it every five minutes. The detached copy stopped at a syntax error before its first log line, its output went to `/dev/null`, and its header still named build 553 (2026-10-29), so ABOUT called it current. Nothing said anything for a day. Since build 554 (2026-11-01) (ID-482 to ID-488):

- **Written beside, then renamed over.** Every file the app puts on the router (`writeRouterFile`, `lib/router_script_integrity.dart`) goes in pieces to `<path>.new.<8 hex>`, unique per write so two phones can't add to each other's. Its size and last line are checked, then `chmod ... && mv -f` puts it in place, one step on one filesystem. A failed write leaves the old file, whole, and the error says so. A run of the old script in progress keeps reading the file it opened. Leftovers of failed writes go with the next successful write to that path.
- **A last line to check.** Each watchdog script ends `# end of watchdog_wgcN.sh`, and `guard.sh` `# end of guard.sh`. Each compares its own last line with that before anything else. The watchdog's check is about 2.4 KB in; it logs a red `ERROR` line to the router log and its own log there, so it is said however early the cut. The rest (the fault record for the app and the email) is done before about 6.5 KB on stock and 7.2 KB on Merlin in Spanish, and sooner in English (measured 2026-12-24), so a cut the size of 2026-10-29's gets all of it; a test holds every language on both below 7,940 bytes. Arabic first came to 10,949 bytes there, so `compactLetters` writes a run of letters from one alphabet once and the script's `u8` spells it out again; the router's own awk gave every Arabic, Russian and Japanese email string back exactly (2026-12-27, one run each). The comments of that part are left out of the script to keep it short. In build 626 (2026-12-23) a Spanish script reached the email only after about 17 KB, so a cut like that one would have been logged and not emailed. A cut before the check itself is caught only by the app and by `check-claims.sh`.
- **Errors are kept.** The detached run and the deploy run send their stderr to `/tmp/watchdog_wgcN.err.<pid>`; `guard.sh` to `/tmp/cfg-pia-wg-guard.err.<pid>`; the boot script to `/tmp/cfg-pia-wg-boot.err.<pid>`. An empty file is removed on the way out. The next watchdog run reports each one whose process has finished, as a red `ERROR` line, claiming the guard's and the boot script's with a rename so only one watchdog reports them. The redirect is inside the process, so it adds nothing to the ancestry the cron detach is about (7.8).
- **Fault email.** By the slot's own settings when its alerts are on, spaced by the backoff ladder (7.1.1) in `/tmp/watchdog_fault_wgcN`, which a run with no fault removes. It looks the mail server up with ordinary DNS, because the encrypted lookup is further down the script. A fault of `guard.sh` or the boot script emails through each slot with a pinned device, each by its own settings: the guard runs `watchdog_wgcN.sh fault "<sentence>" <kind> <details>`, which only emails, and says that kind of fault in the slot's own email language, or the sentence as it is for a kind it doesn't know. The last fault is kept in `/tmp/watchdog_lastfault_wgcN` for the app.
- **The app reads it.** At the first connection to each router in a run of the app, one command reads every script's size, header and last line, every watchdog cron entry with no script, and every last fault (`kScriptHealthCommand`). A damaged or missing script is a red line in both logs. In a paid version the app then replaces every watchdog script and `guard.sh` that is damaged or older than the app, never one that is only newer, and says so in a snackbar. What it can't fix is a red banner on the main menu that opens ABOUT. ABOUT shows a damaged script in red with UPDATE offered, holds the screen while it writes, and logs the result in both logs. A router log line the router can't take is kept and written at the next connection, with the time it happened. A script from before build 554 (2026-11-01) has no last line to check, so it reads as older, not damaged.
- **Within a build, by its code (ID-839).** A build in progress keeps its number through many binaries, so the build in a header can't tell them apart: on 2026-12-11 a router kept the guard an earlier binary of build 607 (2026-12-11) wrote on 2026-12-03, without ID-823's record, and ABOUT offered no update, as it compares the same label. `guard.sh`'s and each watchdog script's header now ends with a fingerprint of the binary's code, after the `;` that ends the version (`[0a1b2c3d]`, `script_fingerprint.dart`), and the check also replaces a script of the app's own build whose fingerprint differs or is missing. The guard's is taken from its template; a watchdog's from the script built with fixed settings for the router's firmware, so it is the same for every slot and setting. A newer build's is still never replaced. Released builds always change number, so this is for development and testing, where a test otherwise runs an old script.
- **The widget.** The widget's read also reads `cru l` and each watchdog script's header and last line, and a broken watchdog shows on its tunnel's row. The read is `widget-read.sh`, which the key's `command="…"` runs, and the app rewrites the script on every connection when it differs from its own version (ID-467, below), so a change to the read reaches every router at the app's next connection with no GENERATE. From build 555 (2026-11-01) (ID-488) to build 564 (2026-11-05) the read sat inline in each key's line, and a key made before 554 showed nothing broken until GENERATE; since 564 a phone's next connection moves its own key line to the short form, which runs the script.

---

## 8. <a name='network-traffic'></a>Network traffic

Every connection the app and its router-side watchdog make, with illustrative, not real, IP addresses. The first says which path each takes: only on your home network, inside a WireGuard tunnel, or straight out your internet connection. The second lists every connection by number, with what it is for. Each has a dark version, which GitHub shows in its dark theme.

Both are generated: to change one, edit `scripts/network-traffic-representative.py` or `scripts/network-traffic-logical.py`, run it, then run `scripts/svg-dark-variant.py` on the result so the dark version follows.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./images/network-traffic-(representative)-dark.svg">
  <img src="./images/network-traffic-(representative).svg" alt="Representative network traffic flow: which connections stay on the home network, which go inside the WireGuard tunnel, and which go straight out the internet connection">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./images/network-traffic-(logical)-dark.svg">
  <img src="./images/network-traffic-(logical).svg" alt="Logical network traffic flow: every connection the app and its watchdog make, numbered, with a table of what each is for">
</picture>

---

## 9. <a name='output-session-destruction'></a>Output & session destruction

Generated configuration data is managed via:

- **Ephemeral verification:** displayed on-screen inside a text viewport for visual validation.
- **Transient streaming:** shareable using Android's system share sheet (e.g., via "Save to Files" or encrypted side-channels).
- **Clipboard sanitisation:** tapping **COPY** invokes a 60-second timer that clears the clipboard storage space automatically.
- **Application exit:** all application exit paths flush credentials and scrub configs from memory before application shutdown.

### 9.1. <a name='offering-a-login-to-a-password-manager'></a>Offering a login to a password manager

Each login form asks the password manager to save its login only once the login is proven: PIA has accepted it, the router has, or a test email has been delivered. It does that with `TextInput.finishAutofillContext()`. Every login field sits in an `AutofillGroup` that cancels when it's disposed, so a form closed without proof offers nothing.

**On iOS, a form must let go of the keyboard before it asks.** iOS offers to save only when the login's fields leave the screen. Flutter's iOS engine removes the fields' hidden views when the save is asked for, then puts the focused field's view straight back (`triggerAutofillSave` in `FlutterTextInputPlugin.mm`). A form that stays on screen with a field still focused is therefore never offered, with no error anywhere. So each save point calls `FocusManager.instance.primaryFocus?.unfocus()` when the user submits, before the slow check runs. The autofill context survives the unfocus. Seen on an iPhone on 2026-11-08 (ID-441): STANDALONE and TEST EMAIL stay open and were never offered, and the router login dialog was offered only some of the time. All four were offered every time once they let go of the keyboard. Each save point's test checks that `TextInput.clearClient` comes before `TextInput.finishAutofillContext`.

**iOS also needs the app linked to its website.** `Runner.entitlements` names `webcredentials:www.exponentiallydigital.com`, and the website's `/.well-known/apple-app-site-association` names the app back by team and bundle ID (`app-store/apple-app-site-association`). Without both, iOS offers nothing at all. Saved logins are filed under that website. Filling a saved login from the Passwords key above the keyboard needs neither, which is why filling worked long before saving did.

---

## 10. <a name='the-home-screen-widget'></a>The home screen widget (ID-376)

Optional, on both firmwares, and the only part of the app that keeps a login. Nothing here exists until the user generates a key in SETTINGS; README 5.11 is the user-facing description, SECURITY.md "Data handling & privacy" states what is stored.

The rows name the devices pinned to each tunnel: on stock from `vpnc_dev_policy_list` ([6](#6-device-assignment-stock)), on Merlin from the `wgcN_*` slots and `vpndirector_rulelist` ([6.10](#device-assignment-on-merlin)), read in the same shapes (ID-570, ID-571, build 579 (2026-11-15)).

### 10.1. <a name='the-status-read'></a>The status read

One SSH round trip, `kWidgetStatusCommand` in `lib/widget_status_service.dart`, built the same way the device screen's read is ([3.2](#32-detail)): `nvram get` and file reads separated by an echoed marker, split on the way back, each new one added at the end so the earlier ones keep their places. The last three (ID-844) are the default connection: stock's `vpnc_default_wan`, and the LAN address and netmask that Merlin's whole-network rule is matched against. `lib/default_connection.dart` turns them into a slot, as it does for NETWORK and for PIA's login, so all three say the same about it, and the widget names the default connection on its row and in the compact line, where "guard holding 0 devices offline" was all a dead default connection got. It is deliberately one string, because it is also what the widget's restricted key runs - what the app reads with the user's own login and what the widget reads with its restricted key are the same command, so neither can drift into being more than the other.

Since ID-467 the key doesn't carry the read itself. The read lives in `/jffs/cfg-pia-wg/widget-read.sh`, and the key's restriction is `command="/bin/sh /jffs/cfg-pia-wg/widget-read.sh"`, so each key's line is about 210 characters, not 750. Measured 2026-11-04: the web interface's Authorized Keys box takes 2,999 characters, and four of the long lines filled 3,503, so no key could be added or changed on that page. The restriction is as strong as before: only root can change the script, and root can already change the keys. On every connection, paid or not, the app puts the script back as its version has it wherever a widget key uses it, and moves this phone's own line to the short form if it is still the long one; other phones' lines move when they next connect. UNINSTALL deletes the folder the script is in, so it takes every widget key off too, and the widgets stop until GENERATE is run again.

The marker is single-quoted (`echo '@@CFGPIAWG-WIDGET@@'`) rather than double-quoted, for one reason: until ID-467 the whole command was embedded inside the double quotes of `command="…"` in `authorized_keys`, and a double quote there would need escaping. `widgetKeyRestriction` escapes anyway, belt and braces, and a test asserts the real command survives that escaping with nothing unescaped.

What comes back feeds `buildWidgetStatus` (`lib/widget_status.dart`), which is pure: the tunnel rows, who is pinned to each, who the guard is therefore holding offline, and one of three badges. "Up" is the interface being present; "answering" additionally requires a handshake within `kAnsweringWithinSeconds`, the same 300 seconds ENABLE and the watchdog use, so the widget never calls a tunnel healthy that they would not.

### 10.2. <a name='the-key-and-what-it-can-do'></a>The key, and what it can do

Ed25519, generated on the device by `pinenacl` - already in the tree through `dartssh2`, which authenticates with keys but cannot generate one. The private seed is the only secret stored; the public half is derived from it on demand (`widgetKeyPairFromSeed`), so there are not two things to keep in step. Beside it are the router login name, without which SSH cannot connect, and the name GENERATE wrote in the key's comment (ID-991), which the popup shows; neither is a secret.

**REMOVE and UNINSTALL also delete the last status the widget showed** (ID-1270). `clearWidgetStatus` deletes every value read from the router and writes "Not checked" for the badge, because Android redraws a widget over the last one and words that were only deleted would stay. **Deleting the app from an iPhone does not delete the key, login and name:** on an iOS 27.3 Simulator on 2026-12-28 all three were read back by a reinstalled app, while the status in the app group and the app's files were gone (one run, with a second start before the deletion as its control).

Installed into **both** `sshd_authkeys` (NVRAM, so it survives a reboot) and `~/.ssh/authorized_keys` (the live file Dropbear reads, so it works at once) - measured 2026-10-12 to be newline-joined and to match line for line. Writing one and trusting something else to propagate it is exactly the assumption the second guard layer's own bug (ID-377) turns on, so this writes both. Everything that is not the widget's own line is carried through byte for byte; the line is recognised by its comment, which starts `cfg-pia-wg-widget`, rather than by parsing options the app did not write. Since ID-991 a new key's comment goes on to name the device, `cfg-pia-wg-widget Kitchen tablet` (`widgetKeyComment`, from `loadDeviceName`), so the keys can be told apart on the router's web page after a phone is lost. The name is Android's device name (`Settings.Global`, no permission), and on iOS `UIDevice.name`, which gives only "iPhone" or "iPad" unless Apple grants the `user-assigned-device-name` entitlement. It's cut to letters, digits, spaces, `.`, `_` and `-`, at most 30 characters, and goes to neither log; when nothing of it can be read, the comment names the kind of device and the day, as ID-940 had it. ID-940 left the name out because the web page shows it to anyone who opens it, and Andrew chose the name on 2026-12-21: the page is behind the router's login. Every test for a widget's line reads the start of the comment, so keys from before are still found. An app older than that looks for the bare comment at the line's end: its REMOVE leaves the new ones and doesn't say so.

`dartssh2` can only authenticate from a PEM, so the stored seed is serialised to `openssh-key-v1` on the fly (`openSshPrivateKeyPem`). That format is written by hand here; it was checked against real `ssh-keygen -y`, which derived identical key material from it.

**What the restriction buys, measured on stock, Dropbear v2022.82, 2026-10-12:** another command refused; reaching a second host through the router refused; opening a forwarded listening port refused. The first two were measured in-session, the third by the maintainer independently. The check that proves the third unattended is ID-378 and has not yet passed on hardware - until it does, that leg rests on a one-off measurement, which is why SECURITY.md says so rather than claiming more.

### 10.3. <a name='refreshing-and-the-two-rules-it-keeps'></a>Refreshing, and the two rules it keeps

WorkManager, 15 minutes, which is Android's floor and not a preference. `refreshWidgetStatus` (`lib/widget_refresh.dart`) holds every decision and takes every dependency as a seam, so the decisions are tested without a router; the plugin glue around it is thin and untested for the same reason `pushWidgetStatus` is.

Two rules it keeps that the app's own screens do not, both because nobody is watching:

1. **A recorded host key is required, not optional.** `openSshClient` records an unknown key on first use and tells the user it did, which is reasonable with a person present to read it. A background refresh refuses to connect at all until an ordinary connection in the app has recorded one. A background job must not be the thing that decides to trust a router it has never seen. A saved fingerprint that can't be read refuses the connection, in the app and here, since reading it as none would trust whatever answered (ID-1181).
2. **Failure is silent, but not invisible.** Off the home network the connection simply fails: no notification, nothing to dismiss, no hurried retry. The last good reading stays on the widget and the footer gains the time the attempt failed, and why: "could not reach the router" when it tried, "could not refresh: open the app" when it could not try (no address, no login, no recorded host key, or a host key that has changed), and "refresh failed" for any other fault, which is caught rather than left to kill the worker. The only exit that writes nothing is no key at all, because that widget was never promised a refresh. The first build of this said nothing at all on failure, which made "tried and could not reach the router" indistinguishable from "never tried", on a phone, with no way to tell them apart (2026-10-12).

**The refresh button does not use `home_widget`'s background channel.** It did at first. That channel queues every tap under one fixed name with `ExistingWorkPolicy.APPEND`, so each tap waits on the one before it, and once any one fails, every tap queued after it fails too without running. On the emulator one tap had failed and fifteen more had failed behind it untried, and the button was dead for good. Now the button sends an explicit broadcast to `WidgetRefreshReceiver.kt`, which queues one run of the workmanager plugin's own worker, the same Dart entry point as the 15-minute refresh, under its own name with `KEEP`. A tap while one is queued or running is dropped, since it would read the same router a second later, and a failed run is finished, so it can never block the next tap. That was proved on the emulator by breaking the stored entry-point handle, seeing a tap fail, restoring it, and seeing the very next tap succeed. Until a key exists the button is drawn plain and opens the app instead, because there is nothing it could read with.

A tap that fails before any Dart runs - a stale handle, say - still leaves no footer, because the footer is written from Dart. The next tap is not affected by it, which was the bug.

**Two timing traps, both of which look like a broken feature:**

- A periodic task runs at the **end** of its first interval, not at registration, and Android may defer it further. So installing the key starts an immediate read as well, or the widget would sit unchanged for fifteen minutes or more and look dead.
- The handle WorkManager stores points at the Dart entry point of **the build that registered it**, and the refresh button runs through the same handle. After an app update a stale handle leaves a widget that looks perfectly healthy and never updates again. `main()` re-registers it at every start to prevent that; only a real update over the top proves it, which is test WGT-3.

### 10.4. <a name='what-the-kotlin-side-draws'></a>What the Kotlin side draws

Android widgets cannot be Flutter, so the two sizes are `RemoteViews` layouts driven by two `AppWidgetProvider`s under `android/app/src/main/kotlin/.../widget/`. They decide nothing: every string and every state is read from SharedPreferences, which `lib/widget_bridge.dart` writes through `home_widget`. The key names appear twice - `WidgetKeys.kt` on one side, `buildWidgetData` on the other - and a test asserts each one, because a drift between them draws a blank widget rather than failing.

Two things the providers must do that are easy to get wrong:

- **Resolve by fully-qualified name.** `home_widget` looks up a provider as `<applicationId>.<androidName>`, which misses a class in a subpackage; these live in `.widget`, so the Dart side passes `qualifiedAndroidName`. Without it, every update call silently asks Android for a class that does not exist.
- **Never show an age.** The footer is written once and nothing redraws it until the next push, so "checked 2 minutes ago" becomes a lie the moment refreshing stops. It carries a clock time instead, which stays true however stale the reading gets.

### 10.5. <a name='the-iphone-widgets'></a>The iPhone widgets

The same design, so nothing is decided twice (ID-438). Everything above 10.4 is shared Dart: the read, the key, the rules, and the strings. iOS widgets can't be Flutter either, so `ios/CfgPiaWgWidget/CfgPiaWgWidget.swift` draws the two sizes in SwiftUI, Tunnels (medium) and Summary (small), from the keys `home_widget` writes. It is an app extension, a second target built into the app, not a second app.

- **Shared through an app group,** `group.com.exponentiallydigital.cfgpiawg`, in both targets' entitlements; `pushWidgetStatus` names it before it writes. `test/unit/widget_ios_test.dart` holds the keys, the widget kinds, the group and the colours to the Dart side and to Android's.
- **Embedded before Thin Binary.** After it, Xcode reports a dependency cycle in a Flutter app.
- **Background refresh when iOS allows it (ID-424, ID-439).** A BGAppRefreshTask through workmanager_apple runs the same Dart refresh as Android's. iOS chooses when: on one iPhone over a day, 14 runs, none overnight, five about 16 minutes apart while the phone was in use. The app also reads the router as it opens and each time it comes back (`refreshWidgetOnOpen`), so a tap on the widget, which opens the app, brings it up to date.
- **Nothing while the phone is locked,** Andrew's choice, kept on 2026-10-26 after the measurement showed most background runs come while the phone is locked. The key keeps iOS's default protection, readable only while the phone is unlocked, and a refresh that finds it locked returns `locked` and writes nothing: the last reading stands, with no failure in the footer. Android doesn't do the same, also Andrew's choice (ID-470): it refreshes locked or not, so its widget is usually fresher.

---

## 11. <a name='build-provenance-the-about-screen'></a>Build provenance (the About screen)

`lib/screens/about_screen.dart` exists so a bug reportor can identify which binary is running. Displays the commit, branch/tag, CI run, build type, and install source.

### 11.1. <a name='the-channel'></a>The channel

`com.exponentiallydigital.pia_wireguard_cfga/build_info`, registered in `MainActivity.configureFlutterEngine` and answering a single method, `getBuildInfo`, with a flat `Map<String, String>`.

Everything is a `String` deliberately: a uniform map crosses `StandardMessageCodec` without mixed-type surprises and needs no per-key casting in `lib/build_info_service.dart`. Any field the host cannot determine comes back as the literal `unknown` rather than null.

`loadBuildInfo()` handles `MissingPluginException` and `PlatformException`, returning `BuildInfo.unknown()`. With `flutter test` no native side is registered, so every test takes that path.

### 11.2. <a name='where-each-field-comes-from'></a>Where each field comes from

| Field                                                                                                | Source                                                                                                                                  |
| ---------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `versionName`, `buildNumber`                                                                         | `PackageManager` at runtime (`longVersionCode` on API 28+)                                                                              |
| `installer`                                                                                          | `getInstallSourceInfo()` on API 30+, else `getInstallerPackageName()`; mapped to a friendly label, falling back to the raw package name |
| `buildType`                                                                                          | `BuildConfig.BUILD_TYPE` is AGP-generated; can be `debug`, `profile` (Flutter adds it) or `release`                                     |
| `cpuAbi`                                                                                             | `Build.SUPPORTED_ABIS[0]` is the *device's* preferred ABI, since `flutter build apk` ships a universal APK                              |
| `osVersion`                                                                                          | `RELEASE_OR_CODENAME` on API 30+, else `RELEASE`, plus `SDK_INT`                                                                        |
| `buildTimestamp`, `commitHash`, `commitDate`, `gitBranch`, `runnerId`, `compileSdk`, `kotlinVersion` | `BuildConfig`, injected by `android/app/build.gradle.kts` at configuration time                                                         |

### 11.3. <a name='gradle-side-notes'></a>Gradle-side notes

`buildFeatures { buildConfig = true }` is required, AGP 8+ defaults it to `false`, and AGP 9 removed the `android.defaults.buildfeatures.buildconfig` escape hatch. Once enabled, AGP generates `DEBUG`, `APPLICATION_ID`, `BUILD_TYPE`, `VERSION_CODE` and `VERSION_NAME` itself; only the seven custom fields are declared by hand.

- **git** runs through `providers.exec` (a raw `ProcessBuilder` would be a configuration-cache violation) as `git -C <android/>`, so it never depends on the daemon's working directory. Every failure path: git absent from `PATH`, no `.git` in a source tarball, degrades to `unknown` instead of failing the build.
- **`gitBranch`** prefers `GITHUB_REF_NAME` and rejects a literal `HEAD` from the git fallback: `release.yml` triggers on tag pushes, which leaves a detached HEAD where `rev-parse --abbrev-ref` returns `HEAD`, never the tag.
- **`buildTimestamp`** is wall-clock at configuration time, which means `GenerateBuildConfig` is never up to date and every build recompiles and repackages the app module. That is an accepted trade for exact build provenance; `GIT_COMMIT_DATE` is delivered alongside it as a reproducible cross-check.
- **`kotlinVersion`** comes from `getKotlinPluginVersion()`, falling back to `KotlinBasePlugin.pluginVersion`. The Kotlin plugin is deliberately *not* added to the app's `plugins {}` block as Flutter's Gradle plugin applies it, and declaring it again makes Flutter log an AGP-9 migration warning at error level on every build.
- **`buildConfigField`'s value is emitted verbatim** into `BuildConfig.java`, so `javaStringLiteral()` escapes every string. These values come from git and the environment: a branch named `foo"bar` would otherwise produce uncompilable generated Java.
- No new dependencies, so the STRICT `gradle.lockfile` set is untouched. This is also why the Kotlin side hand-rolls the `longVersionCode` branch rather than using `androidx.core`'s `PackageInfoCompat`.

### 11.4. <a name='gnu-licence-text'></a>GNU licence text

`lib/license_text.dart` holds `./LICENSE` a verbatim raw-string constant, generated at development time, not loaded at runtime and not registered as an asset.

## 12. <a name='appendix-readings-that-were-superseded'></a>Appendix: readings that were superseded

Each entry below was believed, written down, and then measured to be wrong. They are kept together here because a wrong idea that fits the evidence is a reasonable one to have twice: the one-line retraction where the idea would occur stops it being re-adopted, and this is the working behind it. **Nothing in this appendix describes how the app behaves.**

### 12.1. <a name='the-two-cost-model-for-applying-an-assignment'></a>The two-cost model for applying an assignment

Retracted in [Assigning a device with no DHCP reservation creates one](#assigning-a-device-with-no-dhcp-reservation-crea).

The belief, from watching the WebUI apply assignments in 2026-09-06 and -07: applying an assignment cost one of two very different amounts, and which one depended on the device.

- **Device already has a DHCP reservation:** `stop_vpnc` / `restart_vpnc_dev_policy` / `restart_vpnc`. VPN routing bounces for assigned devices, everything else untouched. Cheap.
- **Device has no reservation:** the firmware creates one, which drags in `restart_net_and_phy` - every switch port bounces, downstream routers and APs drop with everything behind them, and the WAN re-leases. Expensive, and it hits devices that have nothing to do with the assignment.

The design that followed was to offer reserved devices as the ordinary case and treat "create a reservation for this device" as a separate, explicitly confirmed action that warned the whole network would drop for a minute. `restart_default_wan`, used by "apply to all devices", was measured as harmless alongside it - it dropped nothing during that run, which later measurement of the default-connection change contradicts.

**What killed it, 2026-09-08.** Writing the reservation and the policy record and then calling only `restart_dnsmasq` and `restart_vpnc_dev_policy` applied the assignment with **nothing bouncing** - the WAN address unchanged, no `restart_net_and_phy` in the syslog, and a wired SSH session that did not drop. The expensive branch was never a property of creating a reservation. It was a property of how the WebUI chooses to apply one, and the app is not obliged to copy it.

**A second, independent signal said the same thing.** A day of syslog was searched for the Broadcom multicast-snooping error `bcm_mcast_netlink_process_snoop_cfg,884: interface N could not be found`. It appears in three bursts of around 120 lines each, and every burst follows a `restart_net_and_phy` within ten seconds. Nothing else provokes it: `restart_vpnc`, `stop_vpnc`, `restart_vpnc_dev_policy` alone, `restart_default_wan`, `restart_wgs` and `restart_firewall` all ran repeatedly in the same log and produced none. The heavy call tears down every network device at once, so `mcpd` retries its snooping config against interface indexes that no longer exist until the rebuild settles. This is an ASUS defect and not one the app can repair, but the app never triggers it, because the light pair does not rebuild the network stack. The number in the message is a kernel `ifindex`, never reused within a boot and reset on reboot; it identifies nothing the app owns and needs no handling.

### 12.2. <a name='placeholder-records-in-the-policy-list'></a>Placeholder records in the policy list

Retracted in [A record being present does not mean the device is assigned](#how-a-change-is-written) and in [The starting state, before any VPN exists](#the-starting-state-before-any-vpn-exists).

A freshly rebuilt router that had never had a `wgc` slot configured was found on 2026-09-06 with a `vpnc_dev_policy_list` already holding one `0>IP>>0>` record per **reserved** device, and none for any unreserved one. Two readings were offered for that, a week apart:

1. The firmware seeds a disabled placeholder for every device holding a DHCP reservation.
2. The records are not placeholders at all but **devices bound to the Internet connection**, index `0` being the WAN. That fits the WebUI, where "Internet Connection" is itself an entry in the server list, and its device list held exactly those four reserved devices, ticked.

**Both are wrong, 2026-09-08.** A router with **nine DHCP reservations and a completely empty `vpnc_dev_policy_list`** was captured. The firmware seeds nothing. Those records were left behind by assignments that had been made and undone, and the correlation with reservations was a coincidence of which devices had been experimented on.

The rule the app depends on survived both readings unchanged, which is why nothing downstream had to move: index `0` says unassigned-from-a-VPN whichever story is true, so the app reads the index and never mere presence in the list. What did change is the expectation of the empty case. An untouched router has **no records at all**, so the screen has to render "every device is on the default connection" from an empty string rather than from a list of zeros.

### 12.3. <a name='the-guards-rules-added-at-boot-stay'></a>The guard's rules, added at boot, stay

Retracted in [Device assignment on Merlin](#device-assignment-on-merlin), "The WAN coming up clears every rule".

The belief, from one boot's syslog on Merlin 388.13_0, 2026-11-14: rules the guard adds from `services-start` are in place before the WAN is up, and stay, so one line in that hook holds a pinned device from boot.

**What killed it, the same day.** They were in place for about nine seconds. A recorder sampling `ip rule show` every 5 s through a reboot found the guard's rules there 21 s after boot and gone at 31 s: `wan_up()` reaches `add_multi_routes()` (rc/wan.c), which runs `ip rule flush` after `services-start` has run, and Merlin puts back only its own rules. `check-claims.sh` KS-wgc1-stopped and KS-wgc1-disabled failed after the reboot. Merlin's source, read after the measurement, agreed.

A syslog shows what ran and in what order, not what was still true ten seconds later. The guard now puts its rules back as each tunnel starts and keeps a watch running after boot (ID-582), and `check-claims.sh` GUARD-merlin-start and TESTING's MRL-16 hold it to that.

---

**Links into the app (ID-882).** `https://www.exponentiallydigital.com/app/<screen>` opens a screen: the main menu, the eight screens of the drawer's list and the three under DNS, with `/app/` alone for the main menu (`lib/app_links.dart`). Android claims the path through an intent filter checked against the website's `assetlinks.json`, and iOS through the `applinks` entry checked against `apple-app-site-association`; Flutter hands the address to the app. A link opens its screen on top of what is showing and does nothing else, and anything not on the list is dropped. One that starts the app waits until the saved router address has been read, since a router screen fills its address in once, as it opens (ID-1284). A debug build is signed with another key, so it can't verify a link.

## 13. <a name='house-style'></a>Appendix: House style: what the app looks like

Every value here was read out of `lib/`, not designed on paper. It exists for two jobs: writing UI code that matches what is already there, and editing a screenshot - covering an address or a username - without the patch looking like a patch. The cross-reference at the end says which file to change when one of these needs to move.

**The whole app is monospace.** `buildAppTheme()` sets `fontFamily: 'monospace'` at the theme, so every label, heading, log line and button inherits it unless something overrides it, and nothing does. On Android that resolves to Roboto Mono. A screenshot patch in a proportional face will read as wrong immediately.

**The app is unconditionally dark.** There is no light theme and no system-theme switch.

### 13.1. The palette

All of it is `lib/app_colors.dart`. Nothing in a screen may inline a hex value (CONTEXT, "Colours").

| Constant | Hex | Where it is seen |
| --- | --- | --- |
| `kBg` | `#12141A` | The screen behind everything |
| `kSurface` | `#1A1D23` | The header bar, the drawer, every dialog |
| `kField` | `#1E2128` | Input fill, the slot list panel, a selected drawer row |
| `kBorder` | `#2E3240` | Input borders at rest, dividers |
| `kText` | `#E8EAF0` | Body text, input text, dialog titles |
| `kMuted` | `#8892A4` | Secondary text, helper text, input labels, CANCEL buttons |
| `kHint` | `#4A5268` | Placeholder text, and every disabled button - deliberately darker than `kMuted`, so a dead control never reads as a live CANCEL |
| `kHighlight` | `#00D4AA` | The house teal: the accent dot, focus rings, most actions, app-log lines |
| `kSecondary` | `#00A882` | The theme's secondary; rarely seen directly |
| `kError` | `#FF5C5C` | Destructive actions, error dialogs, error log lines, EXIT |
| `kWarn` | `#EF9F27` | Kill-switch badge, staged-change notes, the amber half of the watchdog log |
| `kOnPrimary` | `#12141A` | Text on a filled teal button |
| `kConfigBg` | `#0E1016` | Generated-config and log viewports - darker than the screen, so a panel reads as inset |
| `kWatchdogText` | `#B69CFF` | The watchdog's own lines in the router log |
| `kLinkIconColour` | `#BFB27C` | The two footer icons on HOME |
| `kFound` | `#F4CE1F` | What a log search found: tinted, and the one the reader is at outlined |

**Per-destination colours** (`kDestinationColours`), used by the main menu, the drawer and each screen's heading:

| Destination | Constant | Hex |
| --- | --- | --- |
| STANDALONE | `kHighlight` | `#00D4AA` |
| MANAGE | `kManageColour` | `#19B3EE` |
| WATCHDOG | `kWatchdogColour` | `#699CFC` |
| DEVICES | `kAssignColour` | `#A288FC` |
| NETWORK | `kNetworkColour` | `#E550FC` |
| DNS | `kDnsColour` | `#FD55AC` |
| ROUTER LOG | `kRouterLogColour` | `#FD932F` |
| APP LOG | `kAppLogColour` | `#F4CE1F` |
| SETTINGS | `kSettingsColour` | `#4EE11C` |
| ABOUT | `kAboutColour` | `#2EFAF3` |
| HELP | `kHelpColour` | `#FFC9A3` |
| EXIT | `kError` | `#FF5C5C` |

DNS has three screens of its own colour, `kDnsRowColours`: DNS SETTINGS takes `kDnsColour`, DNS STATUS `kDnsStatusColour` (`#FA54FC`) and DNS PATHS `kDnsRoutingColour` (`#A554FC`). SETTINGS gives each of its rows a colour too, `kSettingsRowColours`.

**Slot colours** (`kSlotColours`): each of the five VPN slots has one, and the label `wgc5:pia-aus_melbourne` takes it whole, region included, wherever it appears, in both logs too (`SlotText`, ID-515). wgc5 is lime `#BBDC17`, wgc4 pink `#FE7CE8`, wgc3 violet `#AC88FD`, wgc2 blue `#80B3FD` and wgc1 cyan `#19D7F9`.

**Slot-action verb colours** (`kSlotActionColours`), keyed by the button's label: CREATE and CREATE/EDIT `kWatchdogColour` blue, ENABLE `kHighlight` teal, EDIT `kManageColour` light blue, DISABLE `kAssignColour` violet, DELETE `kError` red, VIEW ROUTER WATCHDOG LOG `kRouterLogColour` orange (it was grey, which read as a disabled button, ID-168). A verb keeps the colour of the thing it acts on.

### 13.2. The type scale

Sizes are in logical pixels. Nothing uses Flutter's text theme; every style is written where it is used.

| Size | Weight | Used for |
| --- | --- | --- |
| 28 | normal | One thing only: the reboot progress percentage |
| 16 | w600 | The app name in the header; the device-assignment empty state |
| 15 | w700 | Filled buttons (theme), with `letterSpacing: 0.5` |
| 15 | normal | Dialog titles; the paywall's opening sentence (`height: 1.45`) |
| 14 | w700 | Main menu row labels |
| 14 | normal | Dialog titles that carry an icon |
| 13 | normal | Body text: dialog content, input text, list rows, most notes |
| 12 | w700 | Screen headings, with `letterSpacing: 1.5` (`ScreenHeading.style`) |
| 12 | normal | Helper text under inputs, secondary notes, small buttons |
| 11 | normal | Log lines, helper and caution text, version in the header |
| 10 | w600 | Slot badges, monospace |
| 10 | normal | The "by Exponentially Digital" line; licence text (`height: 1.4`) |
| 9 | normal | One thing only: the SHA-256 under a binary in the install dialog |

**Explanation text is grey on the screens where you set things, and teal on the two that only report** (Andrew, 2026-11-30, ID-789). DNS SETTINGS keeps the helper text of the rest of the app, `kMuted` at 12. DNS PATHS and DNS STATUS draw their notes, read times, file notes and section headings in the house teal (`kHighlight`), the notes at 12 (they were 11), the headings at 12 bold, and the lead sentence in `kText` at 13 with the teal rule at its left. The config and log boxes on DNS STATUS stay at 11, as log text does.

### 13.3. Controls

**Buttons are bordered and unfilled** (`widgets/app_button.dart`). One shape, three roles, and the colour is the role:

- `ButtonRole.action` - teal. Does something.
- `ButtonRole.destructive` - red. Destroys, removes, reboots or exits.
- `ButtonRole.dismiss` - `kMuted` grey. A way out that changes nothing: CANCEL, CLOSE, NOT NOW.
- Disabled - `kHint`, darker than the dismiss grey, on purpose.
- `colour:` overrides the role for the slot actions only, and a disabled button ignores it.

Padding is 14 vertical, 16 horizontal, and 10 and 14 with `compact: true`, which only the button beside a screen's heading uses (DEVICES' REFRESH, at the right of the heading, ID-965, Andrew's choice from a mock-up on 2026-12-20); the border is 1px in the role colour; `busy: true` replaces the label with a 20px teal spinner. `fullWidth` stretches it; dialog actions keep their label's width.

**HELP** is the one button whose border and label differ: the house teal (`kHighlight`) border, as HOME has beside it, round its peach label (`kHelpColour`), on every screen and in every pop-up (`borderColour`, ID-808, Andrew 2026-12-03). On a screen HELP and HOME share the bottom row in equal halves, HELP at the left, 12 apart; where HELP was a full-width line above another bottom button, CANCEL in the slot editor and the watchdog form or NOT NOW on the paywall, it shares that button's row the same way, and where it is alone at the foot, on the licences page and the region picker, it stays full width. **A pop-up's buttons**, HELP first, are spaced evenly and centred across the row, at least 8 apart, wrapping to a second centred row on a narrow phone (`dialogButtons`, ID-810).

**The buttons at the foot of the log and report screens** (`LogButtonRow`: ROUTER LOG, APP LOG, DNS STATUS, DNS PATHS, NETWORK and the watchdog log) are each as wide as their word plus an equal share of the spare width, 12 apart, or 8 when a margin would be under 6; a word that still doesn't fit shrinks rather than wrapping (ID-1062, Andrew 2026-12-23, after ACTUALIZAR touched its button's edges).

**A tick box** (`Checkbox`, as in DEVICES' reservation popup, ID-811): ticked in the house teal with a `kOnPrimary` tick, an empty box outlined in `kMuted`, the label beside it at 13 `kText` with a 12 `kMuted` line under it.

**The one filled button style** is the theme's `elevatedButtonTheme`: teal fill, `kOnPrimary` text, 8px radius, 16 vertical padding. The paywall's buy button is where it is seen.

**The paywall** opens with a card, `kField` with 8px corners and 8 of padding, that holds the sentence about the button just tapped. Its border and its title, a `ScreenHeading`, take the colour of the screen it was opened from (`Pitch.cardOf`). What buying gets is under the card and above the button. The words between asterisks in `paywallGet` and the four ticks are drawn in teal, so each language marks its own phrases; the paragraph between them has none, as more teal competed with the button. The page has 12 round its edge where other screens have 20, and 8 between paragraphs, so that the buy button is on the first screen of more phones (ID-1324, Andrew, 2026-12-29).

**Inputs** (theme, `app_shell.dart`): filled `kField`, 8px radius, `kBorder` at rest, `kHighlight` at 1.5px when focused, label `kMuted`, placeholder `kHint`, text `kText` at 13 monospace. Helper text sits under the field at 11, `kMuted`, and turns `kWarn` for a caution.

**Dialogs** are the shared `AppAlert` (`widgets/app_alert.dart`), on `kSurface` with a 12px radius. Its content always scrolls when it is taller than the phone, with the title and buttons in view, because Flutter's own `AlertDialog` cuts the end off and shows nothing to say so (ID-1304). Don't use `AlertDialog` itself, and don't put a scrolling list inside an `AppAlert`: `test/unit/app_alert_used_test.dart` fails on the first. A form in a pop-up is a `FormCard`. Title 15 `kText`, or 14 `kError` beside an error icon. Content 13, `kMuted` for explanation and `kText` for a list of consequences. Actions are `AppButton`s, dismiss first and the real action second.

**Badges** (`SlotBadge`): 10px monospace w600, 7x2 padding, 0.5px border, tinted background. ACTIVE teal on `#0F3D2E`, UP-NO-ANSWER amber on `#2A1F0E`, KILL SWITCH amber, WATCHDOG ACTIVE teal on `#0F2E3D`, WATCHDOG PAUSED `kMuted` on `#1F242D`.

### 13.4. Menus, headings and logs

**The main menu** is nine bordered rows plus EXIT. Icon and label take the destination's colour; the outline stays teal on every row so they read as one control set; the chevron stays teal because it means the same thing everywhere. EXIT is red, has no chevron, and keeps the chevron's width so every label starts in the same column. Rows cap at `kMenuMaxWidth` 520 and centre; the two footer links indent by `kMenuIconIndent` 20 so their 16px icons line up with the rows' 20px ones.

**The drawer** takes the same colours on its icons and labels, adds no outline, and marks the current screen with a `kField` fill rather than a colour change.

**Every screen names itself** with a `ScreenHeading`: 12px, w700, `letterSpacing: 1.5`, in that destination's colour.

**The app log** colours by outcome: success white, error `kError`, warning `kWarn`, everything else `kHighlight`, each with its own icon. **The router log** colours by author: the app's lines teal, the watchdog's `kWatchdogText`, errors red, the firmware's own lines plain. **The watchdog log** colours by outcome: errors red, by the router log's own rule (`readsAsError`: error, failed, connectivity lost, down or absent, never answered, no internet), the three SUCCESS lines teal, and every other line `kWatchdogText` lavender, so a routine check is never amber, which means a warning everywhere else (ID-158). Slot labels in both logs take their slot's colour.

**The three logs share one frame** (`widgets/log_frame.dart`, ID-1342): the title at the start of the row with search, start of the log and download at its end, 44 wide each and dead on an empty log; the search box; and the lines, drawn a block at a time by `widgets/log_chunk.dart` at the size kept in `log_size.txt`, 8 to 33 and 11 at first. A block is one text, so ROUTER LOG marks each line's first part with the whole line, only while a screen reader is on, which has not been tried with one (ID-1348). Everything a search finds has one quiet tint, `kFound` at 0.1875, and the one the reader is at two thin lines as well, painted behind the text by `_FoundPainter` for the blocks in view, so a search never lays the text out again. ROUTER LOG counts a page's bytes from the start of the file, at the size the file had when the reading began, so that lines written meanwhile move nothing. The rest of the log, for a search, the start or a download, is read in pieces of 256 KB and drawn once when all of it is here; `widgets/anchored_scroll.dart` puts the reader's place right in the same frame. Read a page at a time, each drawn, a 599 KB log took 36 to 46 seconds to search on a tablet (2026-12-30). In a widget test of the same size it was 19 round trips, 19 jumps and 13.7 seconds of work with Flutter's screen-reader tree on, 1.3 with it off; Flutter builds that tree when any app uses Android's accessibility service, and that this was the tablet's cause is inferred. It is now 4 round trips and about half a second. Time a long screen with `semanticsEnabled` on.

### 13.5. Layout constants

| Constant | Value | Meaning |
| --- | --- | --- |
| `kFormMaxWidth` | 480 | Forms and lists stop widening here and centre |
| `kMenuMaxWidth` | 520 | The main menu's cap |
| `kMenuIconIndent` | 20 | Aligns HOME's footer icons with the menu icons |
| body padding | 20 all round, and on the main menu 20 at the sides only | `AppScaffold`'s content inset. The menu's spacers share the spare height, so a margin above and below only made it swipe on a phone when it was all on the screen (ID-995) |
| HELP and HOME row | 20/0/20/20 | Pinned below the scroll view, full width, each button half of it, 12 apart (ID-808) |
| header | 8 horizontal, 8 vertical | Inside the safe area |

**In Arabic the screens read from the right** (ID-1050). Flutter turns rows, lists, the drawer and the arrows round by itself, so a new widget names `start` and `end`, never left and right. Letter spacing goes through `spacedLetters`, which takes it off, because a gap breaks a joined word. Text from the router stays left to right in a `RouterText`. An address, a link or a path inside a sentence goes through `leftToRight`, and `SlotText` does that already; the picture test fails on a screen that draws one without it.

**Every screen fits phones 320, 360 and 412 wide, in every language** (ID-1232, Andrew 2026-12-27). A field's label is a `FittedLabel`, which shrinks where it would be cut, and so are the header's maker line and the closed encrypted DNS and email language boxes, whose height is fixed. DNS SETTINGS' pickers are as tall as their longest choice, so three lines fit on a narrow phone (ID-1255). A tunnel's name on DEVICES, a choice in an open list, the example text in an empty field and the note under one take more lines. `scripts/full-test.sh` builds every screen the picture test knows at those widths and fails on text cut off, or cropped by a box too low for it.

The three DNS screens, DNS SETTINGS, DNS STATUS and DNS PATHS, are not capped by `kFormMaxWidth`: they are full width on a tablet, as each other (Andrew, 2026-11-30, after OPTIONS was built as a capped form). A field's label is its placeholder and is 13 like the text typed into it; the theme sets it no size, so a field written without one draws at the platform's 16. DNS SETTINGS' heading is `AppScaffold`'s `header`, so it stays put while the cards scroll under it (ID-787); so is DEVICES', with REFRESH at its right on stock and what the router said when it declined to scan under it (ID-965), which put 12 between the heading and the first panel where there had been 16. DNS PATHS says who can see the names with three tags, `encrypted`, `plain, inside the tunnel` and `plain, over the internet`, explained by a key under its first sentence, and the same words are used for your internet provider's DNS on DNS SETTINGS (ID-786).

On DNS STATUS and DNS PATHS a heading sits 1 above what it heads, with no line under it when a box follows, the box's border being there, and a line when text follows (ID-800, ID-804). No text there ends in a line break: one was used so a selection copied as lines, and it was a whole blank line at the text's own height, which was the space under every heading and at the foot of every card (measured 2026-12-03, a 17-high line was 34). `VisualLineSelectionDelegate` puts the line breaks into a copy by where the pieces sit instead. A resolver's OK tag sits beside its label, level with it, and a long label wraps itself (ID-803). A badge whose label wraps is only as wide as its longest line (ID-802). DNS SETTINGS' heading is at the left, as every screen's is (ID-799).

### 13.6. Which file does what

| Element | Defined in | Used or modified by |
| --- | --- | --- |
| Every colour constant, destination and verb maps | `app_colors.dart` | Everything below |
| Theme: font family, inputs, filled buttons, colour scheme | `app_shell.dart` (`buildAppTheme`) | The whole app |
| Header bar, drawer button, version link | `widgets/app_scaffold.dart` (`AppHeaderBar`) | Rendered above the navigator |
| Screen body wrapper, HOME button, `kFormMaxWidth` | `widgets/app_scaffold.dart` (`AppScaffold`) | Every screen |
| `ScreenHeading`, `destinationHeading` | `widgets/app_scaffold.dart` | Every screen's title |
| Buttons and roles | `widgets/app_button.dart` | Every screen and dialog |
| Inputs, `DnsField`, `SlotBadge`, `LogPanel` | `widgets/common_fields.dart` | Forms, slot rows, the app log |
| Main menu rows, footer links | `screens/main_menu_screen.dart` | HOME |
| Drawer rows, destination icons | `widgets/app_drawer.dart` | The hamburger |
| Slot list, badges, action buttons, watchdog log viewer | `widgets/slot_modal.dart` | MANAGE and WATCHDOG |
| Slot parameter fields | `screens/slot_params_editor.dart` | MANAGE EDIT |
| Watchdog form, DoH picker | `watchdog_dialog.dart` | WATCHDOG CREATE/EDIT |
| Device rows, pickers, panels | `widgets/device_assignment_screen.dart` | DEVICES |
| "Applying - do not leave this screen." panel, shown while the router is being changed; back is blocked meanwhile | `widgets/applying_panel.dart` (`ApplyingPanel`) | MANAGE, WATCHDOG and DEVICES (ID-246) |
| Router log colouring | `screens/router_log_screen.dart` (`routerLogLineColour`) | ROUTER LOG |
| Watchdog log colouring | `widgets/slot_modal.dart` (`watchdogLogLineColour`) | The watchdog log viewer |
| App log colouring and icons | `widgets/common_fields.dart` (`LogPanel`) | APP LOG |
| The shared pop-up, whose content scrolls | `widgets/app_alert.dart` (`AppAlert`) | Every confirmation, notice and error |
| Error and input dialogs | `widgets/error_presenter.dart` | Everywhere an error is shown |
| Paywall, pitches | `widgets/paywall.dart` | Every gated action |
| Build info rows, links | `screens/about_screen.dart` | ABOUT |
| Action rows | `screens/settings_screen.dart` | SETTINGS |
| DNS STATUS and DNS PATHS: reading, parsing and analysis | `router_dns.dart` | The two windows below |
| Those two windows, tags and check rows | `screens/router_dns_screen.dart` | SETTINGS |

### 13.7. Editing a screenshot

What to know when covering an address, a username or a MAC:

- The face is monospace, so a replacement of the same character count occupies the same width. Android renders it as Roboto Mono; **DroidSansMono.ttf is a very close match** for patching a screenshot in an image editor, which is what Andrew uses - Roboto Mono descends from Droid Sans Mono, so the metrics agree.
- Body text is `kText` `#E8EAF0` at 13; device names on the assignment screen are `kHighlight` `#00D4AA` at 13; addresses and MACs under them are `kMuted` `#8892A4` at 12.
- Log lines are 11px and take their colour from the table above.
- The panel behind a log or a generated config is `kConfigBg` `#0E1016`, not the screen's `kBg` `#12141A`.
- Invented values that are already used throughout the documentation: `192.168.1.20`, `my-router.asuscomm.com`, `AA:BB:CC:DD:EE:FF`. Reusing them keeps a screenshot consistent with the text around it.

---

## 14. <a name='appendix-process---backlog-and-changelog-management'></a>Appendix: Process - BACKLOG and CHANGELOG management

How a work item is written, triaged, moved and committed, and the diagram of its route from where it was noticed to a release, are in [CHANGE-PROCESS.md](CHANGE-PROCESS.md). BACKLOG.md and CHANGELOG.md hold work items only.

---

## 15. <a name='appendix-process---github-actions-workflows'></a>Appendix: Process - GitHub Actions workflows

What each workflow in `.github/workflows` does, and when it runs. A release goes out to both stores from one merge of `dev` to `main` and one `v*` tag on the merge commit; "Promote release" then moves the same build onwards on both (ID-468).

| Workflow | Runs when | What it does |
| --- | --- | --- |
| `release.yml` | a `v*` tag, or by hand | **Builds beside the checks, publishes after them (ID-630):** both release jobs start with the checks and stop at "Wait for the quality and security checks" (`scripts/wait-for-checks.sh`) before they publish anything. **A tag run reuses what a release run on dev recorded for the same source tree (ID-685):** the checks that passed, and the signed iOS build Apple's own check accepted, each found by the tree's hash (`scripts/find-recorded-build.sh`) and trusted only from a successful `release.yml` run on dev, main or a tag; with none, it checks and builds as always. **The iPhone app is usually built before the tag (ID-1345):** `scripts/watch-pr.sh` starts a run of this workflow on `dev` with `iphone_only` beside a release pull request's checks, which signs the app, keeps it and sends nothing. On the tag, "Send the iPhone app built earlier" waits for that run, then for the checks, and sends the app through Apple's Build uploads API from Linux; the Mac job runs only when that sent nothing. **Android:** builds and uploads to Play's internal track, and makes the GitHub release and SBOM. **iOS:** builds, signs, uploads to TestFlight with notes and testers, and makes the iOS SBOM. A build number Apple already has isn't uploaded again. A manual run can also update the App Store listing and attach the build to the App Store version. |
| `promote.yml` | by hand | **Both stores, or either:** moves one build onwards. Production is refused from any track but beta (ID-1211). On Play, between tracks; on the App Store, to the step that matches the track (below). |
| `quality_and_security.yml` | pull requests to `main`, pushes to `feature/` and `fix/` branches, a schedule, and beside each release | tests (Flutter's, shared out between three jobs at once since ID-1338, and the release scripts'), analysis, OSV, CodeQL, MobSF, the debug APK and the release bundle (R8). A release run leaves out the debug APK, the release bundle and MobSF, which the signed builds replace, and the weekly scan leaves out the release bundle. The iPhone tests run on the MacBook, not here (ID-1251). |
| `rerun_unacquired.yml` | after a finished run of `release.yml` or `quality_and_security.yml` | re-runs the failed jobs, up to four times, when one never got a macOS runner ("was not acquired by Runner"), and nothing else |
| `dead_caches.yml` | when a pull request closes or a branch is deleted, or by hand | deletes the build caches of closed pull requests and deleted branches (`scripts/dead-caches.sh`), which no run can use and which push `main`'s out; a tag's caches stay (ID-1213) |
| `play_listing.yml` | by hand, or from `scripts/drive-release.sh` | Google Play listing text and the pictures that changed (ID-1350). `rehearse` does everything but publish |
| `app_store_listing.yml` | by hand (once on `main`), or from `release.yml` | App Store listing, screenshots, review notes, age rating. From `release.yml` it waits for the checks, and on a trial build only checks the files (ID-1170) |
| `release_report.yml` | from `scripts/drive-release.sh` when a release is done or has stopped, or by hand | emails Andrew how long each step of the release took, the total and what was retried (`scripts/release_report.py`, ID-1340). It reads the times from GitHub, and the text it is given holds times and step names only, since a run is public |
| `pia_key_check.yml` | daily | emails Andrew if PIA's server list key changes |
| `target_api_reminder.yml` | each 1 June | opens an issue to raise Android's target API level |
| `scorecard.yml` | when `main` changes, and weekly | publishes the OpenSSF Scorecard's grade, which the README's badge reads (ID-1015) |
| `weekly_updates.yml` | weekly | pull requests for a newer Flutter and package updates, Android build tools and router helpers. The job that runs new upstream code can't write; the job that can checks the files and every changed line (`scripts/bot-patch-lines.sh`). jq is pinned only with its publisher's signature verified; mailsend-go publishes none, so its pull request stays a draft (ID-1170) |

The App Store has no tracks. Every version goes through App Review, so each of Play's tracks has an App Store counterpart:

| Play track | App Store counterpart |
| --- | --- |
| internal | TestFlight's Internal group, which gets every build on the tag |
| alpha / beta | TestFlight's external group Family and friends: the build is added and sent to Beta App Review |
| `** PRODUCTION **` | the version goes to App Review with the build; once approved, it's released, by Apple or by running production again, as the version's release option says. This app's versions are set to release automatically (Andrew, 2026-11-15), so approval is the release and a second run only reports the state |

Each App Store step is safe to run again: what is already done is reported, and a version carrying a different build stops the run. A dry run shows both stores' next steps and changes nothing.

---
