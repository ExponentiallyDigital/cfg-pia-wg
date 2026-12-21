# Plan: the unlock, HELP targets and related fixes (ID-989 to ID-996)

Written 2026-12-21 from a reading of the code; nothing here has been built. Status lives in BACKLOG.md and CHANGELOG.md, not in this file.

## ID-989, the purchase screen's HELP

- `lib/widgets/paywall.dart` gives its HELP button `kHelpSettings` for every pitch and on every platform, so it opens README 5.9. It is not particular to iPhone or to DEVICES APPLY.
- The fix is a new README section with its own `help-unlock` anchor: what the unlock does, what stays free, one lifetime payment, restore, and that buying it supports the developer.
- The section does not mention or link donations (README section 12). Inferred risk: App Store guideline 3.1.1 treats a link to another way of paying as grounds for rejection, and this page is opened from the purchase screen.

## ID-990, the widget key

- `_widgetKey`, `_generate` and `_remove` in `lib/screens/settings_screen.dart` have no unlock check, on either platform.
- The pattern to follow is `_maxActiveVpns`: ask "paid first", before router credentials. The dialog still opens for a locked user, since reading is free.
- Decided by Andrew, 2026-12-21: GENERATE needs the unlock, REMOVE stays free, as removal does elsewhere.
- One new `Pitch` string, with its own app log name.

## ID-991, the name in the widget key's comment

- `widgetKeyComment` in `lib/widget_key.dart` writes `cfg-pia-wg-widget <platform> <date>`, and its comment (ID-940) says never the device's name, because the router's web page shows the line to anyone who opens it.
- From iOS 16, `UIDevice.name` returns "iPhone" or "iPad" unless Apple grants the `user-assigned-device-name` entitlement, which is applied for with screenshots ([Apple's entitlement page](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.device-information.user-assigned-device-name), found by web search 2026-12-21, not tested here).
- Decided by Andrew, 2026-12-21: the app looks the name up on both platforms and never asks the user. Any new permission is declared in both stores and on the hosted privacy page.
- The line becomes `cfg-pia-wg-widget <name>`. A widget line is recognised by the start of its comment, so a name after it breaks neither REMOVE nor UNINSTALL. The name is cut to characters safe in `authorized_keys` and kept short, since the router's web page box takes 2999 characters.
- iOS: Apple's criteria (read 2026-12-21) are that the name is visible in the app's UI (screenshots needed), powers a multi-device feature, is available to all or the vast majority of users, is not used for tracking, and is not shared with third parties. Inferred risk: the widget key is optional and GENERATE will need the unlock, so "the vast majority of users" may get it refused.
- Order: build the lookup with the popup showing the name, then Andrew submits Apple's request with screenshots. Without the grant an iPhone reads "iPhone" and an iPad "iPad".
- Declarations, 2026-12-21: no permission added (Android's `Settings.Global` and iOS's `UIDevice.name` need none). The name goes only to the user's router, so neither store's data answers change (inferred from their meaning of "collect"); the privacy page says the app reads it.
- When iOS gives only "iPhone", "iPad" or "iPod touch", the day follows it in the key's comment.
- Emulator run, 2026-12-21: the router's key line ended with the emulator's device name, in NVRAM and the live file, no widget key line in the router log held it, and Andrew saw the popup's line. The screen text reader did not list that line, so its absence from a dump says nothing.
- The entitlement request was submitted on 2026-12-21. Apple's answer is awaited.
- A granted entitlement changes signing, so it needs a trial build (ask Andrew first).
- Android: the device name is expected to be readable with no permission (inferred, to be checked on a device).
- To check before declaring anything: the name goes only to the user's own router, so neither store's data-collection answers are expected to change (inferred). The privacy page (`play-store/privacy.html`) says the app reads it.

## ID-992, SECURE STARTUP

- `_secureStartup` has no unlock check, deliberately: its comment says "Free, like the guard it completes: protection is never behind the paywall" (ID-356).
- Decided by Andrew, 2026-12-21: it is a write to the router, like DNS SETTINGS, so SAVE needs the unlock in both directions. The `_secureStartup` comment and any README text saying it is free change with it.
- Consequence: someone who turned BLOCK on while it was free, and hasn't paid, can't turn it off with this row.
- Reading the current choice stays free. The unlock check goes on SAVE.

## ID-993, HELP targets

- Cause found: `_confirm` in `lib/widgets/slot_modal.dart` passes `kHelpManage` for every popup, WATCHDOG's DISABLE and DELETE included. The anchor should come from the mode's destination.
- `test/unit/help_anchors_test.dart` checks that an anchor exists in README and that a HELP button is present, not that the anchor suits the button.
- Audit every `dialogActions`, `dialogButtons`, `HelpButton`, `logHelpButton` and `helpAnchor:` call site, list each with the section it should open, and fix the list here as it is done.

The audit of 2026-12-21, the same list as `test/unit/help_anchors_test.dart` holds. Each target opens its own screen's section unless said:

- ABOUT and the licences page: `help-about`. APP LOG: `help-app-log`. ROUTER LOG: `help-router-log`. NETWORK: `help-network`. STANDALONE: `help-standalone`. The main menu's HELP and the quick start offer: `contents`.
- DNS, DNS SETTINGS, PATHS and STATUS: `help-dns`.
- SETTINGS and its popups: `help-settings`. HOME SCREEN WIDGET KEY's popups: `help-widget-key`.
- MANAGE's popups, the slot editor, its region picker and the connectivity check targets: `help-manage`. Fixed: the check targets opened `help-watchdog`.
- WATCHDOG's popups, the watchdog form and its log: `help-watchdog`, or `help-email` on the form with alerts on. Fixed: DISABLE, DELETE and the other shared popups opened `help-manage`.
- DEVICES and its popups: `help-devices`, and `help-devices-delete` for DELETE.
- The exit question: `help-exit`. Errors and warnings: `help-notes`. The firmware notice: `help-prerequisites`. The helper binaries offer: `help-binaries`.
- The purchase screen: `help-unlock` (ID-989).
- A login prompt opens the section of the screen that asked for it.

## ID-994, keys in a copied log

- The router log holds dropbear's "Pubkey auth succeeded ... key SHA256:..." lines, seen in saved stock readings. `lib/router_log_scrub.dart` has no pattern for a fingerprint or a public key line.
- The app log holds the router's own host key fingerprint ("Router SSH key recorded (SHA256:...)", `recordFirstHostKey`), and `scrubSecrets` leaves it in.
- Neither is a credential: nothing can log in with a fingerprint or a public key. Both are stable identifiers that could connect two posts to one person, which is the kind of thing ID-937 takes out.
- No private key is written to either log, as far as the code read shows (inferred).
- APP LOG's COPY (`_copy` in `lib/screens/log_screen.dart`) copies the lines as they are: `scrubRouterLog` is used by ROUTER LOG only, so only the session's secrets, removed as lines are written, are missing from it.
- Decided by Andrew, 2026-12-21: take fingerprints and public key lines out on COPY in both logs, leaving the screen as it is, and run APP LOG's COPY through the same clean-up as ROUTER LOG's.

## ID-995, the main menu swipe

- The menu is `AppScaffold(fillViewport: true)` in a `SingleChildScrollView`. The cause is not yet found; which device showed it is to be confirmed.

## ID-996, the speed test on iOS

- Andrew saw the test end with the orange "no figure" line when the iPhone's screen turned off. The app's words are "The test gave no figure through this tunnel." and "The test gave no figure over the internet connection.".
- That iOS suspending the app is the reason is inferred.
