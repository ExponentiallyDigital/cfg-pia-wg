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

- ID-1136 BUG: redraw the pictures, because many Chinese ones show boxes with a cross in place of characters.
  - Known: seen by Andrew and measured by shape on 2026-12-26, in the first three pictures of the Chinese store sets and 13 of the Chinese README's. The font itself is fixed in ID-1158.
  - DoD: the check finds no boxes, the same screens show none in Chinese on the emulator, and the redrawn set is published to both stores.
  - Now: not started; the set is redrawn once, after all wording is final, and Andrew is content for the pictures to wait.
  - Plan: [plan_screen-checks.md](.claude/plans/plan_screen-checks.md)

- ID-1166 TST: see whether SonarCloud accepts branch data, which continues ID-719.
  - Known: the job strips the branch records before SonarCloud reads the file, and trying the full file needs a pushed branch.
  - DoD: SonarCloud's answer to the full file on a throwaway run is recorded, and if it takes it the job passes it.
  - Now: trying it with a draft pull request from `try/build-632`, closed without merging.

- ID-1173 TST: see the release and weekly workflow changes work on GitHub, which continues ID-1170.
  - Known: tests read the workflow files, and nothing has run them, jq's signature check and the signing after the build included.
  - DoD: a trial build with the listing box only checks the files, a weekly run verifies jq, and a re-run release skips an upload Play already has.

- ID-1142 BLD: see the App Store's new purchase-language check read Apple's real answer, which continues ID-1139.
  - Known: it has only been run against a fake, and `promote.yml` can be run as a dry run from `dev` once pushed.
  - DoD: a production dry run for the App Store only prints each of the purchase's languages with its state.

- ID-1169 ADD: publish the approved search wording to both store listings, which continues ID-1033.
  - Known: the wording is in the files, and Google Play's title is set by hand in its console because the listing workflow keeps the old one.
  - DoD: both store pages show the new name, short description, subtitle and keywords.
  - Now: the new name is in the files; it is published after the release.

- ID-1165 ADD: see the links open the released app, from a real alert email too, which continues ID-882.
  - Known: a debug build can't verify a link, and the fallback page has been live at all fourteen addresses since 2026-12-26.
  - DoD: the page is live at each address, a released build opens its screens on Android and iPhone, and a link to WATCHDOG is seen to work from an email read in Gmail.
  - Plan: [plan_deep-links.md](.claude/plans/plan_deep-links.md)

## 2. Blocked - waiting on something

- ID-1180 OPS: mailsend-go publishes a signature or attestation, so its pin can be checked independently.
  - Known: asked for on 2026-12-26 in https://github.com/muquit/mailsend-go/issues/79, and until then an update's pull request stays a draft.
  - DoD: the weekly job verifies what they publish.

