# BACKLOG.md

Always read and follow [CHANGE-PROCESS.md](CHANGE-PROCESS.md) before changing this file.

- [1. Current Release - planned work](#1-current-release---planned-work)
- [2. Next Release - planned work](#2-next-release---planned-work)
- [3. Backlog](#3-backlog)
  - [3.1. Unconfirmed BUGs](#31-unconfirmed-bugs)
  - [3.2. FTR - future implementation](#32-ftr---future-implementation)
- [4. New work items](#4-new-work-items)

---

## 1. Current Release - planned work

---

- ID-765 REL: publish ID-764's new slot 05 screenshot to both stores: Google Play's phone, 7-inch and 10-inch sets, and the App Store's iPhone and iPad sets with the next App Store version, not the one now with App Review. Raised 2026-11-29 by Andrew, who chose to wait for Apple, as changing the version in review would mean removing it from review.
  - Now: Play waits for the images to be committed, as "Update Play listing" uploads what is pushed; the App Store waits for Apple to finish the review in progress.
  - DoD: "Update Play listing" runs on the commit carrying the images and Play's listing shows the new slot 05 in all three sets; and once the next App Store version is in Prepare for Submission, "Update App Store listing" uploads `iphone/05.png` and `ipad/05.png` before it is submitted.
- ID-689 TST: see the watcher of ID-630 re-run a job that never got a macOS runner, once, and leave a real failure alone. Raised 2026-11-23, as the remainder of ID-685.
  - Now: it can't be provoked, so this waits for GitHub to leave a job without a runner, on `main`, where the watcher runs.
  - DoD: a run's job cancelled with "was not acquired by Runner" is re-run once by `rerun_unacquired.yml` and passes or fails on its own merits, seen in the Actions list.
  - Plan: [plan_rearchitect-cicd.md](.claude/plans/plan_rearchitect-cicd.md)

---

## 2. Next Release - planned work

- ID-714 BLD: Claude reads SonarCloud's new issues straight after every commit, so what it would flag is fixed before the release commit and not first found on the pull request. Raised 2026-11-25 by Andrew, after build 592's seven issues (three over the complexity limit, four missing `const`) were found only on PR #91 and cost build 593.
  - Now: for Andrew to choose. SonarCloud reads only pushed code, so either a local `sonar-scanner` run (which needs the project's token on this machine, where it is only in GitHub secrets), or a hook that after each push of `dev` reads that branch's new issues from SonarCloud's API, which needs no token for reading, as the pull request's count already showed.
  - DoD: after each commit the new issues are in the reply or fixed, with no commit left unread, and a test of the hook, or of the step in CLAUDE.md, fails when it is skipped.

- ID-719 TST: finish branch coverage (ID-718): see whether SonarCloud accepts branch data, and set a branch target for the safety-critical files only. Raised 2026-11-25, as the remainder of ID-718.
  - Now: for the first, the CI steps of ID-718 must run once on a pull request (the report, its artifact and the summary), and then a throwaway run gives SonarCloud the unstripped file, to see whether its parser takes records on lines with no line record. For the second, branch coverage of `fail_closed_guard.dart`, `merlin_guard.dart`, `router_watchdog.dart` and `device_assignment.dart` is read from the report, and a target is chosen for the ones where an untaken branch is a real gap.
  - DoD: the CI report is seen to work, SonarCloud's answer to branch data is recorded here and, if it takes it, the job passes it the full file; and the guard and watchdog files have a branch figure each in README or BUILDING.md, with a test or a CI check that fails below it.

---

## 3. Backlog

### 3.1. Unconfirmed BUGs

- ID-730 BUG: CodeQL's java-kotlin job warns "Cannot build an overlay database because build-mode is set to manual instead of none" and falls back to a full database. Seen 2026-11-25 in `quality_and_security`'s run on PR #93; the job passes.
  - Now: not confirmed whether earlier runs showed it, or whether the full database costs run time or coverage; build mode `none` may change what the analysis sees.
  - DoD: the warning is explained, and the job either runs in a mode that avoids it with the same findings or is left as it is with the reason written down.

### 3.2. FTR - future implementation

- ID-695 FTR: `scripts/app_store_connect.py` gains a read-only `age-rating` command that prints every age rating question Apple's API returns with its current answer, and marks each one the script doesn't answer. Raised 2026-11-24, after two new questions (Shared Location, and Dating and Relationships) had to be found from a listing run's warning.
  - DoD: the command lists every attribute of the declaration, flags those outside `AGE_NONE`, `AGE_NO` and `AGE_NOT_ASKED`, sends nothing, and has a test on a recorded declaration.
- ID-631 BLD: build and upload the iOS app with the iOS 27 SDK before April 2027, when Apple stops accepting uploads built with an older one (App Store Connect warned on 2026-11-19 about build 586, built with the iOS 26.5 SDK, ITMS-90725). Both iOS jobs run on `macos-latest`, which carries Xcode 26.x only; GitHub's `xcode-27` runner label carries Xcode 27 and the iOS 27 SDK. Run the pull request's simulator build on `xcode-27` first, to see that the pinned Flutter builds with it and how long the job queues, then move the signed iOS release job.
  - DoD: a TestFlight upload built with the iOS 27 SDK, and no ITMS-90725 email for it.
- ID-024 FTR: decide whether and when to localise the app, starting with French, Spanish and Latin American Spanish. The groundwork and each language are ID-442 to ID-446.
  - DoD: decided, and those items sequenced or closed.
- ID-442 FTR: the app's text moves into Flutter's localisation files, English only, nothing visibly changed. Every on-screen string read through `AppLocalizations`.
  - DoD: no user-facing string literal is left in `lib/` outside the English file, a test fails if one is added, and the full suite passes.
- ID-443 FTR: the app in French. After ID-442.
  - DoD: a test runs every screen in French with no missing key, and a French speaker has read it.
- ID-444 FTR: the app in Spanish (Spain). After ID-442.
  - DoD: as ID-443, for `es`.
- ID-445 FTR: the app in Latin American Spanish. After ID-444.
  - DoD: as ID-443, for `es-419`.
- ID-446 FTR: the Play listing in each language the app is in, translated by hand. Google's automatic translations break the character limits.
  - DoD: the Update Play listing workflow publishes each, within Play's limits.
- ID-127 FTR: contingency, not scheduled: ship our own `curl` if a firmware update breaks stock's two curl workarounds. Stock's `/usr/sbin/curl` refuses a caller with `crond` in its ancestry and any URL whose host is an IP address (ARCHITECTURE 2, rows 6 and 7); the script detaches from cron and uses hostnames with `--resolve`. Our own curl would make its TLS CVEs this project's job, outside the dependency scanning. Raised 2026-09-19.
  - Trigger: a firmware update breaks row 6 or 7. Until then there is nothing to do.
- ID-375 BLD: retire `tool/launcher_icons.dart` (ID-374) once a flutter_launcher_icons release changes only `ASSETCATALOG_COMPILER_APPICON_NAME`. The fix was proposed on [PR #549](https://github.com/fluttercommunity/flutter_launcher_icons/pull/549#issuecomment-6674977473), posted 2026-11-06.
  - DoD: such a release is out, and the wrapper and its notes in the build scripts, workflows, BUILDING, CONTRIBUTING and `pubspec.yaml` are gone.
- ID-462 REL: sell the iOS app in France, once the French encryption declaration is accepted. Split from ID-430 on 2026-10-20, Andrew's decision: France is left out of the first App Store release so the declaration can't delay it. Selling in France needs the declaration uploaded in App Store Connect (`app-store/export_compliance.md`), then `ITSAppUsesNonExemptEncryption` YES and Apple's `ITSEncryptionExportComplianceCode` in `Info.plist`.
  - DoD: the declaration is accepted, the two keys are set with a test, and App Store Connect lists France.
- ID-257 TST: parked 2026-09-28 (Andrew's decision): a pilot of hand tests as Flutter integration tests on the emulator, against a real router. Start with SET, ROUTER LOG, ROUTER RESOLVER STATUS and ROUTER DNS ROUTING. It stopped because `integration_test` put `androidx.test`, `junit` and `guava` into the debug build, which broke the Gradle lockfile and brought new OSV findings (ID-058). Plan: `.claude/plans/plan_integration-test-pilot.md`.
  - To resume: lock the new libraries or exempt the debug build from locking.
  - DoD: the four groups run as integration tests against the router, and Andrew has judged whether to go further.
- ID-742 TST: run the CBA CodeCheck security review (the `codecheck@cba-codecheck` plugin) on this repo, `lib/` and `scripts/`, and save the report in a folder outside the repo. Raised 2026-11-27 by Andrew.
  - Now: the plugin is installed at user scope and the run waits for Andrew's weekly usage cap to reset, since it starts many sub-agents and could use several million tokens; he chooses a full run or `lib/` first.
  - DoD: the report exists outside the repo and is untracked, and each finding becomes a fix, a work item or a recorded decision, with any unfixed weakness tracked in `.claude/testing/` and not in a public file.
- ID-755 FTR: on Merlin, the larger VPN Director rule manager that ID-596 left out: a BY RULE view in DEVICES grouped in the order VPN Director acts, with each tunnel's state and whether the guard holds the rule; OpenVPN rules listed read-only; one working copy of staged changes for both views; and adding and editing WireGuard and WAN rules, ranges and remote addresses included. Raised 2026-11-29, split from ID-596 by Andrew, because it is Merlin-only and the web page already adds and edits rules.
  - Now: not started, and not scheduled: it starts only if users ask. Adding ranges needs the guard's `prohibit` for a range sent to a tunnel measured on the router first, and Andrew's decision on a pinned device's remote address (refused, or allowed with a warning).
  - DoD: as the plan's "ID-755" sections say: the view, the editor, and a range sent to a tunnel failing closed with the tunnel stopped, through a reboot, seen to fail with its rule deleted by hand in `check-claims.sh`.
  - Plan: [plan_vpn-director-rules.md](.claude/plans/plan_vpn-director-rules.md)

---

## 4. New work items

Andrew adds new items here as he finds them, unsequenced, unprioritised, and often without an `ID-NNN`. They are triaged by the steps in [CHANGE-PROCESS.md section 5](CHANGE-PROCESS.md#5-triage).
