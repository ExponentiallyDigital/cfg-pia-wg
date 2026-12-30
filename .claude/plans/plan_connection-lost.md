# Plan: a job that lost its connection is run again (ID-1354)

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here.

## What happened, 2026-12-30

Build 637's iPhone job, attempt 2 of run 52728713520, on GitHub's Mac:

- The app was built, signed and accepted by Apple's check. Then the step **Keep the signed build for this source tree** failed at 10:49:28 UTC: `Failed to CreateArtifact: Unable to make request: ENOTFOUND`. That was GitHub's own storage.
- The clean-up step after it failed at 10:49:59: `urllib3.exceptions.NameResolutionError ... Failed to resolve 'api.appstoreconnect.apple.com' ([Errno 8] nodename nor servname provided, or not known)`. That was Apple.
- `drive-release.sh` stopped at 10:52:58. Claude read that only after Andrew passed on GitHub's email, and started the job again at 10:59:56, 7 minutes after it had ended. It then passed.

## Root cause

`RERUN_CAUSES` in `scripts/drive-release.sh` is `HTTP 429|Too Many Requests|Could not resolve host`. The last is curl's wording. Node says ENOTFOUND, and Python says NameResolutionError or "nodename nor servname", or on Linux "Name or service not known" and "Temporary failure in name resolution".

## Where else

Read in the scripts on 2026-12-31:

- **`scripts/watch-pr.sh`** has a copy of the same list, `CAUSES`, so a pull request's checks would stop the same way.
- **`PROMOTE_CAUSES`** is made from `RERUN_CAUSES`, so it is mended with it.
- **`scripts/retry-download.sh`** has a list of its own for downloads by Gradle and Flutter, whose messages differ. It stays.

## The change

1. One list in `scripts/release-lib.sh`, which both scripts read already, with the wordings above.
2. **It is matched against the step that failed first.** Both scripts read the last 40 lines of the failed job, and here those were the clean-up's. A real fault followed by a clean-up that lost its connection would be run again for the wrong reason.
3. Once, as now. A second failure stops the script.

## The checks

- That day's log lines, in the tests of both scripts: each re-runs the job once.
- A fault of our own, with a lost connection only in the clean-up after it: it stops.

## Not in this item

- The failed attempt may have left a signing certificate in the Apple account, since its clean-up couldn't reach Apple. The next attempt revokes only its own. Andrew can see it in his developer account under Certificates.
- An attempt that fails after the app is built builds it again from the start, which took 25 minutes here. That is in [plan_mac-earlier.md](plan_mac-earlier.md).
