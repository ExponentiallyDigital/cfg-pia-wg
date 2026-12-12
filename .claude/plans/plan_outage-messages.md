# Plan: what the app and the alert email say when the default connection's tunnel is down (ID-844)

## What happened, 2026-12-12

PIA rotated wgc5's credentials. The watchdog's email: "last seen good 2026-12-12 05:46:02 +1100", "Tunnel was down for: 5m 26s", "reconfigured successfully on attempt 1". wgc5 (pia-aus_melbourne) is the default connection.

Inside that window Andrew opened NETWORK on his device, which is not pinned to any tunnel:

- The "This device" card: `No answer from PIA: TimeoutException after 0:00:10.000000: Future not completed`.
- The app log: `[05:49:34] NETWORK: asking PIA for the public address of this device and of each tunnel that is up.` then `[05:49:49] NETWORK: the tunnels could not be looked up: Exception: couldn't find an address for PIA that a tunnel carries.`

The email's default-connection note said: "This tunnel is the router's default connection: a device not pinned to any tunnel, such as one that joins your network later, will use the default connection, so it can reach the internet without a VPN while this tunnel is down." Andrew: not sensible.

## The router, read 2026-12-12 over SSH

- `vpnc_default_wan: 5` (profile 5, pia-aus_melbourne, wgc5).
- `vpnc_dev_policy_list`: 17 devices with `0` (they use the default connection), and the tablet `1>…160>>9>`, pinned to wgc1:pia-nz.
- `ip rule show`: `10000: from all iif br0 lookup 5` and `iif br1 lookup 5`.
- dnsmasq: `server=127.0.1.1`, the router's local encrypted forwarder.

ARCHITECTURE's runsheet of 2026-09-08 has, measured: "a stopped tunnel's rule goes with it". So unpinned devices use the internet without the VPN only when the default tunnel is switched off. A credential rotation leaves the tunnel up and not answering, so rule 10000 stays and their traffic, name lookups included, goes into a dead tunnel: no internet. That half is inferred from the routing read and the device's two failures at 05:49; it has not been measured during an outage.

## Root causes

1. `plainError` (`lib/plain_error.dart`) only strips `Exception: `, so a timeout reaches every screen as Dart's own text.
2. `tunnelLookupAddress` (`lib/network_lookup.dart`) returns null on any DNS failure, with the comment "No DNS from here: the tunnel rows say so", and the caller throws "couldn't find an address for PIA that a tunnel carries" (`network_screen.dart:214`). It doesn't tell a DNS failure from PIA having no address a tunnel carries, and the throw stops before any tunnel row is drawn, so the rows say nothing.
3. The log line adds `Exception:` (`network_screen.dart:222`).
4. The email's `DEFNOTE` (`router_watchdog.dart:727`) is one fixed sentence for every event, and its claim fits only a tunnel switched off.

## The fixes

1. `plainError` learns timeouts and network failures, app-wide: `TimeoutException` becomes "no answer within 10 seconds"; a failed DNS lookup (`SocketException` "Failed host lookup") becomes "couldn't look up www.privateinternetaccess.com: DNS didn't answer"; another connection failure "couldn't connect to …". Tests for each.
2. The "This device" card: "PIA didn't answer within 10 seconds, so this device's public address isn't known. This device may have no internet connection right now." When the router has been read and the default connection's tunnel is down, it adds "wgc5:pia-aus_melbourne, the default connection, is down", from the router's own status, never guessed.
3. The tunnels: `tunnelLookupAddress` says why it found no address (DNS didn't answer, or PIA's only addresses are ones a tunnel doesn't carry). Each tunnel's status is read before the address lookup, so when the lookup can't run each tunnel still has its row with its state and "Public address: not checked", with the reason. The log line has no `Exception:`, as: "NETWORK: the tunnels' public addresses weren't checked: this device couldn't look up PIA's address, as DNS didn't answer. wgc5:pia-aus_melbourne is down."
4. The email's note, by event, shared by the watchdog script and the email layout so the app's test email matches the router's:
   - Rebuilt: "This tunnel is the router's default connection, used by every device not pinned to another tunnel. While it was down, those devices had no internet, name lookups included, until it was rebuilt."
   - Still down: "This tunnel is the router's default connection, used by every device not pinned to another tunnel. While it isn't answering, those devices have no internet, name lookups included."
   - Deploy and test: "This tunnel is the router's default connection, used by every device not pinned to another tunnel. If it stops answering, they have no internet until the watchdog rebuilds it. If it's switched off, they use your internet connection directly, without the VPN."
   - The switched-off half rests on two measurements already in ARCHITECTURE, not on fix 10: a stopped tunnel's rule goes with it (2026-09-08, the device-assignment runsheet), and a device with no tunnel rule is routed by the main table out of the WAN (2026-09-30 and 2026-10-01, 18 probes, the Network Services Filter section). An unpinned device on that path after rule 10000 goes is the same route, so it needs no new probe.
5. PIA's login says whose end the fault is at only from evidence (`pia_service.dart:82`, `:255`, `:290`; STANDALONE, MANAGE create and edit). "PIA's login service isn't answering (…). This is at PIA's end, not the app or your router; try again later." was written during a spate of PIA's login being down and stays right for that case (Andrew, 2026-12-12). It is wrong when this device's own connection is what failed, as when the default connection's tunnel is down, since the request then never reaches PIA. On no answer the app tells the two apart: when a router session exists and the default connection's tunnel isn't answering, it says so and doesn't blame PIA; when this device can't look up PIA's address, it says this device may have no internet; only when the lookup answered and the default connection (when known) is answering does it say the fault is at PIA's end. The catch-all `'Auth error: $cleanMsg'` goes through `plainError`'s new wording.
6. The region list (`pia_service.dart:206`, `throw Exception('Server list error: $e')`; STANDALONE's region browser and the slot form's picker, `slot_modal.dart:563`) says in plain words what failed, through `plainError`, with the same evidence as 5 for whose end it is.
7. Every NETWORK log line, and the DNS screens', drops `Exception:` and raw text: `network_screen.dart:232` (router details), `:243` (tunnels' status), `:269` (speed test), and `router_dns_screen.dart:121` (`'${widget.title}: $e'`), as 3 does for `:222`.
8. NETWORK's no-route wording stops guessing: `kNetworkNoRoute` and `kSpeedNoRoute` say "It may be restarting", when a tunnel switched off also has no route. They say the tunnel has no route, with its state from the router's status beside it.
9. The watchdog email's kill-switch line for part-guarded tunnels (`router_watchdog.dart:718`, "the others can reach the internet with no VPN while it is down") makes the same mix-up as 4: unguarded pinned devices use the internet without the VPN only when the tunnel is switched off ("a stopped tunnel's rule goes with it"); while it is up and not answering they have no internet. Reworded by event, as 4.
10. The measurement, without waiting for a rotation: TESTING.md's BRK-12 (ID-847) gives the default connection a key PIA doesn't know, as BRK-1 does, with its watchdog paused, then reads `ip rule show`, the handshake's age, and a lookup and a ping by address from an unpinned device. It turns "no internet" from inferred to measured before a release carries the email's new wording, and checks fixes 2 to 8 and 11 to 16 on a real dead tunnel.

