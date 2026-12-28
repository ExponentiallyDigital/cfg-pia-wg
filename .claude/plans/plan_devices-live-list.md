# plan_devices-live-list.md - DEVICES shows which devices are online now, and refreshes itself (ID-965)

Where it stands is the item's `Now:` line in BACKLOG.md. Nothing in this plan is built. Every device name, address and MAC in the measurements is left out; devices are named by type.

## The item as raised (Andrew, 2026-12-20, word for word)

"An issue we keep having is that the devices list is often out of date regarding which devices are online because we get our device list from the router files that ASUS create and that list is not always current, however in the Asus webui there's a refresh button that forces the router to rebuild the list. I think that button also exists on Merlin, so you should be able to work out from Merlin's source code how we can make that refresh happen and include that as a REFRESH button on the DEVICES screen."

"The outcome I want is for the devices list to be as up to date as possible, our device page also updates itself after a set interval."

"Perhaps we can use the scanner but with a readme note that if a device is shutdown uncleanly, eg power cut, then the list can be up to ten minutes old?"

## Known

- **ARCHITECTURE 6.11** records what Merlin's Refresh button runs (source), what the scanner does with the signal (machine code of the prebuilt binary) and two read-only tests on stock 3.0.0.4.388_24386 on 2026-12-20, with what is still not known. The facts this plan rests on, all measured on stock that day:
  - The cache file (`/tmp/nmp_cache.js`) is rewritten only when a web page asks for the client list. It was untouched for 35 minutes with no page open, through a scan, device changes and a restart request. DEVICES reads it, and has no web login to make it rewrite.
  - The scanner (`networkmap`) takes SIGUSR1 as the web interface's Refresh button does. A scan takes five seconds and refreshes the ARP table (a dead device's entry goes within seconds, a live one's is confirmed). The scanner accepts one every ten minutes at most: 90 seconds after one, nothing; 614 seconds after, a scan; the web interface's own Refresh 262 seconds after one started none.
  - `service restart_networkmap` does nothing on stock.
  - The inventory file (`/jffs/nmp_cl_json.js`) follows the bridge table (`brctl showmacs br0`), whose entries last 300 seconds after a device's last frame, and changes only at the scanner's own 5-minute tick or at a scan. After a power cut a wired device stays online in it for up to about ten minutes. The scan applies it within ten seconds once the bridge entry has gone.
  - A web page request makes the cache correct for a Wi-Fi device in about four seconds, but not for a wired device that has just lost power (the page showed it online).
  - The AiMesh list (`/tmp/clientlist.json`) is rewritten every 10 to 20 seconds and followed a Wi-Fi device within 14 to 26 seconds. The router's Wi-Fi station list followed it at once, and the router's log recorded each join and leave to the second.
  - The neighbour table (`ip neigh`) dropped a wired device about a minute after its last reply.
- **DEVICES today** (`lib/widgets/device_assignment_screen.dart`): reads the router once, with eight sources in one command, when it opens, when pulled down and after an APPLY. The 15-second timer (`quietCheckInterval`, `_tick`, `_checkRunning`) re-checks only which tunnels are up (`tunnelHealth`), so the list itself never updates on its own.
- **The rule today** (`_deviceOnline` and `_isOnline`, `lib/device_assignment.dart`): the cache's `isOnline` first (ID-165); on stock a device is also on if the AiMesh list has it (ID-807); the inventory only for a device the cache doesn't list; a device in the cache's list but absent from it is off (ID-715). `Device.online` is used for the sort order (online first) and for dimming and the `offline` note (`device_assignment_screen.dart:1515-1523`). Nothing else in `lib/` reads it.

### The snapshot of 2026-12-20, 14:12, stock, read-only

All ten devices Andrew's web page listed as online, plus the AiMesh node and one old record the cache kept with `isOnline` 0:

