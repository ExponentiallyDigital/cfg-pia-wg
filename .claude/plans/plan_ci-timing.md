# Plan: the pipeline's time (ID-1152, ID-1161)

Where each item stands is its `Now:` line in BACKLOG.md, not here.

## Measured on 2026-12-26

Medians from GitHub's run records, successful runs only: 8 pull request runs of `quality_and_security.yml` and 6 tag runs of `release.yml`. Re-runs are inside those figures.

**A pull request run: 45 minutes from first job to last.**

| Job | Minutes | Where they go |
| --- | --- | --- |
| iOS simulator build | 20.8 | tests on a simulator 11.7, build for the simulator 4.8, Flutter set-up and tidy 2.3 |
| Quality & static analysis | 10.7 | Flutter tests with coverage 8.6, SonarQube 0.7 |
| Build release bundle | 5.3 | the build 4.3 |
| CodeQL, Java and Kotlin | 3.6 | |
| Build debug APK | 2.8 | |
| Everything else | under 1 each | |

**A release run: 22 minutes, set by the signed iOS job (21.4).** In it: archive 6.8, upload to TestFlight 3.2, TestFlight notes and testers 3.2, export 2.6, Flutter set-up 1.5. The Android side finishes in about 12.

**The waits.**

- 6 of the last 10 successful pull request runs needed a re-run (attempts 2, 3 and 5). The causes were not read here.
- A job waited up to 10.2 minutes for a macOS runner, and usually 0.1.
- Reusing a recorded signed build was seen once (v0.8.253): Apple's check of the reused file took 11.1 minutes, against 6.8 and 2.6 for archiving and exporting. The job took 17.9 minutes against 14.6 to 22.2 for the others. One observation.

## Options

| | Change | Saves | Gives up |
| --- | --- | --- | --- |
| A | Pull requests build for the iOS simulator and don't run its tests; the MacBook run before a commit (already required when iOS changes) is the test | about 12 minutes of a pull request run | the iOS tests on a clean machine, and on pull requests where nothing made the MacBook run necessary |
| B | The iOS simulator tests move to the weekly scheduled run and a release's pull request only | about 12 minutes on ordinary pull requests | a fault shows later. Every pull request here is a release's, so this saves nothing unless that changes |
| C | Split the Flutter tests across two runners | about 4 minutes on a pull request that doesn't touch iOS; nothing when the iOS job runs, which is longer | two jobs' coverage to merge before SonarQube reads it |
| D | Stop reusing a recorded signed build | nothing on average by the one reading; it removes a step that can fail | about 3 minutes on the run where it works |
| E | Send the TestFlight notes and testers from a separate job | nothing on the wall clock; the upload is reported 3 minutes sooner | one more job |
| F | Read why the re-runs happened, and fix the commonest cause | up to one whole run, about 20 minutes, each time it is avoided | only the time to read them |

## Why iOS is built twice at every release (Andrew, 2026-12-26)

The two builds are different: the pull request builds for the simulator and runs the tests (21 minutes), and the tag builds the signed app for phones (21 minutes). The first can't be uploaded, so neither replaces the other. But the pull request's job is meant to run only when iOS changes (`changes` job in `quality_and_security.yml`), and it counts any change to `pubspec.yaml`. Every release bumps `version:` in that file, so it always runs.

| | Change | Saves | Gives up |
| --- | --- | --- | --- |
| G | A change to the `version:` line alone no longer counts as an iOS change. `ios/`, `pubspec.lock`, any other line of `pubspec.yaml` and the workflow still do | about 21 minutes on a release whose pull request changes none of those, and iOS is then built once | the simulator tests for a release that changed only Dart; a fault only iOS shows would be found at the tag |

Build 632 changes `ios/` and the packages, so G would save nothing on this release.

**Recommended: F, then G.** G replaces A: it removes the second build where nothing iOS reads has changed, and keeps it where something has.

**Superseded recommendation: F, then A.** F attacks the largest and least predictable part. A is the only single change that moves the ordinary run by more than a few minutes, and the MacBook run it leans on is already a rule.

## Option F, chosen and done on 2026-12-26

Andrew chose F alone: the others make a fault show too late, and the MacBook may not be there when he wants to release.

Read: every failed or cancelled job in earlier attempts of the runs that were re-run, 44 jobs, `quality_and_security.yml` and `release.yml`.

| Jobs | What happened |
| --- | --- |
| 25 | GitHub supplied no macOS machine ("not acquired by Runner"): 18 simulator, 7 signed. Outside the project's control; the watcher re-runs them. It happened before the move to `xcode-27` too, and `macos-26` has no Xcode 27, so moving back was not done |
| 7 | the Android builds, release bundle and debug APK; the three logs read were failed library downloads |
| 3 | Flutter tests, real failures |
| 9 | the simulator tests' old stall (fixed, ID-909), a cancel, and single release faults |

Done: `scripts/retry-download.sh` retries an Android build once when it failed on a download.

