# Plan: the tests on GitHub finish well inside their time limit (ID-1338)

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here.

## What was measured, 2026-12-31

Read from the logs of five pull request runs. The time is from the first test's line to the last one's, so it leaves out building the tests.

| Run | Date | Tests | Files | Seconds |
| --- | --- | --- | --- | --- |
| 51596233701 | 24 December | 4,150 | 280 | 553 |
| 51914257545 | 26 December | 4,405 | 301 | 533 |
| 52032914329 | 27 December | 4,822 | 307 | 644 |
| 52162735737 | 27 December | 5,194 | 310 | 677 |
| 52725473480 (build 637) | 30 December | 5,509 | 341 | 827 |

- **There is no single cause.** Between the first and the last there are a third more tests, and they take half as long again. Of the 274 seconds added, 180 are in files that are new since, and the rest is spread over the old ones.
- **The largest single growth is `test/screens/translated_screens_test.dart`,** from 12 to 51 seconds. The next is `test/unit/watchdog_email_languages_test.dart`, from 20 to 31. Both do their work once for each language, and languages were added in between.
- How it was worked out: each pause between two finished tests is given to the file of the test that ended it. Several files run at once, so it is a share of the time and not a file's own length.
- **The same code varies by itself.** Build 636's tests took 946 seconds on the pull request and 1,150 on the release run 24 minutes later. Build 637's took 847 and 795.
- On Andrew's PC the same tests take 4 min 38 s.

## What to do about it

1. **Share the tests out between two or three jobs at once.** Flutter has `--total-shards` and `--shard-index` for it. By the figures above two jobs would take about 7 minutes each, and three about 5. This is what brings it under 10 minutes and keeps it there as tests are added.
2. **Then the languages' tests:** see whether `translated_screens_test.dart` builds something again for each language that could be built once. It is worth at most 40 seconds, so it comes second.

## What was built, 2026-12-31

- **Three jobs, "Flutter tests (1 of 3)" to "(3 of 3)".** `scripts/test_shares.py` puts each test file in one share by its size, rather than Flutter's own `--total-shards`, so that the file list of each share can be read and counted. The whole project's analysis runs in the first.
- **"Quality & static analysis" keeps its name and waits for them.** Its first step fails unless all three passed, since GitHub takes a skipped check for a passed one.
- **The three coverage files are joined** before SonarCloud, the coverage report and the branch floors read them.
- The second change above, the languages' tests, was not made: it is worth at most 40 seconds.

## Seen on GitHub, 2026-12-31

On a throwaway branch, deleted afterwards. The step is "Flutter tests with coverage".

| Run | Share 1 | Share 2 | Share 3 | Whole run | Result |
| --- | --- | --- | --- | --- | --- |
| 52781719746 | | | | | One test failed in share 1, and "Quality & static analysis" failed with it, as it should |
| 52785313843 | 6 min 14 s | 4 min 17 s | 3 min 53 s | 11 min 15 s | Passed |
| 52787439468 | 6 min 19 s | 4 min 38 s | 5 min 11 s | 11 min 18 s | Passed |

- **No test is left out:** 5,488 passed and 57 were skipped, 5,545 in all. The PC's unshared run has the same total, 5,494 and 51.
- **The coverage is build 637's exactly,** whose `lib/` is the same: 13,495 of 13,929 lines and 5,578 of 6,132 branches. On the PC the three shares joined and one unshared run agreed in all of their 69,992 line and branch records.
- The failure was in the test's own setup: it stands for a PC and left `GITHUB_ACTIONS` set, so `release_report.py` kept the tokens, as it must on GitHub. `test/release_scripts_harness.dart` unsets it.

## What to watch for

- **"Quality & static analysis" is one of the seven checks GitHub requires before a merge to `main`,** so a job of that name has to remain, and must fail when any share fails.
- **SonarCloud, the coverage report and the branch floors need the coverage of all the shares joined.** The joined figure is compared with that of an unshared run of the same code: the same lines, or it isn't right.
- **No test may be left out.** The shares' counts add up to an unshared run's, 5,452 passed and 57 skipped for build 637.
- `release.yml` calls the same workflow, and `wait-for-checks.sh` waits for it by name.
- Each share sets up Flutter for itself, about half a minute.

## Not proposed

- Raising the 30-minute limit: it hides the growth and saves nothing.
- Leaving the coverage out on pull requests: SonarCloud needs it there.
