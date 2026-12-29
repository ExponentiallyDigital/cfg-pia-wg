# BACKLOG.md

Always read and follow [CHANGE-PROCESS.md](CHANGE-PROCESS.md) before changing this file.

- [1. Current Release - sequenced planned work](#1-current-release---sequenced-planned-work)
- [2. Blocked - waiting on something](#2-blocked---waiting-on-something)
- [3. Next Release - sequenced planned work](#3-next-release---sequenced-planned-work)
  - [3.1 Pending](#31-pending)
- [4. Backlog (sequenced)](#4-backlog-sequenced)
  - [4.1. Unconfirmed BUGs](#41-unconfirmed-bugs)
  - [4.2. FTR - future implementation](#42-ftr---future-implementation)
  - [4.3 Requires Merlin firmware](#43-requires-merlin-firmware)
- [5. New work items](#5-new-work-items)

---

## 1. Current Release - sequenced planned work

- ID-1293 TST: the App Store listing run's wait for Apple's pictures is seen on a real run, which continues ID-1267
  - Known: its tests use answers in the states Apple gave on 2026-12-27 (ID-1267). Build 635 changes no listing, so its release sends no pictures.
  - DoD: a listing run that sends pictures ends by saying Apple has finished with them, with their number, and the production promotion after it is not refused over a picture.
  - Now: waits for the next release that changes a store listing or picture.

- ID-1300 BLD: close pull request 127 once build 636 is on dev, without merging it.
  - Known: its package changes are in build 636, and merging it would clash with them, as pull request 120 would have (ID-1199).
  - DoD: the pull request is closed, and no package change it held is missing from dev.
  - Now: waits for build 636's commit.

- ID-1301 TST: a weekly run is seen to move the iPhone package pins, which continues ID-1298.
  - Known: the tool moved both pins on this PC on 2026-12-29. The workflow reads dev from GitHub, so it can't be run until build 636 is pushed.
  - DoD: a weekly_updates.yml run from dev passes its step Move the iPhone package pins, and the next packages pull request that needs new pins carries them and isn't a draft for that.
  - Now: waits for build 636's push.

## 2. Blocked - waiting on something

- ID-840 BLD: home_widget and workmanager_android carry a guarded `apply plugin: 'kotlin-android'`, which Flutter said on 2026-10-02 will fail the build once its check is tightened (flutter/flutter#189770), so ID-414's warning is no longer only cosmetic. Watch fluttercommunity/flutter_workmanager#748 and ABausG/home_widget#503, take each fix in the weekly packages PR, and if a Flutter release breaks the build first (the weekly Flutter PR's debug build fails), patch the two plugins through `dependency_overrides` until upstream releases.
  - Now: left open and watching (Andrew, 2026-12-12). On 2026-12-29 workmanager's issue was closed, home_widget's was still open with a one-line fix tried by a user on 23 December, and Flutter hasn't broken the build.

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

- ID-1329 DOC: follow up GitHub problem ticket [#4982447](https://help.github.com/ticket/personal/0/4982447)
  - Known: Posted Nov 10, 2026, 12:44 PM UTC.
  - DoD: ticket is actioned by GitHub.
  - Now: follow up message created Nov 16, 2026, 5:04 PM UTC, then another on Dec 11, 2026, 9:48 AM UTC.

---

## 3. Next Release - sequenced planned work

- ID-1325 ADD: a short video shows the app working, so people can see what they get before they buy the unlock.
  - Known: discussed on 2026-12-28 and no draft was made; the plan has the talk, the story and the limits. The recording for App Review (ID-456) shows a real home network and is never posted.
  - DoD: Andrew approves the captions and the finished video, it is where he chooses to show it, and the unlock screens and the quick start link to it if he wants that.
  - Plan: [plan_app-video.md](.claude/plans/plan_app-video.md)

### 3.1 Pending

---

## 4. Backlog (sequenced)

### 4.1. Unconfirmed BUGs

- ID-1313 BUG: the app's generated strings folder, lib/l10n/generated, is sometimes empty after flutter pub get, and the analysis then fails with 278 issues.
  - Known: seen twice on 2026-12-29, once in the full test, and put right by running flutter gen-l10n. It wasn't reproduced by changing the strings, by two commands at once, or in the order both failures had.

### 4.2. FTR - future implementation

- ID-1052 ADD: the app, its emails, guides and both store listings in Korean, Turkish, Thai and Vietnamese, in that order. After ID-1049.
  - Known: Andrew set the order on 2026-12-27 by market size. Korean and Thai need font work, and whether PIA and ASUS offer Vietnamese is to be checked.
  - DoD: as ID-443, for each of the four, by the steps in the plan. Andrew confirms each language's key terms before its translating starts.
  - Plan: [plan_language-playbook.md](.claude/plans/plan_language-playbook.md)

### 4.3 Requires Merlin firmware

- ID-970 ADD: DEVICES on Merlin works out which devices are online from the router's live tables and gets REFRESH, as it does on stock from build 620. Continues ID-965, which was built on stock only.
  - Known: ARCHITECTURE 6.11 records what was measured on stock and what Merlin's source says, and nothing about the station lists, the neighbour table or `arping` was measured on Merlin, which has an AiMesh list only when nodes are set up.
  - DoD: on a Merlin router DEV-23 to DEV-27 pass with the live read switched on for Merlin, and the app log and the router log each get a line for a REFRESH.
  - Plan: [plan_devices-live-list.md](.claude/plans/plan_devices-live-list.md)
  - Now: not started, and it waits for a Merlin router to be loaded; until then Merlin keeps the old rule and has no REFRESH button.

- ID-973 ADD: DEVICES deletes a stale device record on Merlin as it does on stock. Continues ID-971, which is built for stock only.
  - Known: ID-971's method kills the scanner, replaces its database file and relies on the router starting the scanner again, which stock did within about 30 seconds (ARCHITECTURE 6.11). Merlin ships the same prebuilt scanner and its source has a watchdog that starts it (`rc/watchdog.c`, line 7184 at tag 3004.388.13), and none of it was run on Merlin.
  - DoD: on a Merlin router a DELETE of an offline record stays gone through the scanner's next write, the router starts the scanner again, and the app log and the router log each get a line.
  - Now: not started, and it waits for a Merlin router to be loaded; until then Merlin has no DELETE button.

- ID-1186 TST: the router check passes on a Merlin router with the guard as it is now, which continues ID-1181.
  - Known: `scripts/check-claims.sh` last ran on Merlin on 2026-11-29, and the guard script has changed since. The hooks' permissions and the hold's lift were taken out on 2026-12-29, as they rest on Merlin's source (`run_custom_script`) and on the rebuilds of 2026-11-22 (ID-660).
  - DoD: on Merlin, with this app's guard installed by a DEVICES APPLY, the router check (MRL-10) passes, and a failure is fixed or filed as a BUG.
  - Now: waits for a Merlin router to be loaded.

---

## 5. New work items

Andrew adds new items here as he finds them, unsequenced, unprioritised, and often without an `ID-NNN`. They are triaged by the steps in [CHANGE-PROCESS.md section 5](CHANGE-PROCESS.md#5-triage).