- **Idle Wi-Fi smart plugs (five):** the neighbour entry is STALE, not REACHABLE, and they were online. STALE is the normal state of an idle device, so it can't mean offline. Three were in the router's own station list. Two were not, because they connect through the AiMesh node, and were in the AiMesh list only. One of the plugs had hardly been used, with only a phone app open on it.
- **A phone and a tablet:** in the station list and the AiMesh list. One had a STALE neighbour entry, one DELAY.
- **An idle wired NAS:** STALE, in the ARP and bridge tables, in neither the station list nor the AiMesh list. This is the case that needs a probe.
- **Two wired computers or TVs:** REACHABLE, and in the AiMesh list.
- **The AiMesh node:** in the cache as a client, online.

## The design

### 1. The quiet read, every 15 seconds while DEVICES is on top

- Extend the existing tick: when `_sinceCheck` reaches the interval, one SSH call does what `tunnelHealth` does now and the new liveness read, so there is still one round trip. No line goes to the app log for a read.
- The liveness read returns, marker-separated: the router's clock (`date +%s`) and the cache's modification time; `/tmp/clientlist.json`; each Wi-Fi interface's `wl assoclist`; `ip neigh show`; and the result of the probe below.
- It merges into the existing `AssignmentState.devices` flags in place. Names, types and reservations don't change in 15 seconds and aren't read again. A failed read changes nothing, as `_checkRunning` does.
- The full read on open, pull-down and after APPLY applies the same rule, so there is one rule and one function (`test/unit/duplicated_code_test.dart` fails on a copy).

### 2. The online rule, stock first

Each device, in this order, first match wins:

