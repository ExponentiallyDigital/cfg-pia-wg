# Plan: the screens' narrative text (ID-1327, ID-1328)

Where they stand is in their own lines in BACKLOG.md or CHANGELOG.md, not here.

On 2026-12-29, after the pop-ups (ID-1326), Andrew asked for the narrative text of every screen to be read for what is unclear, wrong or verbose. 317 strings of seven words or more were read in English. Emails, the unlock screen, the home screen widget and the licence text were left out.

## ID-1327: the texts

### Root cause

Each wrong text was true when it was written, and the feature under it changed: the certificate has come with the app since build 617 (ID-927), so nothing downloads it. "Nothing is stored on this device" overlooks the store software's own copy of its answer (`lib/entitlement.dart`). Merlin's kill switch holds a device only while it is on.

### Where else

Andrew's answer: "All other suggestions approved.", with the README correction among them. README section 9 says the router downloads PIA's certificate from GitHub, and that sentence is looked for in the eleven translations too.

### Decisions, Andrew, 2026-12-29

- The texts below are approved, with his changes in them. "eg. set the clock" stays as it is.
- RESTORE PURCHASE names the account of the phone it is on: Google on Android, Apple on an iPhone.
- SECURE STARTUP isn't shown on Merlin. The row has been hidden since ID-356 once the router is known to be Merlin. Until the app has connected it can't know, so the row shows then, and says why there is nothing to change.
- The pop-up of REMOVE CACHED PIA SERVERS says "this device" too, to match its note.

### The texts

- `setDeleteCertBody`: Removes PIA's certificate from your router. The watchdog writes its own copy again at its next rebuild.
- `setMerlinKillSwitch`: SECURE STARTUP is for stock firmware. On Merlin, each VPN's own kill switch does this while it's on.
- `setRestoreNote`: Recovers the unlock on a new phone or after a reinstall. The purchase is bound to your Google account. (Apple account on an iPhone.)
- `setUninstallNoteStock`: Removes everything the app put on your router and restores the boot scripts it replaced. Your VPN tunnels are left alone.
- `wdDeployingAnyway`: Could not check the PIA credentials: {reason}. Deploying anyway.
- `dnsOverlapMerlin`: Your router uses this address for its own lookups. They go through this VPN while it's on, and halt if it stops answering. While it's off or being rebuilt, the router refuses them, except in the first two minutes after a reboot. If your default connection is the Internet, this also applies to devices that you haven't assigned. To avoid this, give the router and this VPN different DNS servers.
- `devIpv6Warning`: IPv6 is enabled on your router, and this app doesn't support it. Devices on a tunnel can still reach the internet over IPv6, outside the tunnel. Turn it off in the router: IPv6, Connection type, Disable.
- `dnsRulesRoleMerlin`: Merlin needs no rules here: it sends the router's own lookups through the first tunnel to start. The app's guard adds a rule for each running tunnel that shares a DNS address with the router. {section} says which tunnel carries them.
- `dohHoldHint`: This VPN and the router use the same DNS servers. Without a DoH server here, their lookups go over your internet connection during each rebuild. Choose one to prevent that.
- `dohClashSlot`: This VPN uses the same address for DNS. If its tunnel breaks, the watchdog can't look up PIA to repair it. Choose another address.
- `dohNoteDefault`: The watchdog looks up PIA through this server, encrypted. The URL needs a name, not an IP address. Leave both empty to use ordinary, unencrypted DNS.
- `dohClashRouter`: The router uses this address for its own encrypted DNS. If a VPN uses it too, the watchdog's lookups go through that tunnel. Choose an address nothing else uses.
- `dohClashOthers`: {slots} uses this address for DNS. If its tunnel breaks, this watchdog can't look up PIA. Choose an address no VPN uses.
- `dnsUnpinnedUnknown`: the router's own lookups fail, and so may those of devices that aren't assigned
- `setSecureNotApplied`: Secure startup is saved but not active yet. It starts when a tunnel next starts or stops, or the router restarts.
- `dnsSavedLater`: Saved. The router uses it from its next network restart, such as a reboot. The app doesn't do that for you, as it drops every tunnel for a minute; use REBOOT ROUTER in SETTINGS.
- `setRemoveListsNote`: Removes PIA's last verified server list from your router and this device.
- `slotCreated`: wgc{slot} created. It's off: tap ENABLE to start it.
- `dmStickWhat`: The Download Master folder is missing. The USB stick may have been removed or ejected, or it's faulty.
- `dmStickDoHelp`: Reconnect, remount, or replace the stick, or reinstall Download Master: see {help}.
- `dmStickDo`, the same sentence in APP LOG and ROUTER LOG (approved by Andrew later on 2026-12-29): Reconnect, remount, or replace the stick, or reinstall Download Master.
- `devScanTooSoon`: ASUS only allows a refresh every ten minutes. This is the current list:
- `dnsWatchdogsNote`: A watchdog reaches its own DNS server over your internet connection, unless a tunnel carries that address. That lets it rebuild a tunnel that's down.
- `setUninstallNoteMerlin`: Removes everything the app put on your router. Your VPN tunnels are left alone.

