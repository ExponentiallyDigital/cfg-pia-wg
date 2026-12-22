# BACKLOG.md

Always read and follow [CHANGE-PROCESS.md](CHANGE-PROCESS.md) before changing this file.

- [1. Current Release - sequenced planned work](#1-current-release---sequenced-planned-work)
- [2. Next Release - sequenced planned work](#2-next-release---sequenced-planned-work)
- [3. Backlog (sequenced)](#3-backlog-sequenced)
  - [3.1. Unconfirmed BUGs](#31-unconfirmed-bugs)
  - [3.2. FTR - future implementation](#32-ftr---future-implementation)
    - [3.2.1 Translations](#321-translations)
    - [3.2.2 Others](#322-others)
    - [3.2.3 Requires Merlin firmware](#323-requires-merlin-firmware)
- [4. New work items](#4-new-work-items)

---

## 1. Current Release - sequenced planned work

#### Commit 1: the app in Spanish

- ID-1040 CHG: the app's text is in plain English: short sentences, no idioms, one word for one thing.
  - Known: nothing recorded; the plan's section 2 says what changes and what doesn't.
  - DoD: Andrew has approved the before and after list, and each changed safety line still matches the function it describes.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-442 ARC: all the app's text moves into the English language file, one screen at a time, starting with STANDALONE, and nothing visibly changes. After ID-1040.
  - Known: the plan's section 3 has the design and the code that breaks if missed, and the router log, router emails and bug reports stay in English. Screen names and the app log are translated (Andrew, 2026-12-23).
  - DoD: no text shown on screen is left in the code, a test fails if any is added, and the router log's lines are unchanged. The full suite passes after each screen.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1046 ARC: the home screen widgets, the native text and the phone's own setting for an app's language are ready for a second language. After ID-442.
  - Known: the background refresh runs without the app's state, so it reads a saved language (the plan's sections 3.3 and 3.4).
  - DoD: with a test language, the widgets change on Android and iOS, and the background refresh uses the saved language.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1047 ADD: SETTINGS offers a LANGUAGE option, as its last row, in teal with a world icon. After ID-1046.
  - Known: Andrew's decision of 2026-12-23, with the mock-up in the plan's section 4.2.
  - DoD: a pick changes the app at once, survives a restart and wins over the phone's language, and "Phone's language" follows the phone.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-444 ADD: the app in Spanish: one neutral Spanish for Spain and Latin America, with a "Report a translation problem" link in ABOUT. After ID-1047.
  - Known: Andrew's decisions of 2026-12-23: it can ship before a Spanish speaker has read it, but not with any text left in English.
  - DoD: every screen fits in Spanish with nothing missing, Opus has reviewed it, and Andrew has read every safety warning translated back into English.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1055 DOC: README and QUICKSTART in Spanish, so HELP opens in the user's language. After ID-444.
  - Known: Andrew's decision of 2026-12-23; HELP opens README.md by anchor, and the design is in the plan's section 3.9.
  - DoD: a test fails if a translated copy lacks an anchor or a section, HELP opens the Spanish copy from every screen, and every safety passage's back-translation is confirmed.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1048 BLD: the listing tools and workflows publish several languages to both stores. After ID-1055.
  - Known: they handle `en-AU` alone, and Apple copies the last version's release note into each new one.
  - DoD: a check-only run passes for every language, and every App Store language carries the current release note.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-446 ADD: both store listings in Spanish, with the unlock's name and description, translated by Claude from a shorter English text (I'm open to help from users!). After ID-1048, and published with the same release as ID-444.
  - Known: the English Play description is at the 4,000 character limit, and Google's automatic translation is to stay off. ID-1033, the listings' search wording, touches the same English text.
  - DoD: both stores show the Spanish listing, within their limits, from English text Andrew approved.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

#### Commit 2: router emails in Spanish

- ID-1051 ADD: router emails, subject line included, in the language chosen for each VPN in the WATCHDOG form, in Spanish first. After ID-446.
  - Known: the choice is saved on the router so every phone expects the same script, and it defaults to the device's language on iOS and Android (Andrew, 2026-12-23; the plan's section 4.3).
  - DoD: two phones in different languages leave the script alone, a watchdog with no saved language still sends English, and the change is in the app log and the router log. An email with accented letters in its subject and body is read correctly from stock and from Merlin.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

#### Waiting on something outside the project

- ID-998 CHG: continues ID-991: the device name in a widget key is seen on real devices, and an iPhone gives the user's own name.
  - Known: ID-991 reads Android's device name with no permission, and iOS gives "iPhone" until Apple grants an entitlement that the plan expects may be refused.
  - DoD: a key generated on the emulator or a phone, and on an iPhone, shows its name on the router; the privacy page on the website is updated; and Apple's answer to the entitlement request is recorded.
  - Plan: [plan_unlock-and-help.md](.claude/plans/plan_unlock-and-help.md)
  - Now: on 2026-12-22 build 622 saved the device's name on Android and "iPhone" with the date on an iPhone, as expected without the entitlement; waits for Apple's answer to the request of 2026-12-21.

- ID-840 BLD: home_widget and workmanager_android carry a guarded `apply plugin: 'kotlin-android'`, which Flutter said on 2026-10-02 will fail the build once its check is tightened (flutter/flutter#189770), so ID-414's warning is no longer only cosmetic. Watch fluttercommunity/flutter_workmanager#748 and ABausG/home_widget#503, take each fix in the weekly packages PR, and if a Flutter release breaks the build first (the weekly Flutter PR's debug build fails), patch the two plugins through `dependency_overrides` until upstream releases.
  - Now: left open and watching, Andrew's decision of 2026-12-12: both upstream fixes were still open that day (workmanager PR #748, home_widget #503) and Flutter hadn't broken the build, so the plugins aren't patched ahead of need.

- ID-899 BLD: Kotlin moves from 2.4.21 to 2.5.0 once the CodeQL security check supports it. It was held back by ID-841, after CodeQL refused 2.5.0 in build 607's trial build.
  - Known: ID-841 and ID-842; read 2026-12-18, CodeQL's supported-compilers list for its latest CLI (v2.27.7) still says "Kotlin 1.8.0 to 2.4.2x", and 2.5.0 is the newest Kotlin on Maven, with 2.4.21 the newest 2.4.x.
  - DoD: `android/settings.gradle.kts` names the newer Kotlin, the Gradle lockfile is regenerated, and the CodeQL job and the release pull request's bundle pass on it.
  - Now: left open and watching: the weekly Android tools job (ID-842) opens the PR itself when CodeQL's list takes in 2.5.0, so this item is the reminder and is closed when that PR merges.

- ID-1037 TST: the new job permissions of the PIA key check, weekly updates, target API reminder and re-run watcher are seen to work.
  - Known: ID-1023 moved their write permissions into jobs, and none has run with a write since the change.
  - DoD: each has a green run from `main` since build 623, one that writes where it can be provoked.
  - Now: waits for their schedules.

- ID-1056 SEC: continues ID-1038: the Scorecard badge on `main` shows the score.
  - Known: Scorecard publishes from `main` only, so the badge has nothing to read until this build is merged and its run finishes.
  - DoD: the README on GitHub shows the badge with a score, and it matches the run's.
  - Now: waits for the next merge to `main`.

- ID-1039 REL: BUILDING.md 2.1.10 records how long Apple and Google took to review build 623.
  - Known: ID-987 and ID-1011 keep earlier releases' times there.
  - DoD: both stores' times for 623 are in the list.
  - Now: waits for the maintainer's store notices.

---

## 2. Next Release - sequenced planned work

- ID-462 REL: sell the iOS app in France, once the French encryption declaration is accepted.
  - Known: the steps are in `app-store/export_compliance.md` and the plan's section 9.2.
  - DoD: the declaration is accepted, the two keys are set with a test, and App Store Connect lists France.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-443 ADD: the app, its emails, README and both listings in French. After ID-1051, and best after ID-462, since the iOS app isn't sold in France until then.
  - Known: the languages are ordered by number of speakers among those ASUS and PIA both support (the plan's section 1).
  - DoD: as ID-444, ID-446, ID-1051 and ID-1055, for French.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1049 ADD: the app, its emails, README and both listings in Portuguese, as written in Brazil. After ID-443.
  - Known: as ID-443.
  - DoD: as ID-443, for Portuguese.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

- ID-1050 ADD: the app, its emails, README and both listings in German. After ID-1049.
  - Known: as ID-443.
  - DoD: as ID-443, for German.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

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

- ID-977 TST: `python scripts/redraw-pictures.py` no longer ends "FAILED" on a set that is right, because its text reader misreads a digit. Raised 2026-12-21, when `alert-email-failed.png` read "build 628" on 2026-12-20 and again on 2026-12-21.
  - Known: the email's source (`build/email_pictures/failed.html`) names build 620 twice, and `scripts/check_pictures.py` says its reader misreads a letter here and there (`v0.8.248` as `vo.8.248`); a digit misread was not recorded before.
  - DoD: a redraw of a correct set ends without FAILED, and a picture that names a wrong build is still caught, seen failing.

---

## 3. Backlog (sequenced)

### 3.1. Unconfirmed BUGs

- ID-909 BLD: continues ID-902: watching for the `xcode-27` iOS simulator step to stall again, and reading its kept log if it does.
  - Known: ID-902 gave the step a 20-minute limit and a log kept whatever the result, and ID-906's test fails without them; the first stall's cause is not known.
  - DoD: the step passes on `xcode-27` run after run, or one stall's kept log names a cause and the cause is fixed.
  - Now: seen again on PR #110's run (50641943964, 2026-12-21): the kept log ends with the simulator clone "unable to connect to com.apple.instruments.deviceservice.lockdown - timed out after 120 seconds" at 15:23:40 UTC, then nothing until the 20-minute limit, and the runner then hung in "Complete job" past the job's 45 minutes. The re-run passed; the fix, such as turning parallel testing off so no clone is made, is not tried.

### 3.2. FTR - future implementation

#### 3.2.1 Translations

- ID-1052 FTR: decide on Russian, Turkish and Italian, and on Chinese, Japanese, Korean and Thai. After ID-1050.
  - Known: the last five need font work, and installs before translation are too few to guide the choice.
  - DoD: decided from how the first four languages do, with an item for each language chosen.
  - Plan: [plan_languages.md](.claude/plans/plan_languages.md)

#### 3.2.2 Others

- ID-127 FTR: contingency, not scheduled: ship our own `curl` if a firmware update breaks stock's two curl workarounds. Stock's `/usr/sbin/curl` refuses a caller with `crond` in its ancestry and any URL whose host is an IP address (ARCHITECTURE 2, rows 6 and 7); the script detaches from cron and uses hostnames with `--resolve`. Our own curl would make its TLS CVEs this project's job, outside the dependency scanning. Raised 2026-09-19.
  - Trigger: a firmware update breaks row 6 or 7. Until then there is nothing to do.

- ID-695 FTR: `scripts/app_store_connect.py` gains a read-only `age-rating` command that prints every age rating question Apple's API returns with its current answer, and marks each one the script doesn't answer. Raised 2026-11-24, after two new questions (Shared Location, and Dating and Relationships) had to be found from a listing run's warning.
  - DoD: the command lists every attribute of the declaration, flags those outside `AGE_NONE`, `AGE_NO` and `AGE_NOT_ASKED`, sends nothing, and has a test on a recorded declaration.

- ID-375 BLD: retire `tool/launcher_icons.dart` (ID-374) once a flutter_launcher_icons release changes only `ASSETCATALOG_COMPILER_APPICON_NAME`. The fix was proposed on [PR #549](https://github.com/fluttercommunity/flutter_launcher_icons/pull/549#issuecomment-6674977473), posted 2026-11-06.
  - DoD: such a release is out, and the wrapper and its notes in the build scripts, workflows, BUILDING, CONTRIBUTING and `pubspec.yaml` are gone.

- ID-719 TST: finish branch coverage (ID-718): see whether SonarCloud accepts branch data, and set a branch target for the safety-critical files only. Raised 2026-11-25, as the remainder of ID-718.
  - Now: for the first, the CI steps of ID-718 must run once on a pull request (the report, its artifact and the summary), and then a throwaway run gives SonarCloud the unstripped file, to see whether its parser takes records on lines with no line record. For the second, branch coverage of `fail_closed_guard.dart`, `merlin_guard.dart`, `router_watchdog.dart` and `device_assignment.dart` is read from the report, and a target is chosen for the ones where an untaken branch is a real gap.
  - DoD: the CI report is seen to work, SonarCloud's answer to branch data is recorded here and, if it takes it, the job passes it the full file; and the guard and watchdog files have a branch figure each in README or BUILDING.md, with a test or a CI check that fails below it.

#### 3.2.3 Requires Merlin firmware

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

- ID-1033 FTR: the store listings' search wording brings more people to the app's page.
  - Known: about 1,000 store page visits across both stores by 2026-12-21; posts are already made (`promotion/posts.md`), so no more promotion is wanted elsewhere.
  - Now: not started.

---

## 4. New work items

Andrew adds new items here as he finds them, unsequenced, unprioritised, and often without an `ID-NNN`. They are triaged by the steps in [CHANGE-PROCESS.md section 5](CHANGE-PROCESS.md#5-triage).
