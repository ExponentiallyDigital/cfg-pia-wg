# Plan: the iPhone simulator tests stall on GitHub (ID-1204)

## What was seen on 26 December 2026

Run 51927172656, the release pull request's checks. All times UTC.

- The app built (09:25:43 to 09:29:47). The test step started at 09:29:48 and hit its 20-minute limit at 09:50:07.
- The xcodebuild log ends at 09:37:03 with the simulator "unable to connect to com.apple.instruments.deviceserv[ice]". No test case ever started. A copy of the log is in `.claude/testing/logs/2026-12-26_ios-stall/`, which git ignores.
- The job then sat in its closing step from 09:55:38 until its 45-minute limit cancelled it at 10:09. A normal cancel, a forced cancel and "Cancel workflow" in the browser all did nothing.
- The rerun passed. Its test step took 9 minutes 48 seconds (10:15:22 to 10:25:10).

A run that passed that morning (51914257545) took 5 minutes 30 seconds for the same step, on the same simulator (iPhone 18 Pro, iOS 27.0, the same identifier), the same runner image (xcode-27-arm64 20261216.0451) and Xcode 27.1. So neither the simulator chosen nor the image explains it.

## What is already known

- ID-909 turned parallel testing off, after two stalls where a copy of the simulator could not connect.
- ID-1078 saw three runs in a row pass afterwards.
- The simulator is picked as the first iPhone listed (`grep -E '^ +iPhone' | head -1`), which is on the oldest runtime.
- The output is filtered to test results, so a quiet screen proves nothing.
- A count of past stalls from `gh run list` is wrong: it shows only the latest attempt, so a run that was rerun looks like a pass. The attempts API is needed.

## What to do, in order

1. Boot the simulator and wait for it before testing (`xcrun simctl bootstatus <id> -b`). Inferred, not shown: the tests may be starting against a simulator still booting.
2. On failure, keep the simulator's own logs (`xcrun simctl diagnose`, or `log show`), so the next stall can be explained.
3. Count past stalls properly, from every attempt.
4. If no test has started within a few minutes, stop, keep the logs, restart the simulator and try once more inside the step.

## How it is proved (Andrew, 2026-12-27)

Ten runs in a row on GitHub, the first definition of done, is withdrawn: each takes 15 to 20 minutes. Instead:

- The stop, the logs and the retry are seen on the MacBook with a faked stall. A pass there says nothing about whether GitHub's machines still stall, since the stalls were only seen on those.
- No run is started just to test this. The next five pull request checks that run anyway are the evidence, read from every attempt.

## What was built and seen (26 December 2026, UTC)

`scripts/ios-sim-tests.sh` builds the tests, boots the simulator and waits for it, then runs them. If no test has started in 240 seconds it stops, keeps the simulator's logs in `ios-sim-logs/`, restarts the simulator and tries once more. CI and `scripts/ios-tests-mac.sh` both run it.

Past runs, read from every attempt: 28 runs of the test step from 18 to 26 December, 4 of which hit the limit of about 20 minutes. The simulator was listed as "(Shutdown)" when the step began. The rerun that passed on 26 December also waited 120 seconds on "unable to connect" before it recovered: 5 minutes 58 seconds from the end of the build to the first test, against 2 minutes 22 seconds in a healthy run.

On the MacBook:

- A normal run: the first test started 36 seconds after boot, 4 passed, exit 0.
- A faked stall, with the limit set to 60 seconds: stopped at 61 seconds, the logs kept (4 files), the second try passed all 4 tests, exit 0, nothing left running.

## A stall in another place (27 December 2026, UTC)

Pull request 123, run 52032914329. The simulator tests passed at 01:04:57, in 12 minutes 24 seconds. The step after them, "Post Set up Flutter", started at 01:05:13 and was still running at 01:32:36. In the eleven runs recorded it took 2 to 83 seconds.

What it does: `subosito/flutter-action` with `cache: true` saves two caches when the job ends. GitHub's cache list showed the 44 MB one, the Dart packages, saved at 01:05:48. The other, Flutter itself (2,022 MB for pull request 122), was not in the list for 123, so it is inferred that its upload is what stalled. Why it stalled is not known.

What the 2 GB cache is worth: GitHub keeps a pull request's cache to that pull request, so each new one uploads its own. "Set up Flutter" took 50 to 108 seconds in all eleven runs. The action has a separate `pub-cache` input, so the packages can be cached without Flutter itself.

## Not covered

The cause is unknown. Whether the wait for the simulator prevents the stall on GitHub's machines is not known until the next five pull request checks have run.
