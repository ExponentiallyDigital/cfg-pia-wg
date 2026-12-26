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

## Log

- 2026-12-26: measured. Nothing in the pipeline changed.
