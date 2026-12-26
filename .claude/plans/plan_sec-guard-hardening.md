# Plan: the guard's remaining gaps (ID-929 to ID-935)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. These are findings F-13, F-17, F-16, F-12, F-04, F-11 and F-10 of the security review of December 2026, all Low, in the order they'd be built.

## Why

A pinned device gets its tunnel or nothing. That held in every check the review ran. These are the edges: what happens when the guard is slow, damaged, missing, or asked about a kind of tunnel it wasn't written for. The lock comes first, because every other item changes what a run does or how long it takes. UNINSTALL comes last, so its list of rules is complete.

## ID-929: one run at a time (F-13)

`guard.sh` takes a lock by making a folder and breaks it after 10 seconds, on the reasoning that a run never takes that long. A run that changes the Network Services Filter waits up to 15 seconds for the firewall, and about 25 in all (inferred from the code, not timed). Two runs can then overlap. The first also removes the lock as it exits, which by then belongs to the second.

1. Write the run's process number into the lock folder.
2. A waiting run takes the lock only when that process is gone, or is no longer `guard.sh` (read `/proc/<pid>/cmdline`, as `guard_settle` in `check-claims.sh` does). A lock with no number in it, left by an older version, keeps the 10 second rule.
3. A run that has waited 60 seconds on a live one asks for another through `soon` and stops, so its request isn't lost.
4. On exit, remove the lock only if it holds this run's own number.

Test under the shell harness: a live holder for 12 seconds, a dead holder, and an old empty lock. Time a real run that changes the filter first, and write the figure here.

## ID-930: a damaged script still blocks (F-17)

A cut-short `guard.sh` reports itself, emails and exits (ID-484). After a reboot there are no rules left to fall back on, so pinned devices follow the default connection. Writes have been atomic since ID-482, so this needs a failing flash or a hand edit.

1. In the opening part, which runs even when the rest is missing, add the blackhole rule at 91 for every enabled pin that has a profile. That part must stay first in the file and stand on its own.
2. Nothing sends a device into its tunnel at 90, so it is blocked until the app replaces the script. That is the right way to fail. The message says so: pinned devices have no internet until then.
3. Skip a device that already has its rule.

If the file is damaged in its first lines, even this is lost. The app's check at the next connection covers that.

- App log: `The guard's script on the router was damaged and has been replaced. Pinned devices were blocked until now.`
- Router log: the existing `ERROR`, with `<n> pinned device(s) blocked` added.

Check: `GUARD-damaged` copies the script, cuts it short, takes out one test device's rules, runs the copy and reads the route as `BLOCKED`. Seen to fail with the fallback removed.

## ID-931: don't go on without the guard (F-16)

`FailClosedGuard.ensure` returns null when the guard couldn't be put in place, logs a warning, and its callers carry on. The rules already there still hold, so a device is exposed only if its rules were missing to begin with.

| Action | With pinned devices and an incomplete guard |
| --- | --- |
| DISABLE | Stops before touching the tunnel, and says why |
| DELETE | Stops before touching the tunnel, and says why |
| APPLY | The pins are already written, so it can't undo them quietly: it ends in an error naming the devices not held |

`ensure` should return a result that names the devices held and not held, rather than a number or null, so a caller can't ignore the difference by accident. With nothing pinned, nothing changes.

Andrew's decision: a hard stop, or a stop with a way past it. Recommended: a stop with no way past, because reconnecting runs the check again and the button is still there.

- App log: `DISABLE stopped: the guard holds <n> of <m> pinned devices, so switching <slot> off could let the others out.`
- Router log: the same.

Known: ID-320 made the count a reading of the kernel's rules, so it can be relied on here.

## ID-932: no default route from an OpenVPN client (F-12)

The guard copies local routes into its own tables by interface name, and `tun*` is in the pattern so that clients of the router's own OpenVPN server stay reachable. An OpenVPN client uses `tun` names as well, and usually adds two routes that together cover the whole internet. A device pinned to WireGuard could then go out by OpenVPN. That is a wrong tunnel, not a leak to the internet connection. Inferred: the test router has no `tun` routes.

1. Refuse a `tun` route that is a default, or is wider than `/8`. That holds whatever the interface is called.
2. Take the server's ranges from its own settings, as ID-815 already does, and admit only `tun` routes inside them.

Build the first. Add the second if reading shows it's simple. Check: `GUARD-tun` adds a stand-in `0.0.0.0/1` on a dummy interface and a server-sized range beside it, runs the guard, and expects only the second in the table.

## ID-933: pins to OpenVPN, PPTP and L2TP profiles (F-04)

