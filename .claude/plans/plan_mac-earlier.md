# Plan: a release asks GitHub for its Mac earlier, and doesn't repeat checks that have just passed

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here. Agreed by Andrew on 2026-12-30, from the session review of build 636's release.

## Why

In build 636's release the signed iPhone build got no Mac twice, and the attempt that worked began 41 min 34 s into the release run. The run took 1 h 12 min 51 s.

| Signed iPhone build | Attempts | No Mac |
| --- | --- | --- |
| On `macos-latest`, 2 November to 18 December 2026 | 40 | 6 |
| On `xcode-27`, 18 to 30 December 2026 | 25 | 4 |

- The rate is about the same on both, so changing the machine is not shown to help. Apple requires the iOS 27 SDK, which `xcode-27` has, from April 2027 (ID-631).
- Up to 29 December, 16 of the 29 iPhone jobs that got no Mac, the simulator check's included, started between 14:00 and 17:00 UTC. How many jobs ran at each hour was not compared.
- GitHub allows no retry until every job in the run has ended. In a release the slowest are the checks, so a first refusal at 15 minutes waited until 26.

## What is there already

- A tag run looks for a signed iPhone build made from the same source, and for checks that passed on it, and uses them (`scripts/find-recorded-build.sh`, ID-685). They come only from a `release.yml` run, so a pull request's checks are never found.
- The step that finds the signed build runs on the Mac itself, so a tag run needs a Mac even when nothing is left to build.
- In build 636 the checks passed on the pull request at 14:07 UTC, and the release run started them again at 14:11. The full tests took 19 minutes the second time.

## What it would have saved, worked out on 2026-12-31

From the times GitHub kept of two releases. It assumes that a Mac would have come after the same wait at the earlier hour, which can't be known.

| | Build 636 | Build 637 |
| --- | --- | --- |
| From opening the pull request to the end of the release run | 95 min 49 s | 90 min 59 s |
| With the iPhone build started beside the checks, in a run of its own (points 1 and 4) | about 62 min | about 67 min |
| **Saved** | **about 34 min** | **about 23 min** |
| With only the checks not repeated (point 3) | saves about 11 min | saves about 3 min |

- **Points 1 and 4 are where the time is.** They belong together: a run of its own can be tried again the moment it is refused.
- **Point 3 saves nothing when a Mac comes at once,** since building the iPhone app takes 25 minutes and the checks 17. It is worth it only for runs without a Mac, and for ending the Android upload's wait of 8 to 16 minutes.
- **Point 2 is worth the least,** and is needed only so that a tag never waits for a Mac.
- Of build 637's 23 minutes, 7 were the wait for a person, which ID-1354 ends by itself.

**Proposed: build 1 and 4 first, and 3 only if the next releases still wait for it.** 2 follows from how the early build is sent.

## To work out before building

1. **Start the signed build beside the pull request's checks.** A trial build of `dev` does that today, by hand. Whether the release script starts it, or the pull request does, is a choice.
2. **Need no Mac at the tag when the build is there.** The upload to TestFlight uses Apple's tool on the Mac. Either the early run uploads it, which puts a build on TestFlight before the merge, or a Linux job sends what was kept, if Apple's interface allows it.
3. **Take the pull request's checks as the release's,** when the source is the same to the byte. What makes that safe to trust is written down first, as ID-685 did: nothing is taken from a run that someone without push rights could start.
4. **A retry that doesn't wait for the rest of the run.** An iPhone build in a run of its own can be retried at once.

Added on 2026-12-31:

- **Nothing goes to TestFlight before the merge.** So the early run builds, signs and keeps the app, and the tag run sends it. That settles half of point 2.
- **Keeping the signed build must not fail the release.** In build 637 the app was built and accepted by Apple, and the step that keeps a copy failed. The whole job then failed, and the next attempt built the app again, 25 minutes. The step is only there to save time later, except in an early run, whose whole purpose it is.
- **A build number can be used once at Apple.** If SonarCloud finds something, the fix is the next build, and the early one is thrown away. That is the cost of starting early: about 25 minutes of a Mac that others wait for.

**Decided by Andrew on 2026-12-31** (decisions A and B of build 638's release plan): our release script starts the early run, so that the weekly update pull requests don't use up Macs. An early build that a SonarCloud finding makes useless is thrown away.

## What was built, 2026-12-31

- **Points 1 and 4:** `watch-pr.sh` starts `release.yml` on `dev` with `iphone_only` for a pull request from `dev` to `main` that has a build's title. It is a run of its own, so it can be tried again at once.
- **Point 2:** on the tag, the Linux job `send-iphone` waits for that run and for the checks, then sends the app through Apple's Build uploads API (`app_store_connect.py upload-build`). The Mac job runs only when nothing was sent.
- **Trust is ID-685's, unchanged:** a kept build is found by the hash of the source tree, and taken only from a `release.yml` run on `dev`, `main` or a tag, which only someone with push rights can start.
- **Keeping a copy of the signed build no longer fails a release.** In an early run, where it is the whole purpose, it still does.
- **Point 3 was left out,** as proposed above: it saves 3 to 11 minutes, and nothing when a Mac comes at once.

**Not yet seen:** Apple taking a build through that API. It is tested against a stand-in written from Apple's documentation, so the next release is its first real run, and if Apple refuses, the Mac job sends the same signed build.

A release stays safe if any of this isn't found: it builds and checks as it does now.

## How the saving is known

Before anything is built: the table above. Afterwards, from the release email (ID-1340), which is why that comes first.
