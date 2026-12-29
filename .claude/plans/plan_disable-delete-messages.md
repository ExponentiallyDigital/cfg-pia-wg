# Plan: DISABLE and DELETE say what happens to devices that aren't pinned (ID-1302)

Where it stands is ID-1302's own lines in CHANGELOG.md, not here.

## Why

DISABLE and DELETE named the devices pinned to a VPN and said nothing of the rest. When the VPN is the router's default connection, devices that aren't pinned carry on without a VPN, and nobody was told at the moment they could still change their mind. The watchdog's alert emails already said it (ID-844). `plan_dns.md` noted on 2026-11-20 that this had not been checked.

The messages were also too long, so the existing text is shortened in the same change.

## What it rests on

| Firmware | Statement | Evidence |
| --- | --- | --- |
| Stock | With the default VPN switched off, a device that isn't pinned uses the internet without a VPN | Measured 2026-12-28, one run, `.claude/testing/measurements/2026-12-28_default-tunnel-off` |
| Merlin | A switched-off VPN's rule falls through to the internet, or to another VPN that carries the whole network | Seen five times on 388.13_0, 2026-11-12 to 14, with devices sent to the VPN by a rule (ID-567) |
| Merlin | With the internet as the default, devices that aren't pinned go straight out | Measured 2026-11-20 (`plan_dns.md`) |
| Merlin | The default VPN itself switched off, watched from a device that isn't pinned | Not tested: skipped on 2026-11-20 because it would have exposed Andrew's devices. Inferred from the two lines above; ARCHITECTURE 6.10 states it as "as on stock" |
| Both | DELETE puts the default connection back to Internet when the VPN was the default | Stock: `_clearDefaultConnectionIfThisSlot`. Merlin: the whole-network rule is switched off (ID-606) |

## Decided by Andrew, 2026-12-29

- The wording below, on both firmwares.
- DELETE gets the warning too.
- If an existing picture shows a message that changes, only that picture is redrawn, not the set.

## The approved English

| When | DISABLE | DELETE |
| --- | --- | --- |
| With a watchdog | Stops this VPN and pauses its watchdog. Settings are kept, and ENABLE starts both again. | Deletes this VPN, its watchdog and their settings. This can't be undone. |
| Without one | Stops this VPN. Settings are kept, and ENABLE starts it again. | Deletes this VPN and its settings. This can't be undone. |
| Devices pinned to it | Laptop and Tablet will have no internet until you ENABLE this VPN or move them in DEVICES. | Laptop and Tablet will be moved to the Internet, with no VPN. Pick another VPN for them in DEVICES. |
| Pinned devices can't be read | Any device pinned to this VPN will have no internet until you ENABLE it or move the device in DEVICES. | Any device pinned to this VPN will be moved to the Internet, with no VPN. |
| It is the default connection | This is your default connection. While it's off, devices you haven't pinned will use the internet without a VPN. | Your default connection will change to Internet, so devices you haven't pinned will have no VPN. |
| The default can't be read | If this is your default connection, devices you haven't pinned will use the internet without a VPN while it's off. | If this is your default connection, it will change to Internet, and devices you haven't pinned will have no VPN. |
| Merlin, a DNS server shared with the router | The router also uses this VPN's DNS server, 9.9.9.9. While the VPN is off, the router and devices that use its DNS can't look up names. | The router also uses this VPN's DNS server, 9.9.9.9. After this, its lookups go over your internet connection, without a VPN. |

The first two rows are grey, the rest amber, and "will be moved to the Internet, with no VPN" stays red. The amber lines come in the order of the table, each only when it applies.

## How it is built

- `isDefaultConnection` in `lib/default_connection.dart`: true, false, or null when it can't be read. Stock compares `vpnc_default_wan` with the slot's index in `vpnc_clientlist`; Merlin looks for the whole-network VPN Director rule. It only reads, in one command.
- It was planned beside `pinnedDeviceNames` in the slot service. That service's reads never fail: a cut-off one comes back empty, which would have read as "the default is the internet connection" and hidden the warning. The command used instead marks its own end, so a short reply is known to be one.
- `defaultConnectionWarning` in `lib/widgets/slot_modal.dart` picks the sentence. `_effectsOf` joins it to the others for all three confirmations: DISABLE and DELETE in MANAGE, and DELETE in WATCHDOG.

## Pictures

No README or store picture shows either message: `images/02.0-router-slot-management.png` is the list of slots. So none is redrawn.

## Translations

Fourteen strings in eleven languages, and the README's DISABLE and DELETE bullets. Each is read back into English for Andrew's approval before the commit.

The Dutch red phrase said the devices are moved "bij TOEPASSEN", on APPLY. DELETE has no APPLY and moves them at once, so those words are out.

## The other pop-ups (ID-1304)

ID-1303 mended the two pop-ups where the cut was seen, not its cause: Flutter's `AlertDialog` gives its content the height that is left and no way to scroll. Andrew asked for the rest to be checked. 38 pop-ups were measured on 2026-12-29 with the phones' real fonts, in twelve languages, at 320x568, 360x640 and 412x732. At the normal text size 16 were cut:

| Pop-up | Languages cut at 320 | At 360 |
| --- | --- | --- |
| WATCHDOG, blank form | 12 | 7, and German at 412 |
| SSH key changed | 11 | 6 |
| DNS SETTINGS, use your ISP | 10 | 8 |
| WATCHDOG, PIA down, slot in use | 10 | 6 |
| ENABLE failed, with RECREATE | 10 | 6 |
| WATCHDOG, PIA down, empty slot | 10 | 5 |
| NETWORK, both speed tests | 9 | 0 |
| SETTINGS, uninstall report | 8 | 0 |
| DEVICES, order of rules on Merlin | 8 | 0 |
| WATCHDOG, new region | 6 | 0 |
| PIA server list warning | 6 | 0 |
| Router commands stuck | 5 | 0 |
| WATCHDOG, DNS changed | 2 | 0 |
| VPN still up | 2 | 0 |
| DNS SETTINGS, restore | 1, German | 0 |

At 1.3 times the normal text size 28 were cut, 8 of them even at 412.

The fix is one shared pop-up, `AppAlert`, that always scrolls. All 28 places that used `AlertDialog` now use it, and `test/unit/app_alert_used_test.dart` fails on a new one. WIDGET KEY and SECURE STARTUP scroll part of themselves and were not changed.

`test/widgets/popups_fit_test.dart` measures the 38 again and `test/widgets/settings_popups_fit_test.dart` the other two, both at the normal text size and at 1.3 times it. They use the stand-in font, which had no Russian, Arabic or kana widths and drew those letters twice as wide as a phone does, so two languages looked cut where they weren't. It has them now.

The tightest that is left: SECURE STARTUP at 320 wide and 1.3 times the text size shows about three lines of its explanation at a time, since its two choices and buttons stay in view. It scrolls to the end.

## Log

- 2026-12-29: wording approved after three passes; the build started.
- 2026-12-29: with the warning taken out on purpose, 7 tests failed; with a cut-off reply taken as whole, 1 failed. Both put back.
- 2026-12-29: a blind reader and a language reader read all eleven translations, and their corrections went in. Andrew approved the translations from [the page](https://claude.ai/artifact/RRvkjg8Sj1RASVSz73UPRW).
- 2026-12-29: the iPhone tests (4) and the signed Simulator build passed.
- 2026-12-29: a check of only the two pop-ups, on phones 320, 360 and 412 wide, found the longest warnings cut off at the bottom in all twelve languages. The text now scrolls (ID-1303). That came after the full test and the iPhone run, so both are due once more before the commit, and the README's figures with them.