**Superseded on 2026-12-26.** The app supports WireGuard only, and DEVICES already shows such a device as "not app managed". Andrew decided that README says the kill switch covers only devices pinned to a WireGuard tunnel, in all four languages, with no code and no measurement. The text below is the earlier design, kept as history and not to be built.

### What isn't known

The guard takes WireGuard profiles only, and a test holds it to that. README says "tunnel or nothing" without saying which tunnels. What does stock do with a device pinned to an OpenVPN profile when that tunnel stops? Nobody has measured it. If it falls through to the internet connection, this is a Medium.

### Measure first

1. One OpenVPN profile on the test router, made by Andrew with PIA's OpenVPN settings, and one spare device pinned to it.
2. Read `ip rule show`, the profile's table, and `ip route get 1.1.1.1 from <device> iif br0`, with the tunnel up, stopped from the web interface, and killed.
3. Repeat the last with the guard's rules absent, as a control.

### Then one of two

- **Guard it.** Find the profile's own table, look the device up in a copy of it that never holds the internet connection's route, and blackhole at 91. It is the shape WireGuard has, with a different interface name.
- **Say so.** DEVICES shows an amber note on such a pin, "Not held by the guard: if this tunnel stops, the device may use the default connection", and README 5.4.1 names the limit.

Recommended: guard it if step 2 shows the tables behave as WireGuard's do, and say so if not. Either way the README sentence is wrong until this closes.

Known: ARCHITECTURE 6.8 says the app has no business changing a profile it didn't make. Guarding the device's route doesn't change the profile.

## ID-934: Download Master switched off (F-11)

The guard and the watchdog come back after a reboot only while Download Master is installed and enabled. README 4.1 says to leave it alone. README 5.4.1 answers "Do I need to do anything?" with "No". Nothing in the app reads the setting, so someone who switches it off finds out at the next reboot, when their pinned devices are no longer held.

1. Read it on connecting, with the command `GUARD-hook` uses: `app_get_field.sh downloadmaster Enabled 1`. Stock only, and only when something depends on it: a pin, a carrier or a watchdog.
2. Match `yes` exactly. Anything else is reported with what it was.
3. A missing install already has its own message in `_persist`. Keep the two apart.

- App log and screen: `Download Master is switched off on the router, so the guard and the watchdogs won't come back after a restart. Switch it on in USB Application.`
- Router log: the same.

README 5.4.1's answer becomes "Only one thing: leave Download Master installed and enabled". Describe the requirement and what happens without it, and nothing about how it works (CONTEXT.md section 1).

## ID-935: UNINSTALL knows every rule (F-10)

UNINSTALL runs the guard's `clear`, then clears by priority in case the script was missing. The second list hasn't kept up.

| Firmware | Cleared by the fallback today | Missing |
| --- | --- | --- |
| Stock | 88 to 91, tables 201 to 205 | 80, 1010, 1011 |
| Merlin | 9990, 11409, 11609, 11809, 12009, 12209 | 1045 to 1049, and the holds in the firewall's raw table |

1. One list of priorities in one place, read by the scripts' templates and by UNINSTALL.
2. Match on what the rule says as well as its number, so a rule of the user's at the same priority is left alone. `1010` in particular isn't a number only the app would pick.
3. Count all of it, before and after, and report what's left.

Test: one that collects every priority the two guard scripts use and fails when the list lacks one. On the router, delete the script, run UNINSTALL's commands and diff `ip rule show` with the one from before the app. This clears the test router's setup, so it's run by arrangement with Andrew and restored afterwards.

## Not covered

- Pings during a restart, and devices on the default connection. Known: SECURE STARTUP (ID-356) and README 5.4.1 state both.

## Log

- 2026-12-19: plan written. Nothing built.
- 2026-12-19: ID-929, 930, 931, 934 and 935 built, deployed to the stock test router and checked there with the old scripts first.
  - ID-929: a run waits up to 60 seconds for the lock, then asks for a run later and ends. A real run that changed the filter list took 1.4 seconds on the test router, and one that changed nothing 0.4; by the code it can wait 20 seconds more for a busy firewall.
  - ID-931: the DELETE that puts a slot back after a deploy has failed doesn't ask the guard first, since it is already putting things back.
  - ID-935: UNINSTALL uses both firmwares' lists whatever firmware it found, because it has to work when that couldn't be read. Its rule commands were run on the router (9 rules, 16 with seven added, 0 after, the user's two kept); a whole UNINSTALL was not, and stays END-1 in TESTING.md.

## ID-932: read again on 2026-12-26

The fault is as described. `KEEP=' dev (br|lo|wgs|tun)[0-9.]*( |$)'` in `lib/fail_closed_guard.dart` is used twice: to choose what is copied into the guard's table, and to choose what the clean-up leaves there. Both need the new rule, or a wide `tun` route already in the table stays.
