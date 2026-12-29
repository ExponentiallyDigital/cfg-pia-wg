# Plan: the release script can be started again (ID-1294)

Where it stands is ID-1294's own lines in BACKLOG.md or CHANGELOG.md, not here.

## Why

`scripts/drive-release.sh` takes a release from the tag to both stores. It can run for longer than the watch that runs it, which stops at 30 minutes. On 2026-12-28 it was started again for build 635 and refused, because it counted its own tag's run as another release.

## What it does now

Read in the script on 2026-12-29. Only the first row has been seen to happen.

| Started again while or after | What happens |
| --- | --- |
| The tag's own release run is still going | It stops: any run of `release.yml` that isn't finished counts as another release |
| The release run has passed | It carries on, since a tag already on GitHub isn't made again and the run is watched to its result |
| A trial build was started after the tag's run | It stops after fifteen looks, because it reads only the newest run of `release.yml` |
| The listings were published | It publishes them again |
| A promotion is still going | It starts a second one, from internal to alpha |
| A promotion has passed | It starts again from internal to alpha |
| Production has passed | It promotes all three again, production included |

## Root cause

The script starts each step without first reading whether GitHub has that step already, finished or going. The tag is the one step it does look for. Seen once: on 2026-12-28 it took its own tag's run for another release. The other rows of the table are read from the script.

## Where else

- Andrew's answer: yes, search the other release, promotion and watch scripts, and fix what is found in this build (2026-12-29).

| Script | Has it? | What is done |
| --- | --- | --- |
| `scripts/open-bot-pr.sh` | Yes, for the Flutter, Android tools and helpers pull requests. When the branch was pushed and opening the pull request then failed, every later run is refused by its own leftover branch. When the pull request is open, a second run stops before it closes the older one | It looks for its pull request first. With none open it replaces its leftover branch; with one open it only closes the older one |
| `scripts/watch-pr.sh` | Started again, it may re-run a pull request's failed checks once more | Left. Those checks publish nothing, and the number of attempts can't tell its own re-run from the one GitHub makes for a missing machine |
| `scripts/play_promote.py` | No harm: promoting the same build again writes what is there already | Left |
| `scripts/app_store_connect.py` | No: every step reads the store first (ID-468) | Left |
| `.github/workflows/release.yml` | No: a re-run asks each store whether it has the build (ID-468, ID-1181) | Left |
| `scripts/release-preflight.sh`, `scripts/wait-for-checks.sh`, `scripts/wait-for-release.sh` | No: they start nothing | Left |

## How I would build it

All of it is in `scripts/drive-release.sh`. No new way to call it: the same command is given again.

1. **Another release** means an unfinished run of `release.yml` whose `headBranch` isn't this tag. Such a run still stops the script, a trial build from `dev` included.
2. **The tag's own run** is found with `--branch <tag>`, so a later trial build can't hide it. On 2026-12-29 that call gave build 635's run for `v0.8.265`.
3. **The listings** are published only when they haven't been since the release run started. `need_listing` already asks that; the question moves to a function that answers yes or no. A listing run still going is watched instead of started again.
4. **Each promotion** is looked up by its exact title, `Promote build N - A to B`, before it is started:
   - passed: said, and skipped
   - queued, waiting or running: watched to its result, and approved if it is production, which the title check already allows
   - a run that still has the plain title `Promote release`: waited for until it has its own, as `promote` does now
   - passed for one store only: the script stops and says which store is left, because finishing a half promotion is Andrew's choice
   - failed, or none: started, as now
5. **The read-back** reads the production run that was found, so starting it again after everything has passed ends with RELEASE DONE and changes nothing.

A dry run's title ends in `(dry run)`, so it is never taken for the real one.

### Rejected

- **A file that records how far it got.** It could disagree with GitHub, which is the record.
- **Asking Claude to pass the stage by hand.** The stages exist, but that relies on remembering which one, and `production` is refused when a promotion is still running.

## How it is shown to work

In the release script's tests (`release_drive_test.dart`, `release_drive_stops_test.dart`, `release_drive_stages_test.dart`), whose stand-in for `gh` in `test/release_scripts_harness.dart` learns the runs' branches, states and titles. Each of the first five is first seen to fail on today's script:

- started again with its own release run going: watched on, and the release finishes
- after each promotion has passed: that one isn't made again, and the next is
- with a promotion going, and with production waiting for approval: watched, approved once, and no second one started
- after the listings: not published again
- after production: no promotion, and the read-back
- another tag's run, or a trial build, still going: stops, as now
- one store only: stops and names the other
- the existing tests pass unchanged, apart from the one that expects any running release to stop it

The next real release is watched for the ordinary path. A restart isn't forced on a real release to test this.

BUILDING.md 2.1.10 step 7 and the script's own header say that it can be started again.

## Log

- 2026-12-29: plan written from the script. Nothing is built.
- 2026-12-29: built, with `test/unit/release_drive_restart_test.dart`: 11 of its 12 tests failed on the old script. The one that passed is a failed promotion being started again, which it did already. `open-bot-pr.sh` is put right too. A real release has not been run with it.