## The widget and the watchdog's rebuild, from the scan of 2026-12-12 (added to ID-844 at Andrew's word, 2026-12-12)

Read from the code, not seen on a widget or in an email.

11. W1. The compact widget's line when a tunnel is down is `'wgc${down.slot} down · guard holding ${offline} offline'`, with the count from devices pinned to the down tunnel (`widget_bridge.dart:142`, `widget_status.dart:143`). With this morning's wgc5 down and nothing pinned to it, it would read "wgc5 down · guard holding 0 devices offline", when every unpinned device had no internet. The widget's read gains `vpnc_default_wan` (stock) or the whole-network rule (Merlin), and when the down tunnel is the default connection the line says so, as "wgc5 down · the default connection: devices not pinned elsewhere are offline"; a count of held devices appears only when there are some. The read reaches every router by itself: the key's `command="…"` runs `/bin/sh /jffs/cfg-pia-wg/widget-read.sh` (`kWidgetKeyCommand`, `widget_status_service.dart:73`), and `keepCurrent` rewrites that script on every connection when it differs from this version's (`widget_key_service.dart:143`, ID-467), so the change is to `kWidgetReadScript` alone and no GENERATE is needed. (Corrected 2026-12-12: this said a key made before the change runs the old read until GENERATE, taken from ARCHITECTURE's note on keys before build 554, not from the code.)
12. W2. The large widget's row for it reads "wgc5 · not answering · 0 pinned", with nothing saying it is the default connection every other device uses (`widget_bridge.dart:60`). The row says "default connection" for that tunnel, in both widgets' shared line, so Android and iOS change together.
13. W3. "kept offline by the guard" (`widget_bridge.dart:75`) for a tunnel up but not answering: those devices are offline because the tunnel is dead; the guard is what keeps them off the WAN if its route goes. The line says "offline until wgcN answers" while the tunnel is up and not answering, and keeps "kept offline by the guard" for a tunnel that is down.
14. E1. The watchdog's token failure on curl's timeout says "PIA's login service isn't answering (no answer in 15 s). This is usually at PIA's end" (template line 1005). The router's own lookups go through the running tunnels' DNS rules (ARCHITECTURE table row 8), so a dead tunnel carrying them stops the rebuild reaching PIA, and the email blames PIA, as 5. On no answer the script looks up PIA's host through the router's own resolver first: no answer means the router's own lookups are down, said with the tunnel that carries them when that is the one being rebuilt; only an answered lookup leaves "at PIA's end".
15. E2. Four failure lines put curl's own output in the email: template lines 1006 (`failed to obtain PIA token (exit $RC, HTTP …, body …B: …) $ERRLINE`), 1027 (`curl exit $SRC: …`), 1101 (`curl addKey failed (exit $RC: …)`) and 918. curl's exit codes become words in the email (6 couldn't look up the address, 7 couldn't connect, 28 no answer in time, 35 and 60 the secure connection failed), and curl's own line stays in the router log for anyone who wants it.
16. E3. Template line 1228 says "devices pinned to it cannot look names up" when the tunnel's DNS doesn't answer after a rebuild. When the tunnel is the default connection it says every device not pinned elsewhere is affected too, as 4.
