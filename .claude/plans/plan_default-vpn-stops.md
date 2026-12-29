# Plan: what happens to an unpinned device when the default VPN stops (ID-1283)

Where it stands is ID-1283's own lines in BACKLOG.md or CHANGELOG.md, not here.

## The question

If my default VPN stops, is a device I haven't pinned blocked, or on the internet without the VPN? README 5.4.3 says only that such a device gets "no such promise". The answer depends on why the VPN stopped, and no section says so in one place.

## What is known

| The default VPN | A device that isn't pinned | Rests on |
| --- | --- | --- |
| Is up but not answering | No internet, name lookups included | Stock, measured 2026-12-12, one run (ID-844, ID-847's BRK-12): the default's rules stayed, a PC's lookup timed out and its ping lost 3 of 3 |
| Is switched off | On the internet without the VPN | Stock, measured 2026-12-28, one run (`.claude/testing/measurements/2026-12-28_default-tunnel-off`): the default's rules went, and the route became the internet connection until the tunnel was back |
| Is deleted | On the internet without the VPN | The app puts the default back to the Internet, and its prompt says so (README 5.2) |
| Is being rebuilt or restarted | May be on the internet without the VPN, for about a second | Inferred for the default. Measured on 2026-09-24 for another tunnel, whose device went out through the default for about a second |

On Merlin nothing was measured for this exact case. By its source and the readings in ARCHITECTURE 6.10:

- Switched off: the same as stock, because Merlin removes the tunnel's kill switch with it (ID-567).
- Down or being rebuilt while switched on: held if that tunnel's own kill switch is on, and otherwise out by the internet connection. The app's guard covers only devices that are pinned: for a whole-network rule, `wanted()` in `lib/merlin_guard.dart` adds a rule for the router's own address and nothing for the devices.

## The approved wording for README 5.4.3

Andrew approved this on 2026-12-29, and its eleven translations in advance. They are still read back against the English before the commit, and anything that can't be said the same way in a language is shown to him.

> **If your default VPN stops, is a device you haven't pinned blocked, or on the internet without the VPN?** It depends on why it stopped:
>
> - **It isn't answering**, for example because PIA has changed its login: the device has no internet until the VPN is working again.
> - **You switched it off, or deleted it:** the device is on the internet without the VPN.
> - **It's being rebuilt or restarted:** the device may be on the internet without the VPN for about a second. On Merlin, that tunnel's own kill switch prevents this.
>
> A pinned device is blocked every time, except when you delete its tunnel, which moves it to the Internet. So pin the ones you care about.

It goes under the IMPORTANT box, and the box's sentence "Devices that only _follow_ the default get no such promise, so pin the ones you care about" then points to it.

## What changes

1. README.md 5.4.3, with the approved wording.
2. The eleven translated READMEs, each read back against the English. Button and screen names come from the app's own strings.
3. ARCHITECTURE 6.8.10: a second table, for a device that isn't pinned, with each case, its date, how many runs it rests on, and which firmware. The restart row and the Merlin rows are written as inferred.

No new router test, no app change and no picture.

## Log

- 2026-12-29: plan and draft written from the records, and the wording approved. Nothing is built.
- 2026-12-29: built: the twelve READMEs and the table in ARCHITECTURE 6.8.10.
