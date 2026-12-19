# Plan: the checks themselves (ID-917, ID-936)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. These are findings F-15 and F-14 of the security review of December 2026, both Low. ID-917 is built first of all the review's items, and ID-936 after the guard's, so each new check is written once.

## Why

Every protection in this project rests on `check-claims.sh` being believed. A check that fails for a reason of its own is worse than it looks: the second time it happens, people stop reading it.

## ID-917: pause the schedules first (F-15)

On 2026-12-19 the first `quick` run ended 67 passed and 2 failed, `ERRREPORT-off` and `WANFILE`. The router's own log has the watchdog's scheduled run at `:30:00`, in the middle of sections 1d and 1e, using the same error file and the same outage file. The next run passed 69 of 69. The schedules are paused later, at the end of section 3s2.

1. Move the pause to straight after the snapshot and the restore script are written, before section 1.
2. Wait for a watchdog that is already running to finish, for at most its own time limit. Pausing the schedule doesn't stop one that has started.
3. Section 1c reads the schedules (`SCHED`), and already falls back on the saved copy. Check that it still names each one.
4. The restore stays as it is: at the end, on a signal, and from the saved script after a reboot.

The cost is a longer time with no watchdog: the first sections add a minute or so. Say it in the script's opening lines.

To see it fail: start the old script so that section 1d falls on a five-minute mark. Then the new one, the same way.

## ID-936: what has no check yet (F-14)

Each gets a check that breaks the protection, with a control that shows a leak would have been seen.

| Protection | Today | The check |
| --- | --- | --- |
| Pinned devices while the Network Services Filter is being rebuilt by a DNS change | Nothing | Sample the route and the filter once a second through a DNS save |
| UDP and ping at boot | `check-reboot.sh` tries TCP only | Add a UDP lookup and a ping beside the TCP probe, each counted on its own |
| SECURE STARTUP | By hand | Same run, with the setting on and then off; off has to show pings getting out |
| UNINSTALL leaves nothing | By hand | Comes with ID-935 |
| DNS SETTINGS' backup and put-back | Unit tests on the command | Save a server that can't answer and see the old settings return by themselves |
| The pinned devices' DNS redirect with the tunnel down, on stock | The rule is read; the lookup isn't tried | Stop the tunnel, ask from the device's address, count packets on the internet connection |
| The boot file calls the guard | `GUARD-boot` reads its text | Run it as the firmware does, with one rule taken out, and see the rule come back |

The DNS save that changes the server has its own check in ID-918.

Three of these need a reboot or an uninstall, so they can't sit in `quick`. Put the reboot ones in `check-reboot.sh` (GRD-7), and give UNINSTALL a line in TESTING.md.

### The count of encrypted lookups

In `full` mode the script counts packets to the encrypted resolver with rules it adds to the firewall. A rebuild of the firewall wipes them. On 2026-12-19 the count was zero because the rules went in the same second as the DHCP lease arrived, and the check failed though the lookups had been encrypted.

1. In the polling loop, when a counting rule is missing, put it back and carry the count so far forward. Add up what each copy counted.
2. Say how many times it was put back. A count that rests on a rule restored after the lookups isn't evidence, so if the total is zero and the rule was ever missing, the verdict is "not settled, run again" and not a pass.

## Not covered

- Merlin's side of each. Known: Merlin isn't on the test router; ID-790 and ID-850 already wait for the next time it is, and these can be run then.

## Log

- 2026-12-19: plan written. Nothing built.
- 2026-12-19: ID-936 built, and run on the stock test router (3.0.0.4.388). What each one is, and how it was seen to fail:
  - A DNS change: `PINNED-*`, on one save and on each DNS setup in `full`. The first version sampled the route once a second and failed: `1 of 15 samples had it going by WAN`. Sampled about every 20 ms, a WAN restart deletes every routing rule for about 12 seconds and the route is the WAN for 1.4 of them, with both filter rules there throughout. So the check judges the two layers together, several times a second. With the filter switched off it fails: `10 of 131 samples had it going by WAN with 0 filter rules`.
  - UDP and ping at boot: `REBOOT-udp` and `REBOOT-ping` in `check-reboot.sh`. UDP asks a STUN server, which answers with the address it was asked from; a ping is told by its TTL. The UDP probe was shown to see the WAN: with the PC sent straight to the internet both STUN servers gave the router's own WAN address, and pinned to wgc1 neither did. Through the tunnel PIA gave UDP another exit address than it gave web traffic, so UDP is compared with its own reading from before the reboot. No real UDP leak at a boot was provoked; a leak in the recorded probes fails in `check_reboot_test.dart`.
  - SECURE STARTUP: off, pings left by the WAN at 59, 60 and 61 seconds (`REBOOT-ping-control`); on, none did.
  - UNINSTALL: its rules are read at END-1 in TESTING.md, by hand, because it clears the router's set-up.
  - The DNS put-back: `DNS-undo`. With the app's put-back disabled it fails: `lookup: @@LOOKUP failed; settings back: no`.
  - The DNS redirect with the tunnel stopped: `check-reboot.sh dns`, from the pinned device. None of 4 lookups was answered and none counted out; with the guard's rules taken out, 4 were.
  - The boot file: `GUARD-bootrun` and `GUARD-bootevent`, with a copy that doesn't call the guard as the control.
  - The count of encrypted lookups is carried through a firewall rebuild: 24 packets counted in a rebuild where the rules were wiped 5 times. The same wipe was then found to make `DNS-save` read a lost count as none, so that check now notices it, makes the save again, and says "not settled" if it happens twice.
- 2026-12-19: ID-929's question, answered: a guard run that changes the filter list took 1.4 seconds, and one that changes nothing 0.4.
