# Plan: a release asks GitHub for its Mac earlier, and doesn't repeat checks that have just passed

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here. Agreed by Andrew on 2026-12-30, from the session review of build 636's release.

## Why

In build 636's release the signed iPhone build got no Mac twice, and the attempt that worked began 41 min 34 s into the release run. The run took 1 h 12 min 51 s.

| Signed iPhone build | Attempts | No Mac |
| --- | --- | --- |
| On `macos-latest`, 2 November to 18 December 2026 | 40 | 6 |
| On `xcode-27`, 18 to 29 December 2026 | 22 | 3 |

- The rate is about the same on both, so changing the machine is not shown to help. Apple requires the iOS 27 SDK, which `xcode-27` has, from April 2027 (ID-631).
- 16 of the 29 iPhone jobs that got no Mac, the simulator check's included, started between 14:00 and 17:00 UTC. How many jobs ran at each hour was not compared.
- GitHub allows no retry until every job in the run has ended. In a release the slowest are the checks, so a first refusal at 15 minutes waited until 26.

## What is there already

- A tag run looks for a signed iPhone build made from the same source, and for checks that passed on it, and uses them (`scripts/find-recorded-build.sh`, ID-685). They come only from a `release.yml` run, so a pull request's checks are never found.
- The step that finds the signed build runs on the Mac itself, so a tag run needs a Mac even when nothing is left to build.
- In build 636 the checks passed on the pull request at 14:07 UTC, and the release run started them again at 14:11. The full tests took 19 minutes the second time.

## To work out before building

1. **Start the signed build beside the pull request's checks.** A trial build of `dev` does that today, by hand. Whether the release script starts it, or the pull request does, is a choice.
2. **Need no Mac at the tag when the build is there.** The upload to TestFlight uses Apple's tool on the Mac. Either the early run uploads it, which puts a build on TestFlight before the merge, or a Linux job sends what was kept, if Apple's interface allows it.
3. **Take the pull request's checks as the release's,** when the source is the same to the byte. What makes that safe to trust is written down first, as ID-685 did: nothing is taken from a run that someone without push rights could start.
4. **A retry that doesn't wait for the rest of the run.** An iPhone build in a run of its own can be retried at once.

A release stays safe if any of this isn't found: it builds and checks as it does now.

## How the saving is known

From build 636's times, before anything is built: what the release run would have taken with each of the four. Afterwards, from the release email (ID-1340).
