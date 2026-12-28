# BACKLOG.md

Always read and follow [CHANGE-PROCESS.md](CHANGE-PROCESS.md) before changing this file.

- [1. Current Release - sequenced planned work](#1-current-release---sequenced-planned-work)
- [2. Blocked - waiting on something](#2-blocked---waiting-on-something)
- [3. Next Release - sequenced planned work](#3-next-release---sequenced-planned-work)
  - [3.1 Pending](#31-pending)
- [4. Backlog (sequenced)](#4-backlog-sequenced)
  - [4.1. Unconfirmed BUGs](#41-unconfirmed-bugs)
  - [4.2. FTR - future implementation](#42-ftr---future-implementation)
    - [4.2.1 Translations](#421-translations)
    - [4.2.2 On hold](#422-on-hold)
    - [4.2.3 Requires Merlin firmware](#423-requires-merlin-firmware)
- [5. New work items](#5-new-work-items)

---

## 1. Current Release - sequenced planned work

- ID-1224 ADD: the unlock purchase's name and description go to App Review now in all twelve planned languages.
  - Known: they are German, Arabic, Dutch, Traditional Chinese, Portuguese (Brazil), Turkish, Japanese, Korean, Russian, Italian, Thai and Vietnamese (ID-1050, ID-1049, ID-1052). An approved language can't fail the promotion (ID-1209).
  - DoD: Andrew approves each translation, and App Store Connect shows all twelve approved.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)
  - Now: read in App Store Connect on 2026-12-28 after 0.8.264 was approved: the twelve planned languages and Simplified Chinese are still In Review, and the other five are Approved. None is refused; read the page again later.

## 2. Blocked - waiting on something

- ID-1207 TST: see the weekly job verify jq's signature, which continues ID-1173.
  - Known: the step runs only when jq has a version newer than the pinned 1.8.2, and there was none on 2026-12-26.
  - DoD: a weekly run that offers a new jq shows its signature verified.

- ID-840 BLD: home_widget and workmanager_android carry a guarded `apply plugin: 'kotlin-android'`, which Flutter said on 2026-10-02 will fail the build once its check is tightened (flutter/flutter#189770), so ID-414's warning is no longer only cosmetic. Watch fluttercommunity/flutter_workmanager#748 and ABausG/home_widget#503, take each fix in the weekly packages PR, and if a Flutter release breaks the build first (the weekly Flutter PR's debug build fails), patch the two plugins through `dependency_overrides` until upstream releases.
  - Now: left open and watching (Andrew, 2026-12-12). `workmanager_android` 0.10.10, taken by ID-1109, cleared its warning, and build 631's release run warned about `home_widget` only (its issue #503 was open on 2026-12-26). Flutter hasn't broken the build.

- ID-899 BLD: Kotlin moves from 2.4.21 to 2.5.0 once the CodeQL security check supports it. It was held back by ID-841, after CodeQL refused 2.5.0 in build 607's trial build.
  - Known: ID-841 and ID-842; read 2026-12-18, CodeQL's supported-compilers list for its latest CLI (v2.27.7) still says "Kotlin 1.8.0 to 2.4.2x", and 2.5.0 is the newest Kotlin on Maven, with 2.4.21 the newest 2.4.x.
  - DoD: `android/settings.gradle.kts` names the newer Kotlin, the Gradle lockfile is regenerated, and the CodeQL job and the release pull request's bundle pass on it.
  - Now: can't be done yet: on 2026-12-27 CodeQL's newest release, 2.27.7, still stops at Kotlin 2.4.2x. The weekly Android tools job (ID-842) opens the pull request when that changes, and this closes when it merges.

- ID-998 CHG: continues ID-991: the device name in a widget key is seen on real devices, and an iPhone gives the user's own name.
  - Known: ID-991 reads Android's device name with no permission, and iOS gives "iPhone" until Apple grants an entitlement that the plan expects may be refused.
  - DoD: a key generated on the emulator or a phone, and on an iPhone, shows its name on the router; the privacy page on the website is updated; and Apple's answer to the entitlement request is recorded.
  - Plan: [plan_unlock-and-help.md](.claude/plans/plan_unlock-and-help.md)
  - Now: on 2026-12-22 build 622 saved the device's name on Android and "iPhone" with the date on an iPhone, as expected without the entitlement. Apple's automatic reply to the request of 2026-12-21 says it could take a couple of weeks.

- ID-1117 BUG: find out why a tester's DNS STATUS showed the forwarder's settings file as "(not present)".
  - Known: our test router shows the file correctly, and since build 628 the screen looks for the file the router is really using. Nothing can be investigated until the tester reports from that build or later.
  - DoD: Andrew asks the tester to update to build 630 and send what DNS STATUS shows (its COPY button), and the cause is recorded, or that the newer build shows the file.
  - Now: TestFlight shows DP installed 0.8.262 (632) on 2026-12-27, so the update is done. Still to come: what DNS STATUS shows, which Andrew asks DP for. Messaged DP 2026-12-27, pending response.

- ID-1180 OPS: mailsend-go publishes a signature or attestation, so its pin can be checked independently.
  - Known: asked for on 2026-12-26 in https://github.com/muquit/mailsend-go/issues/79, and until then an update's pull request stays a draft.
  - DoD: the weekly job verifies what they publish.
  - Now: the developer answered on 2026-12-27: releases are built locally, so they are considering signing the checksums file with minisign, for a future release. If they do, the weekly job checks that signature.

- ID-1259 BLD: run the command that lists what is waiting at Apple against the real App Store Connect
  - Known: continues ID-1256, whose command is tested on recorded answers only. Apple's key is on GitHub alone, and the workflow that has it runs from main.
  - DoD: after build 634 is merged, app_store_listing.yml runs with waiting_only and its count matches the one App Store Connect's own page shows.
  - Now: run again on 2026-12-28: the command says nothing is waiting, while the page shows 13 purchase wordings In Review. It marks all 18 with a question mark, since Apple's answer gives every one the same state.

- ID-1272 DOC: the new privacy page goes on the website when build 635 is in both stores, which continues ID-1269.
  - Known: the page says REMOVE deletes the widget's last status, which 0.8.264 and earlier don't do (ID-1270).
  - DoD: Andrew uploads play-store/privacy.html once 0.8.265 is live in both stores, and the live page matches the file.
  - Plan: [plan_privacy-ios.md](.claude/plans/plan_privacy-ios.md)
  - Now: waits for build 635's release.

- ID-1279 BLD: the quality workflow's Python test step passes on GitHub from scripts/tests, the rest of ID-1278.
  - Known: the same command passes on this PC with 129 tests, and ci_config_test.dart holds the workflow to it.
  - DoD: the step named Release script tests is green on the first run after build 635 is pushed.
  - Now: waits for build 635's push.

- ID-1285 TST: see a link open the closed app with the saved router address, which continues ID-1284.
  - Known: the fix is in build 635 with four tests, and a debug build can't verify a link, so only a released or test-track build shows it.
  - DoD: with the app exited, a link to DEVICES shows the saved address in the connect box on the Android phone and on an iPhone.
  - Now: on 2026-12-28 Andrew saw it work on a debug build: with the app closed the DEVICES link showed the saved router address, and the watchdog, dns, network, settings and router-log links opened too. Still waits for build 635 to reach the stores' test tracks, then Andrew taps the link on the Android phone and an iPhone.

- ID-1293 TST: the App Store listing run's wait for Apple's pictures is seen on a real run, which continues ID-1267
  - Known: its tests use answers in the states Apple gave on 2026-12-27 (ID-1267). Build 635 changes no listing, so its release sends no pictures.
  - DoD: a listing run that sends pictures ends by saying Apple has finished with them, with their number, and the production promotion after it is not refused over a picture.
  - Now: waits for the next release that changes a store listing or picture.

---

## 3. Next Release - sequenced planned work

- ID-1273 DOC: README section 10 names where an iPhone keeps the widget's key, and not only Android's Keystore.
  - Known: README.md says Keystore-backed secure storage, and the translated READMEs follow it (plan_privacy-ios.md). Section 5.13 has the iPhone's side already.
  - DoD: every README says it is the Keychain on iPhone and iPad and that deleting the app leaves it there, in wording Andrew approves.
  - Plan: [plan_privacy-ios.md](.claude/plans/plan_privacy-ios.md)

- ID-1282 TST: the live tests can log in to the router with the SSH key, so Claude can run them unattended.
  - Known: they log in through openSshClient (lib/router_slot_service.dart), which takes only a password. Claude's own commands use the key, through scripts/router.sh.
  - DoD: each live test runs with the key and no password set, and one still logs in with the password as the app does. No password or key is written to a log.

- ID-1283 DOC: README 5.4.3 and ARCHITECTURE say what devices that follow the default connection get while its tunnel is down, case by case.
  - Known: both say only that they fall through. On stock an expired tunnel keeps its routes, so they are blocked (ARCHITECTURE 6.8.12), and with that tunnel also carrying the router's lookups, names stop too: rules at 1010 and 1011, read on the router 2026-12-28.
  - DoD: each case is measured from an unpinned device with the default tunnel expired, switched off and being rebuilt, by name and by address. Both documents say what was seen.
  - Now: the switched-off case was measured on stock on 2026-12-28, one run of about 38 seconds: from an unpinned PC, 57 of 57 checks by address went out of the WAN and names failed. The expired and rebuilding cases are still to be measured.

### 3.1 Pending

---

## 4. Backlog (sequenced)

### 4.1. Unconfirmed BUGs

- ID-1290 BUG: on stock firmware, someone who unlocks the app from WATCHDOG's CREATE/EDIT may be told jq is missing instead of being offered the helper programs.
  - Known: read from the code on 2026-12-28, not seen: the install offer comes only when WATCHDOG or MANAGE connects, and is skipped while the app is locked (lib/widgets/router_slots_screen.dart), while the form that opens after the purchase only reports it (lib/watchdog_dialog.dart). Opening WATCHDOG again should bring the offer.
  - DoD: after an unlock from CREATE/EDIT the app offers the helper programs before the form opens. A test starts locked with no helpers and unlocks from there.

### 4.2. FTR - future implementation

#### 4.2.1 Translations

- ID-1052 ADD: the app, its emails, guides and both store listings in Korean, Turkish, Thai and Vietnamese, in that order. After ID-1049.
  - Known: Andrew set the order on 2026-12-27 by market size. Korean and Thai need font work, and whether PIA and ASUS offer Vietnamese is to be checked.
  - DoD: as ID-443, for each of the four, by the steps in the plan. Andrew confirms each language's key terms before its translating starts.
  - Plan: [plan_language-playbook.md](.claude/plans/plan_language-playbook.md)

#### 4.2.2 On hold

`<none>`

#### 4.2.3 Requires Merlin firmware

- ID-790 TST: check DNS SETTINGS, DNS PATHS and DNS STATUS on a Merlin router the next time one is loaded, since their wording was measured on stock only. Raised 2026-11-30 by Andrew.
  - DoD: each line, tag, sentence and help text of the three screens is read against the Merlin router, including the ENCRYPTION help (Merlin's own lookups can go through dnsmasq and stubby), the lines for devices assigned under VPN Director, and WHAT CARRIES; every one that does not hold is fixed or filed as an item, and the result is added to the plan's dated log.
  - Plan: [plan_dns-screens.md](.claude/plans/plan_dns-screens.md)

- ID-850 TST: ID-784's REMOVE on a Merlin router the next time one is loaded: a VPN Director rule to a WireGuard tunnel for an address no device holds, added by hand, removed with DEVICES' REMOVE and APPLY, and the rule list and `ip rule` read back without it, then the rules put back as saved. Raised 2026-12-12, as the Merlin half of ID-849; stock passed that day.
  - DoD: the rule shows in the warning with REMOVE, is gone from both after APPLY, and the rules match the saved copy at the end; a failure is fixed or filed as a BUG.

- ID-970 ADD: DEVICES on Merlin works out which devices are online from the router's live tables and gets REFRESH, as it does on stock from build 620. Continues ID-965, which was built on stock only.
  - Known: ARCHITECTURE 6.11 records what was measured on stock and what Merlin's source says, and nothing about the station lists, the neighbour table or `arping` was measured on Merlin, which has an AiMesh list only when nodes are set up.
  - DoD: on a Merlin router DEV-23 to DEV-27 pass with the live read switched on for Merlin, and the app log and the router log each get a line for a REFRESH.
  - Plan: [plan_devices-live-list.md](.claude/plans/plan_devices-live-list.md)
  - Now: not started, and it waits for a Merlin router to be loaded; until then Merlin keeps the old rule and has no REFRESH button.

- ID-973 ADD: DEVICES deletes a stale device record on Merlin as it does on stock. Continues ID-971, which is built for stock only.
  - Known: ID-971's method kills the scanner, replaces its database file and relies on the router starting the scanner again, which stock did within about 30 seconds (ARCHITECTURE 6.11). Merlin ships the same prebuilt scanner and its source has a watchdog that starts it (`rc/watchdog.c`, line 7184 at tag 3004.388.13), and none of it was run on Merlin.
  - DoD: on a Merlin router a DELETE of an offline record stays gone through the scanner's next write, the router starts the scanner again, and the app log and the router log each get a line.
  - Now: not started, and it waits for a Merlin router to be loaded; until then Merlin has no DELETE button.

- ID-1036 TST: a Merlin router is seen to connect with build 623's SSH settings.
  - Known: ID-1019 and ID-1028 were checked on stock only; the Merlin source offers curve25519 and HMAC-SHA2.
  - DoD: an app login and a widget refresh on a Merlin router succeed.
  - Now: waits for a Merlin router to be loaded.

- ID-1077 TST: continues ID-1051 and ID-1074: Spanish emails and an accented subject are read as they arrive from a Merlin router.
  - Known: stock is read by ID-1070 and ID-1074; the Merlin script and its headers have not been run.
  - DoD: test, alert and fault emails read correctly, subject and body, and the app log and router log show the save.
  - Now: waits for a Merlin router to be loaded.

- ID-1186 TST: see the Merlin changes from the security review work on a Merlin router, which continues ID-1181.
  - Known: the start-up hooks' permissions, the DNS hold's lift and the guard's install are tested against a stand-in only.
  - DoD: on Merlin the hooks are root-only after a deploy, the router check passes, and a rebuild lifts and restores the hold.

---

## 5. New work items

Andrew adds new items here as he finds them, unsequenced, unprioritised, and often without an `ID-NNN`. They are triaged by the steps in [CHANGE-PROCESS.md section 5](CHANGE-PROCESS.md#5-triage).