## Why the checks fail so often (session review, 27 December 2026)

For ID-1242. Read from GitHub: every attempt of 503 runs since 1 November, 103 failed job attempts, each with its own message. Andrew said go for all four fixes the same day (ID-1242, ID-1247, ID-1248 and ID-1249).

**The iPhone jobs by machine.** Attempts, so a run that was re-run counts each time.

| Machine | Job | Attempts | Passed | No Mac available | Stalled | Replaced by a newer push | Failed |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `macos-latest`, to 18 December | simulator check | 90 | 84 | 3 | 0 | 3 | 0 |
| `xcode-27`, from 18 December | simulator check | 49 | 23 | 18 | 7 | 1 | 0 |
| `macos-latest` | signed build | 46 | 33 | 7 | 0 | 0 | 6 |
| `xcode-27` | signed build | 18 | 16 | 1 | 0 | 0 | 1 |

- The simulator check passed 93% of its attempts before the move (ID-631) and 47% after it. In all 139 attempts it never once failed because of a fault in the app.
- Since 18 December it is 25 of the 45 failed job attempts, and most of the lost time: 7 stalls took 343 minutes.
- It is a required check, so each of those held a release.
- Apple's rule for April 2027 is about what is uploaded. That is the signed build, which does well on `xcode-27`. The simulator check uploads nothing.
- That the machine is the cause is inferred from the rates. Going back is to be tried by dispatch: the iPhone code has changed since.

**The stored copies.**

| Copy | Size | Saves | Verdict |
| --- | --- | --- | --- |
| Flutter for Mac | 2.0 GB | about 30 seconds when there is one; about 55 seconds lost saving it when there isn't, and two 55-minute stalls | drop |
| Flutter for Linux | 1.6 GB | about 10 seconds a job (about 22 against 31) | drop |
| Gradle's libraries | 2.3 GB | 1 to 3 minutes a build, and the downloads that used to fail | keep |
| Dart packages | 45 MB each | a few seconds | keep |

- Why the Mac copy was never reused: a pull request can read only its own copies and `main`'s. The weekly run on `main` leaves the iPhone job out (ID-630), so `main` never had one until it was made by hand on 27 December.
- A release tag's run saves 2.6 GB that no other run can read, and `dead-caches.sh` leaves tags alone.

**Why the review of 26 December missed both.** It listed failures by cause and marked "no Mac available" as outside the project's control, without comparing the rate before and after the move. It put the cache's minute under "Flutter set-up and tidy" and never asked who reads what is saved. It read what went wrong, not whether each part earns its place. The record it could have used was wrong too: `ci-job-times.csv` keeps a run's last attempt only, so it had the simulator check failing 4 times in 44 when it was 25 in 48.

Replayed day by day on the new record, the warning of fix 3 would have named the simulator check on 22 December, and before that the signed iPhone build on 18 November and the Android bundle's failed downloads on 12 December.

**The fixes, in order.**

1. The simulator check goes back to `macos-latest`; the signed build stays on `xcode-27`. Tried by dispatch on a throwaway branch first. It moves again before April 2027 only if `macos-latest` has no Xcode 27 by then.
2. No workflow stores Flutter itself, only the Dart packages (`cache: false`, `pub-cache: true`), and a tag's copies are deleted once its release has passed.
3. `ci-job-times.py` also reports how often each job fails, by machine, and `watch-pr.sh` says so when a job's failure rate has jumped. This is what would have shown the fault within days of 18 December.
4. A store workflow started from a branch that may not publish is refused before it starts: 6 of the 45 failures, on 22 and 26 December.

## Log

- 2026-12-26: measured. Nothing in the pipeline changed.
- 2026-12-27: every attempt since 1 November read again, by machine; fixes proposed, nothing built.
- 2026-12-27: fixes 1 to 4 built. Fixes 1 and 2 were tried by dispatch on a throwaway branch, since deleted: run 52078699406, all eleven jobs passed. The iPhone check waited five minutes for a `macos-latest` machine, set Flutter up in 67 seconds without a stored copy, built in 203 seconds and passed its 4 tests on Xcode 26.6 (a step of 425 seconds). "Post Set up Flutter" took 4 seconds, and the branch left no stored copies. It is one run: it shows the check works there, not how often.
- 2026-12-27: Andrew asked whether the simulator check is needed at all, and doesn't see enough value in keeping it. Claude agrees: it found no fault in the app in 139 attempts, the MacBook runs the same tests, and the signed build compiles the app. Two things come first: the MacBook rule fires only on `ios/`, so it must also cover a Flutter or package update (`pubspec.yaml`, `pubspec.lock`), and `main` requires the check by name. When the MacBook isn't available, a trial build compiles the app, without the 4 tests. Not decided, and nothing changed; if the check goes, ID-1247 and ID-1230 are not needed.
- 2026-12-27: Andrew said yes to a work item for removing the check, ID-1251. ID-1247 and ID-1230 are closed; nothing is removed yet.