- ID-840 BLD: home_widget and workmanager_android carry a guarded `apply plugin: 'kotlin-android'`, which Flutter said on 2026-10-02 will fail the build once its check is tightened (flutter/flutter#189770), so ID-414's warning is no longer only cosmetic. Watch fluttercommunity/flutter_workmanager#748 and ABausG/home_widget#503, take each fix in the weekly packages PR, and if a Flutter release breaks the build first (the weekly Flutter PR's debug build fails), patch the two plugins through `dependency_overrides` until upstream releases.
  - Now: left open and watching (Andrew, 2026-12-12). `workmanager_android` 0.10.10, taken by ID-1109, cleared its warning, and build 631's release run warned about `home_widget` only (its issue #503 was open on 2026-12-26). Flutter hasn't broken the build.

- ID-899 BLD: Kotlin moves from 2.4.21 to 2.5.0 once the CodeQL security check supports it. It was held back by ID-841, after CodeQL refused 2.5.0 in build 607's trial build.
  - Known: ID-841 and ID-842; read 2026-12-18, CodeQL's supported-compilers list for its latest CLI (v2.27.7) still says "Kotlin 1.8.0 to 2.4.2x", and 2.5.0 is the newest Kotlin on Maven, with 2.4.21 the newest 2.4.x.
  - DoD: `android/settings.gradle.kts` names the newer Kotlin, the Gradle lockfile is regenerated, and the CodeQL job and the release pull request's bundle pass on it.
  - Now: left open and watching: the weekly Android tools job (ID-842) opens the PR itself when CodeQL's list takes in 2.5.0, so this item is the reminder and is closed when that PR merges.

- ID-998 CHG: continues ID-991: the device name in a widget key is seen on real devices, and an iPhone gives the user's own name.
  - Known: ID-991 reads Android's device name with no permission, and iOS gives "iPhone" until Apple grants an entitlement that the plan expects may be refused.
  - DoD: a key generated on the emulator or a phone, and on an iPhone, shows its name on the router; the privacy page on the website is updated; and Apple's answer to the entitlement request is recorded.
  - Plan: [plan_unlock-and-help.md](.claude/plans/plan_unlock-and-help.md)
  - Now: on 2026-12-22 build 622 saved the device's name on Android and "iPhone" with the date on an iPhone, as expected without the entitlement. Apple's automatic reply to the request of 2026-12-21 says it could take a couple of weeks.

- ID-1117 BUG: find out why a tester's DNS STATUS showed the forwarder's settings file as "(not present)".
  - Known: our test router shows the file correctly, and since build 628 the screen looks for the file the router is really using. Nothing can be investigated until the tester reports from that build or later.
  - DoD: Andrew asks the tester to update to build 630 and send what DNS STATUS shows (its COPY button), and the cause is recorded, or that the newer build shows the file.
  - Now: waits on tester DP, who is away until January: update to build 630 or later and send what DNS STATUS shows.

---

## 3. Next Release - sequenced planned work

### 3.1 Pending

- ID-1164 BLD: the iPhone package pins follow a new version of the purchases package, so its weekly pull request can be merged.
  - Known: pull request 120 moves purchases_flutter to 12.6.1, which asks for bridge 22.2.1 where both `Package.resolved` files pin 22.2.0; `ios_package_versions_test.dart` failed on it.
  - DoD: both files pin what the merged package asks for, and the iPhone build passes.

- ID-1050 ADD: the app, its emails, README and both listings in German. After ID-1049.
  - Known: as ID-443.
  - DoD: as ID-443, for German.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

---

## 4. Backlog (sequenced)

### 4.1. Unconfirmed BUGs

`<none>`

### 4.2. FTR - future implementation

#### 4.2.1 Translations

- ID-1049 ADD: the app, its emails, README and both listings in Portuguese, as written in Brazil. After ID-443.
  - Known: as ID-443.
  - DoD: as ID-443, for Portuguese. Andrew confirms the key terms before the translating starts.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1052 FTR: decide on Russian, Turkish and Italian, and on Japanese, Korean and Thai. After ID-1050.
  - Known: the last four need font work (just like Chinese), and installs before translation are too few to guide the choice.
  - DoD: decided from how the first four languages do, with an item for each language chosen.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

#### 4.2.2 On hold

`<none>`

#### 4.2.3 Requires Merlin firmware

- ID-1077 TST: continues ID-1051 and ID-1074: Spanish emails and an accented subject are read as they arrive from a Merlin router.
  - Known: stock is read by ID-1070 and ID-1074; the Merlin script and its headers have not been run.
  - DoD: test, alert and fault emails read correctly, subject and body, and the app log and router log show the save.
  - Now: waits for a Merlin router to be loaded.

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

- ID-1036 TST: a Merlin router is seen to connect with build 623's SSH settings.
  - Known: ID-1019 and ID-1028 were checked on stock only; the Merlin source offers curve25519 and HMAC-SHA2.
  - DoD: an app login and a widget refresh on a Merlin router succeed.
  - Now: waits for a Merlin router to be loaded.

- ID-973 ADD: DEVICES deletes a stale device record on Merlin as it does on stock. Continues ID-971, which is built for stock only.
  - Known: ID-971's method kills the scanner, replaces its database file and relies on the router starting the scanner again, which stock did within about 30 seconds (ARCHITECTURE 6.11). Merlin ships the same prebuilt scanner and its source has a watchdog that starts it (`rc/watchdog.c`, line 7184 at tag 3004.388.13), and none of it was run on Merlin.
  - DoD: on a Merlin router a DELETE of an offline record stays gone through the scanner's next write, the router starts the scanner again, and the app log and the router log each get a line.
  - Now: not started, and it waits for a Merlin router to be loaded; until then Merlin has no DELETE button.

- ID-1186 TST: see the Merlin changes from the security review work on a Merlin router, which continues ID-1181.
  - Known: the start-up hooks' permissions, the DNS hold's lift and the guard's install are tested against a stand-in only.
  - DoD: on Merlin the hooks are root-only after a deploy, the router check passes, and a rebuild lifts and restores the hold.

---

## 5. New work items

Andrew adds new items here as he finds them, unsequenced, unprioritised, and often without an `ID-NNN`. They are triaged by the steps in [CHANGE-PROCESS.md section 5](CHANGE-PROCESS.md#5-triage).