1. **In the router's Wi-Fi station list, or in the AiMesh list under a 2.4 or 5 GHz entry:** online. Not in either, on a device that was a minute ago: offline, within the lists' own lag of up to about 20 seconds.
2. **Anything else with an address (wired, or Wi-Fi the lists don't show):** the neighbour entry decides. REACHABLE, DELAY or PROBE: online. FAILED or no entry: offline. **STALE: probe.**
3. **The probe:** one ARP-resolving request per STALE device, all at once, in the same SSH call (`ping -c1 -W1`, BusyBox; whether the router's BusyBox `arping` exists is not known), then `ip neigh` read again after a second: REACHABLE or STALE again with the reply counted means online, FAILED or no entry means offline. Only wired and unlisted devices are probed, never a phone in the station list, so no phone's radio is woken by it.
4. **The cache's `isOnline`:** used only when the file is younger than 120 seconds, and only for a device none of the above covers. Older, it is ignored.
5. **The inventory's `online`:** never. It lags five to ten minutes (measured). It still supplies the set of devices and the names of offline ones.

What must not break: ID-715 (a device that left stays off), ID-807 (devices that are on but missing from the cache stay on, now because of rule 1), and the sort order, online first.

### 3. REFRESH, and pull-down

The button and the pull-down gesture run the same steps:

1. If the scanner is running (`pidof networkmap`): `nvram set refresh_networkmap=1; killall -USR1 networkmap`, as the web interface does, without `start_lltdc` or `start_miniupnpc`. If it isn't running, skip this and say so.
2. Watch `networkmap_fullscan`: it leaves `2` within about three seconds if the scan was accepted. If it doesn't, the router declined (the ten-minute limit); say "ASUS blocks a refresh more than once every ten minutes, below is the current state:" (Andrew's wording, 2026-12-20: the first one read as the user's choice and not ASUS's rule), and go on.
3. If it was accepted, wait for `2` again (about five seconds, a ten-second limit).
4. If `refresh_networkmap` is still set after ten seconds, unset it (it is a volatile flag the app set).
5. Run the full read and the liveness rule above, and show it.

Logging, per CONTEXT section 1: setting a flag and signalling the scanner change the router, so each REFRESH writes one line to the app log and one to the router's log through `buildLoggerCommand` (the tag `cfg-pia-wg`), naming what was done, accepted or declined, never anything secret. The 15-second reads write nothing.

The button's place and look: Andrew chose option A of [the mock-up](devices-live-list/devices-refresh-mockup.html) on 2026-12-20, beside the DEVICES heading at the right of its row, bordered and unfilled in the house teal at 12 (ARCHITECTURE 13). While it works it shows the app's spinner in place of its label, and the router's decline message sits under the heading row in muted 12.

### 4. What changes on screen while the list updates itself

- Online dots, dimming and the `offline` note change in place at each quiet read.
- **Recommended, for Andrew to decide:** rows are not re-sorted while a picker or a popup is open, or while any change is staged; they re-sort at the next full read (open, pull-down, REFRESH, APPLY), so a row never moves under a finger. With nothing open or staged, the list re-sorts at each read.

### 5. Merlin

- The same scanner, web server and files exist (Merlin source, 6.11), so the same signal and the same cache behaviour should hold. Merlin has no AiMesh list unless nodes are set up, so rule 1 uses the station list and, where the file exists, the AiMesh list.
- **Nothing here was measured on Merlin.** It is built with the same code and held behind a Merlin hardware test before a build that carries it is released (stock is the primary firmware, CONTEXT section 1). The item is split when the stock part is built, with the Merlin test as its remainder.
- The widget (`WidgetStatusService`) doesn't use `online`, so it is unaffected. DNS PATHS, DELETE and DISABLE read device names only (`parseDeviceSources`).

## Work, in order

1. The rule and its tests: pure Dart in `lib/device_assignment.dart`, with fixtures from the 2026-12-20 measurements.
2. The liveness read, the probe and the 15-second tick, with their tests.
3. REFRESH and the pull-down, with the mock-up first, and the logging.
4. Documents: README (the DEVICES section and the note below), ARCHITECTURE 6.6 and 6.11, CONTEXT section 4 (its "One read, eight sources" paragraph), TESTING.md's DEV tests, the in-app HELP text for DEVICES, README's testing figures. The pictures showing DEVICES will be out of date once the button exists; they are named in the report and redrawn only when Andrew says to.
5. Stock hardware tests (below).
6. The Merlin test, as the remainder item.

## Tests

- **Unit, with fixtures dated 2026-12-20:** each device kind against each piece of evidence in rules 1 to 5; STALE with a probe that succeeds and one that fails; the cache at 119 and 121 seconds old; ID-715's and ID-807's old cases; the new read's parser against the real shapes (`ip neigh`, `wl assoclist`, the AiMesh file); a failed read changing nothing; no sort while a picker is open.
- **REFRESH against a fake SSH client:** accepted, declined (the flag doesn't leave `2`), scanner not running, flag left set and unset after ten seconds; the app log and the router log each get their line in all four.
- **Each rule is seen to matter:** the old behaviour put back makes at least one test fail (mutation check, CONTEXT section 1).
- **Hardware, new DEV tests in TESTING.md**, each with its expected result written first:
  - A Wi-Fi device switched off shows `offline` within 30 seconds, with the screen left alone.
  - A wired device that Andrew powers off by hand, without shutting it down (the smart plug was in use on 2026-12-20), shows `offline` within about 90 seconds (neighbour table), and the NAS-type idle wired device stays online.
  - REFRESH accepted, then pressed again at once, declined with the message.
  - All the devices compared with the web interface's Clients tab at three times of day.
  - The list changing by itself, watched for two minutes with a device switched off and on.
- **A reference run,** with `scripts/webui-presence.ps1` and the probe of 2026-12-20 (`.claude/testing/measurements/2026-12-20_devices-live-list/2026-12-20_refresh-probe.sh`, kept locally), so the app's verdicts can be set against the router's own.

## The README note (draft; the numbers are for the hardware tests to confirm)

"DEVICES asks the router which devices are online every 15 seconds while it is open. A Wi-Fi device that leaves shows as offline within about 30 seconds. A wired device that loses power without shutting down, a plug switched off for example, takes about a minute, and in the worst case a few minutes, because the router keeps its entry for five minutes. REFRESH asks the router to scan its network first. The router allows that once in ten minutes, and says so when it declines."

## Decided (Andrew, 2026-12-20: "recommended on all three")

- Re-sorting while the list updates itself: rows stay put while a picker or popup is open or a change is staged, and re-sort at the next full read (section 4).
- The button's place: from a mock-up, before it is built (section 3).
- Merlin ships after its own hardware test, not with stock (section 5).
- The 15-second interval, shared with the tunnel check (section 1), was recommended in the same message and stands.
- The button is beside the heading, option A of the mock-up (Andrew, "A.", 2026-12-20).
- The work is built in build 620, with ID-961, not in a build of its own (Andrew, 2026-12-20: "No, put it all in build 620").
- The router has `arping` and `ping -W1` (Andrew, 2026-12-20; his statement, to be read back from the router's own output when the probe is written).

Andrew's standing rule for this work, and for every file in it: a device name, address or MAC of his never goes in a file that is committed. Fixtures use invented values, and real readings stay under `.claude/testing/`.

## Not covered

Known: ARCHITECTURE 6.11 (measured and not known), this plan's snapshot, and `plan_devices-stock-list.md` (ID-807) for the rule's history.

- Merlin: nothing measured.
- A device that is on but silent, such as an Android TV in standby: the rule judges it by the network, as the web interface does, and calls it offline once it stops answering. Not tested with a probe.
- Devices on guest networks or VLANs (the scanner has separate tables for them): not read.
- IPv6-only devices: the neighbour table was read for IPv4.
- The widget's own 15-minute background refresh, which doesn't use `online`.
- Whether `arping` exists on the router's BusyBox, and whether the probe's cost matters on a router with many devices.

## Log

- 2026-12-20: Andrew asked for a REFRESH button and a self-updating list. Merlin's source and the prebuilt scanner were read and two read-only tests were run on stock (ARCHITECTURE 6.11, ID-964 and ID-966). The snapshot above was taken at 14:12. This plan was written in the direction Andrew agreed: the scan signal and a README note, plus an online rule that doesn't depend on the cache. Nothing built.
- 2026-12-20, later: Andrew chose the button's place from the mock-up (A), put the work into build 620 and gave a wired device he can power off and on by hand for the unclean power-off test. The item moved to Current Release.
- 2026-12-20, built on stock, in build 620, uncommitted at Andrew's word ("we will test first"). Done: the rule and the router read (`lib/device_liveness.dart`), the 15-second read merged into the tunnel check, REFRESH and the pull-down, the button beside the heading, the documents, the unit and screen tests, and a check that each old behaviour put back fails a test. Read on the router the same day: `arping` exits 0 on a reply and 1 on none; `date -r` works and `stat` does not; the cache file was five hours old; REFRESH took a scan from 2 to 1 and back in about 8 seconds, and a second press ten seconds later was declined. Differences from this plan: the probe is `arping -I br0 -c1 -f -w1`, not `ping`, because it answers at once instead of leaving the neighbour entry in DELAY; the station-list exclusion also covers the AiMesh Wi-Fi bands, so no phone behind a node is probed; a device with no neighbour entry falls through to the cache while it is under 120 seconds old; the wait for a scan to end is 15 seconds, not 10, after an 8-second scan; Merlin is not changed at all, and has no REFRESH.
- 2026-12-20, evening: DEV-23, DEV-24, DEV-25 and DEV-27 were run on the emulator against the router, with Andrew's hands for the devices (results in ARCHITECTURE 6.11 and TESTING.md): a Wi-Fi device off at 39 seconds and back at 8, a wired device shut down at 23 and back at 9, REFRESH scanned and then declined, nothing written to the app log by the quiet reads. DEV-26 (the web interface's Clients tab) was retired by Andrew's decision, since it reads the cache this replaces; the screen was compared with the router's own tables instead. The unclean power cut was not run: Andrew's decision, recorded as inferred (a dead device answers no ARP request however it died). Two things the run showed were built the same day, in build 620 at Andrew's word: DELAY and PROBE entries are asked like STALE, and a device with no address takes the neighbour table's.
- Still to do: Merlin's own test, as the remainder item (ID-970).
