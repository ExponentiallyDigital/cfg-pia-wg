# Plan: a new version of a GitHub add-on waits a week (ID-1330)

Where it stands is in its own lines in BACKLOG.md or CHANGELOG.md, not here.

## Why

The workflows run add-ons (GitHub Actions) written by other people, and the release workflow holds the store keys. Someone who breaks into an add-on's project can publish a bad version of it, and that is often noticed and withdrawn within days. Each add-on is pinned to one exact commit, so nothing changes by itself: the risk is in the moment a pin is moved.

Pins are moved in two places, and both took a version the moment it was published:

- Dependabot, weekly, by `.github/dependabot.yml`. zizmor's `dependabot-cooldown` says so in code scanning alert #136 ("insufficient implicit default-days (less than 7)"), seen by Andrew on 2026-12-29.
- `scripts/pin-actions-latest.sh` and its twin `scripts/pin-actions-latest.ps1`, which `build.sh` and `build.ps1` run only with `-updatepins`.

## Decision, Andrew, 2026-12-29

"yes, write up the seven-day wait for this release and when safe to do so, implement it."

## How

- **Dependabot:** `cooldown: default-days: 7`. It applies to version updates and not to security updates, which still come at once.
- **The scripts take the newest version that is at least seven days old**, not "nothing while the newest is young": an add-on that releases every week would then never be updated.
- **The age is GitHub's own `published_at` for the release**, not the commit's date, which whoever makes the commit can set to anything.
- **A version whose age can't be read isn't taken.** That covers one with no GitHub release, and the API not answering.
- A version that is pinned already is left alone however young it is, and is never moved back.
- The scripts say which newer version is waiting, and how old it is.
- The cache holds the choice in a new field, `agedTag`, so that a choice made before this change isn't used.

## Not covered

- The other six alerts on that page. Andrew closes them himself: Code-Review, Branch-Protection and Fuzzing were accepted in ID-1086, and the three zizmor notes are style (ID-1022).
- Flutter, the Dart packages and the Android tools, which have their own weekly jobs.