## Approval, Andrew, 2026-12-29

"All approved, translations are pre-approved. One comment, it's often called "the Internet" in English, but acceptable to say "no internet" etc. Write all of this into the plan file then "Go for 1327 and 1328"."

- **"the Internet" has a capital.** Without "the" it stays lower case: "no internet", "internet connection", "your real internet address". This is done in the same English texts as ID-1328, so that they agree with each other. The translations follow their own languages and don't change.
- SECURE STARTUP's row stays as it is, and its message says why there is nothing to change on Merlin.
- The work items say "concise" and not "short".

## ID-1328: "assigned" in place of "pinned"

Andrew, 2026-12-29: "I think we should remove "pinned" everywhere and use "assigned"", as it is slang to someone whose first language isn't English, and it goes into this release. The eleven translations have always said "assigned", so only the English changes; each changed string's translation is read against it and recorded.

What a user reads, counted that day: 42 strings in the app and 11 in the emails, README (110 uses), QUICKSTART (13, both diagrams among them), ROUTER-DNS (75) and both store descriptions (4 each). `dnsSpkiNote` is about a key and keeps "Pins". ARCHITECTURE, TESTING and BUILDING are for whoever works on the app and stay as they are, as do old release notes.

- "pinned" is "assigned", "pin" is "assign", "unpinned" and "not pinned" are "not assigned".
- A device can also be assigned to Internet, with no VPN. Where that would make a sentence wrong, it says "assigned to a VPN" or "assigned to a tunnel".
- README 5.4.1's heading changes, and its old address keeps working, since the translations and older copies of the app link to it.

## ID-1332: a full stop between two warnings

Seen on 2026-12-29 in `images/04.8-other-vpn-director-rules.png`: "APPLY puts it back A rule you didn't make (wanpin) may override this assignment". Andrew: "agreed there is a missing full stop."

### Root cause

A device's row on DEVICES can show up to three warnings, joined with a space (`lib/widgets/device_assignment_screen.dart`, `parts.join(' ')`). Five of the ones that can come first were written to stand alone, and end without a full stop in most languages: `devPinnedGone`, `devPinnedGoneOpen`, `devGuardMissing`, `devTunnelDownBlocked` and `devExitTraffic`.

### Where else

Can't apply elsewhere: on that screen this is the one place where whole warnings are joined, and the two that can follow, `pinReservationDiffers` and `devForeignRule`, end with a full stop. Other screens were not searched for the same thing.

### The fix proposed

Where the row joins its warnings, one that doesn't end a sentence gets its language's full stop (a full-width one in Japanese and Chinese). So no text or translation changes, a warning on its own looks as it does now, and one added later can't bring the fault back. Picture 04.8 is then out of date by that one mark, in each language that lacked it.
