# BACKLOG.md

Always read and follow [CHANGE-PROCESS.md](CHANGE-PROCESS.md) before changing this file.

- [BACKLOG.md](#backlogmd)
  - [1. Current Release - sequenced planned work](#1-current-release---sequenced-planned-work)
    - [1.1 Blocked - waiting on something](#11-blocked---waiting-on-something)
  - [2. Next Release - sequenced planned work](#2-next-release---sequenced-planned-work)
    - [2.1 Pending](#21-pending)
  - [3. Backlog (sequenced)](#3-backlog-sequenced)
    - [3.1. Unconfirmed BUGs](#31-unconfirmed-bugs)
    - [3.2. FTR - future implementation](#32-ftr---future-implementation)
      - [3.2.1 Translations](#321-translations)
      - [3.2.2 On hold](#322-on-hold)
      - [3.2.3 Requires Merlin firmware](#323-requires-merlin-firmware)
  - [4. New work items](#4-new-work-items)

---

## 1. Current Release - sequenced planned work

- ID-1096 BLD: continues ID-1092: SonarCloud passes pull request 117.
  - Known: build 626 failed it on 270 duplicated lines, all in a file build 627 deletes; SonarCloud reads only what is pushed.
  - DoD: the scan of build 627 shows no new issue and 0 new duplicated lines.

- ID-1095 BUG: a watchdog run on stock can wait for ever when the router's own `nvram get` never answers, so that run checks nothing and stays in memory.
  - Known: seen once, 2026-12-24: the 14:05 run of 2026-12-23 on build 626 was still waiting on `nvram get wgc1_dns` 11 hours later. The runs after it carried on, and nothing was logged or emailed.
  - DoD: a run that gets no answer ends within a set time and says so in the router log, checked with an `nvram` that never answers.

- ID-1071 BLD: continues ID-1063: a release is seen to leave no App Store language with an older note.
  - Known: test_app_store_connect.py covers both ways the note is written; only a release shows Apple's answer.
  - DoD: after the promotion, each language of the App Store version shows that release's note.

- ID-1072 ADD: continues ID-1064: the Spanish listings are seen in both stores, and the unlock has its Spanish name and description.
  - Known: the release publishes the listings by itself now; the unlock's name and description are entered by hand in each store.
  - DoD: both stores show the Spanish listing, its Spanish screenshots and the unlock's Spanish name.

- ID-443 ADD: the app, its emails, widget, README and both listings in French. After ID-1051.
  - Known: the languages are ordered by number of speakers among those ASUS and PIA both support (the plan's section 1).
  - DoD: as ID-444, ID-446, ID-1051 and ID-1055, for French. Andrew confirms the key terms, with their literal English, before the translating starts.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

### 1.1 Blocked - waiting on something

- ID-840 BLD: home_widget and workmanager_android carry a guarded `apply plugin: 'kotlin-android'`, which Flutter said on 2026-10-02 will fail the build once its check is tightened (flutter/flutter#189770), so ID-414's warning is no longer only cosmetic. Watch fluttercommunity/flutter_workmanager#748 and ABausG/home_widget#503, take each fix in the weekly packages PR, and if a Flutter release breaks the build first (the weekly Flutter PR's debug build fails), patch the two plugins through `dependency_overrides` until upstream releases.
  - Now: left open and watching, Andrew's decision of 2026-12-12: both upstream fixes were still open that day (workmanager PR #748, home_widget #503) and Flutter hadn't broken the build, so the plugins aren't patched ahead of need.

- ID-899 BLD: Kotlin moves from 2.4.21 to 2.5.0 once the CodeQL security check supports it. It was held back by ID-841, after CodeQL refused 2.5.0 in build 607's trial build.
  - Known: ID-841 and ID-842; read 2026-12-18, CodeQL's supported-compilers list for its latest CLI (v2.27.7) still says "Kotlin 1.8.0 to 2.4.2x", and 2.5.0 is the newest Kotlin on Maven, with 2.4.21 the newest 2.4.x.
  - DoD: `android/settings.gradle.kts` names the newer Kotlin, the Gradle lockfile is regenerated, and the CodeQL job and the release pull request's bundle pass on it.
  - Now: left open and watching: the weekly Android tools job (ID-842) opens the PR itself when CodeQL's list takes in 2.5.0, so this item is the reminder and is closed when that PR merges.

- ID-998 CHG: continues ID-991: the device name in a widget key is seen on real devices, and an iPhone gives the user's own name.
  - Known: ID-991 reads Android's device name with no permission, and iOS gives "iPhone" until Apple grants an entitlement that the plan expects may be refused.
  - DoD: a key generated on the emulator or a phone, and on an iPhone, shows its name on the router; the privacy page on the website is updated; and Apple's answer to the entitlement request is recorded.
  - Plan: [plan_unlock-and-help.md](.claude/plans/plan_unlock-and-help.md)
  - Now: on 2026-12-22 build 622 saved the device's name on Android and "iPhone" with the date on an iPhone, as expected without the entitlement; waits for Apple's answer to the request of 2026-12-21.

- ID-1037 TST: the new job permissions of the PIA key check, weekly updates, target API reminder and re-run watcher are seen to work.
  - Known: ID-1023 moved their write permissions into jobs, and none has run with a write since the change.
  - DoD: each has a green run from `main` since build 623, one that writes where it can be provoked.
  - Now: the key check, re-run watcher and API reminder have; weekly updates runs next on Monday 2026-12-28.

- ID-1078 TST: continues ID-909: the iOS test step is seen to pass three times in a row on `xcode-27` since it stopped testing on a copy of the simulator.
  - Known: the change can only be tried once it is on GitHub.
  - DoD: three runs in a row pass with no log naming a "Clone", and none stalls.
  - Now: not yet pushed.

---

## 2. Next Release - sequenced planned work

- ID-1049 ADD: the app, its emails, README and both listings in Portuguese, as written in Brazil. After ID-443.
  - Known: as ID-443.
  - DoD: as ID-443, for Portuguese. Andrew confirms the key terms before the translating starts.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

### 2.1 Pending

- ID-1050 ADD: the app, its emails, README and both listings in German. After ID-1049.
  - Known: as ID-443.
  - DoD: as ID-443, for German.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

---

## 3. Backlog (sequenced)

- ID-1033 FTR: the store listings' search wording brings more people to the app's page.
  - Known: about 1,000 store page visits across both stores by 2026-12-21; posts are already made (`promotion/posts.md`), so no more promotion is wanted elsewhere.
  - Now: not started.

- ID-882 ADD: a link opens the app on a chosen screen, such as WATCHDOG or ROUTER LOG, so an alert email can take its reader straight there. Raised 2026-12-18, from the alert email mock-up.
  - Known: the app can't receive a link on either platform, and iOS already has the Associated Domains capability for saved passwords; the findings are in the plan.
  - DoD: `https://www.exponentiallydigital.com/app/watchdog` opens WATCHDOG in the app on Android and iPhone from a real email read in Gmail, and a function that maps a link to a screen is unit-tested.
  - Plan: [plan_deep-links.md](.claude/plans/plan_deep-links.md)
  - Now: not started; the HTML alert email goes first and carries no links into the app or the README until this is built.
  
- ID-883 DOC: README gains a "Watchdog troubleshooting" section, one sub-heading for each step the alert email's WHAT TO DO gives, so the email can link each step to its own answer. Raised 2026-12-18, when the HTML alert email's five README links all went to two sections that don't answer the steps and were dropped.
  - Known: README 5.3 (`#help-watchdog`) covers setting the watchdog up and 9.1 covers checking its script yourself, and TESTING.md holds the email troubleshooting that README points to; none covers a PIA 403, wrong credentials or a suspended account.
  - DoD: each WHAT TO DO step in the alert email has a README sub-heading that answers it, written from the script's real failure messages, and the email links each step to its own anchor.

- ID-932 SEC: the guard's own routing tables never take a default route from an OpenVPN client (security review F-12, Low).
  - Known: ARCHITECTURE's guard table copies the LAN, loopback and the router's VPN servers; the pattern for the servers also matches OpenVPN clients, and what a device would do then is inferred.
  - DoD: a `check-claims.sh` check adds a stand-in OpenVPN route and sees it left out while a server's route is kept, and fails with the old pattern.
  - Plan: [plan_sec-guard-hardening.md](.claude/plans/plan_sec-guard-hardening.md)

- ID-933 SEC: a device pinned to an OpenVPN, PPTP or L2TP profile is guarded as a WireGuard one is, or DEVICES and README say it isn't (security review F-04, Low, Medium if the leak is measured).
  - Known: the guard leaves these pins alone by design and DEVICES says nothing; what the firmware does with such a device when its tunnel stops has not been measured.
  - DoD: the behaviour is measured on stock with an OpenVPN profile stopped, then a `check-claims.sh` check covers such a pin, or DEVICES warns on it and README names the limit.
  - Plan: [plan_sec-guard-hardening.md](.claude/plans/plan_sec-guard-hardening.md)

### 3.1. Unconfirmed BUGs

`<none>`

### 3.2. FTR - future implementation

#### 3.2.1 Translations

- ID-1052 FTR: decide on Russian, Turkish and Italian, and on Chinese, Japanese, Korean and Thai. After ID-1050.
  - Known: the last five need font work, and installs before translation are too few to guide the choice.
  - DoD: decided from how the first four languages do, with an item for each language chosen.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

#### 3.2.2 On hold

- ID-127 FTR: contingency, not scheduled: ship our own `curl` if a firmware update breaks stock's two curl workarounds. Stock's `/usr/sbin/curl` refuses a caller with `crond` in its ancestry and any URL whose host is an IP address (ARCHITECTURE 2, rows 6 and 7); the script detaches from cron and uses hostnames with `--resolve`. Our own curl would make its TLS CVEs this project's job, outside the dependency scanning. Raised 2026-09-19.
  - Trigger: a firmware update breaks row 6 or 7. Until then there is nothing to do.

- ID-375 BLD: retire `tool/launcher_icons.dart` (ID-374) once a flutter_launcher_icons release changes only `ASSETCATALOG_COMPILER_APPICON_NAME`. The fix was proposed on [PR #549](https://github.com/fluttercommunity/flutter_launcher_icons/pull/549#issuecomment-6674977473), posted 2026-11-06.
  - DoD: such a release is out, and the wrapper and its notes in the build scripts, workflows, BUILDING, CONTRIBUTING and `pubspec.yaml` are gone.

- ID-695 FTR: `scripts/app_store_connect.py` gains a read-only `age-rating` command that prints every age rating question Apple's API returns with its current answer, and marks each one the script doesn't answer. Raised 2026-11-24, after two new questions (Shared Location, and Dating and Relationships) had to be found from a listing run's warning.
  - DoD: the command lists every attribute of the declaration, flags those outside `AGE_NONE`, `AGE_NO` and `AGE_NOT_ASKED`, sends nothing, and has a test on a recorded declaration.

- ID-719 TST: finish branch coverage (ID-718): see whether SonarCloud accepts branch data, and set a branch target for the safety-critical files only. Raised 2026-11-25, as the remainder of ID-718.
  - Now: for the first, the CI steps of ID-718 must run once on a pull request (the report, its artifact and the summary), and then a throwaway run gives SonarCloud the unstripped file, to see whether its parser takes records on lines with no line record. For the second, branch coverage of `fail_closed_guard.dart`, `merlin_guard.dart`, `router_watchdog.dart` and `device_assignment.dart` is read from the report, and a target is chosen for the ones where an untaken branch is a real gap.
  - DoD: the CI report is seen to work, SonarCloud's answer to branch data is recorded here and, if it takes it, the job passes it the full file; and the guard and watchdog files have a branch figure each in README or BUILDING.md, with a test or a CI check that fails below it.

#### 3.2.3 Requires Merlin firmware

- ID-1077 TST: continues ID-1051 and ID-1074: Spanish emails and an accented subject are read as they arrive from a Merlin router.
  - Known: stock is read by ID-1070 and ID-1074; the Merlin script and its headers have not been run.
  - DoD: test, alert and fault emails read correctly, subject and body, and the app log and router log show the save.
  - Now: waits for a Merlin router to be loaded.

- ID-755 FTR: on Merlin, the larger VPN Director rule manager that ID-596 left out: a BY RULE view in DEVICES grouped in the order VPN Director acts, with each tunnel's state and whether the guard holds the rule; OpenVPN rules listed read-only; one working copy of staged changes for both views; and adding and editing WireGuard and WAN rules, ranges and remote addresses included. Raised 2026-11-29, split from ID-596 by Andrew, because it is Merlin-only and the web page already adds and edits rules.
  - Now: not started, and not scheduled: it starts only if users ask. Adding ranges needs the guard's `prohibit` for a range sent to a tunnel measured on the router first, and Andrew's decision on a pinned device's remote address (refused, or allowed with a warning).
  - DoD: as the plan's "ID-755" sections say: the view, the editor, and a range sent to a tunnel failing closed with the tunnel stopped, through a reboot, seen to fail with its rule deleted by hand in `check-claims.sh`.
  - Plan: [plan_vpn-director-rules.md](.claude/plans/plan_vpn-director-rules.md)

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

---

## 4. New work items

Andrew adds new items here as he finds them, unsequenced, unprioritised, and often without an `ID-NNN`. They are triaged by the steps in [CHANGE-PROCESS.md section 5](CHANGE-PROCESS.md#5-triage).
