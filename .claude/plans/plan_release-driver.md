# Plan: the release preflight and the release driver (ID-982)

Andrew, 2026-12-21, after build 620: "There was too much manual intervention required for this release and I had to push you to keep the release on track." This plan carries the design and the reasoning; the item in BACKLOG.md carries the status.

## What went wrong in build 620 (from the run logs and the transcript)

1. The store screenshots were redrawn and nothing in the release sent them. Andrew asked, twice (ID-979).
2. The iOS simulator job on the pull request failed at its 20-minute step limit at 15:37 UTC, then spent 20 minutes in clean-up steps on the same runner and was cancelled by the 45-minute job limit at 15:57. The failure was seen in the polling output at 15:44 and waited out; Andrew had to say it (ID-909, BUILDING 2.1.10 step 4).
3. The production approval was refused with a 403: the documented command had been written without the prefix that blanked `GITHUB_TOKEN` and `GH_TOKEN`, which build 619's approval used (ID-981).
4. The `pubspec.yaml` bump to 621 was not applied, because the command that carried it was denied by a hook and the result was not read back (ID-983).
5. The waits were separate loops, each moved to the background after ten minutes, with notifications arriving while no step was being read. Nothing said what to do when a step fails.

## Design

Two scripts in `scripts/`, run from Git Bash. Neither reads a secret, neither prints one, and both use `env -u GITHUB_TOKEN -u GH_TOKEN` for every `gh` call that changes anything or reads environments.

### `release-preflight.sh` (before the merge): fails, naming each cause

- the `gh` login can read a run's `pending_deployments` (a `GET` on the last promotion run, which a token without the Deployments permission refuses with 403);
- no `release.yml` run is in progress;
- `pubspec.yaml`'s version and build equal the newest CHANGELOG block's (ID-983 holds this as a test as well);
- the newest block has a play fence of 500 characters or fewer and a header with no `in progress`;
- the PR's SonarCloud new issues and `new_duplicated_lines` are 0 (read with `curl`, as CHANGE-PROCESS 8 step 5 says);
- `git diff --stat <previous tag> -- play-store/screenshots app-store/screenshots` is empty, or it prints that both listing workflows are part of this release (ID-979).

### `drive-release.sh <build>` (after the merge): one run from tag to read-back

1. tag the merge commit (checks the tag is `v` and the version on `main`), push to both remotes;
2. watch the release run job by job and step by step, printing each change (the replacement for hand loops);
3. when the pictures changed: run `app_store_listing.yml` then `play_listing.yml` from `main`, each to its result;
4. promote internal to alpha, alpha to beta, beta to production, both stores, each to its result; approve production once, only for a run whose title names this build and the production track;
5. read each store's state back from the promotion's own log (Play: "Promoted ... to production"; App Store: "Sent ... to App Review") and print one summary.

### Failure policy, written down so the script applies it

- A step that failed while its job keeps running, in a pull request's check: cancel the run and `gh run rerun --failed`, once.
- The same in a release run: never cancel (BUILDING 2.1.10 step 5). Wait for the job to end, then re-run the failed job once if the log shows a download error, a 429, or "not acquired by Runner".
- A second failure of the same job, or any failure not on that list: stop, print the job, the step, the last 40 lines and where the log artifact is, and do nothing more.
- No step waits past its own job's `timeout-minutes` plus five minutes without saying so; a job still running then is reported and, in a pull request's check only, cancelled.

## Tests

Each preflight check is run against a stub `gh` and fixture files, and must be seen to fail with its condition broken and pass with it restored (CHANGE-PROCESS 3). The driver's pieces that decide (the failure policy, the title check before approval) are functions with the same tests. What cannot be tested is the first real release run, which is watched closely.

## Not covered

Merlin, the router, the App Store's review result (Apple releases the version itself), and the cause of the simulator stall (ID-909).

## Decisions

- Andrew, 2026-12-21: keep the `GITHUB_TOKEN` variable and its token (made 2026-09-26 for the pin updates); approvals run with the variables taken away.
- Open: whether the driver also opens the PR and merges it, or starts at the tag. Recommended: starts at the merge, since merging has its own check (Sonar, Andrew's standing permission) and is one command.

## Log

- 2026-12-21: built `scripts/release-lib.sh`, `release-preflight.sh`, `watch-pr.sh` (the pull request's checks, with the cancel-and-re-run of a failed step in a running job, which the plan had under the driver) and `drive-release.sh`, with `test/unit/release_scripts_test.dart` (33 tests; a fake `gh` and `curl`, a real git repository with a bare origin). Seen failing with the defect put back: the login check, the note's length counted in characters not bytes, the version comparison, the title check before an approval, the one-re-run policy on a cause and on any cause, the read-back, the order of the listings, the cancel, the other checks of the pull request. Not seen: a real release (ID-985). The driver does not open or merge the pull request; the checklist in BUILDING.md 2.1.10 does that by hand.
