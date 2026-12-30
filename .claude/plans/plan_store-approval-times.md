# Plan: upload, review and approval times read from the App Store and Google Play (ID-1341)

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here. Split from [plan_release-report.md](plan_release-report.md) on 2026-12-30, when Andrew moved the work to BACKLOG section 4.2. The release email (ID-1340) doesn't depend on it.

## What Andrew asked, 2026-12-30

"Can you query the App and Play stores for when a build was uploaded and when it was approved? This would save me from copying and pasting times and dates from email, and this would go into the CSV file that we've recently added."

The file is `scripts/ci-data/store-review-times.csv`, written by `scripts/store_review_times.py` (ID-1312). Until this is built, Andrew gives the times and Claude adds them with `store_review_times.py add`.

## What each store can tell us

Read on 2026-12-30 from Google's public interface description and Apple's public documentation. Neither store has been asked with our keys yet.

| | Uploaded | Sent for review | Approved |
| --- | --- | --- | --- |
| App Store | Yes, `uploadedDate` on the build | Yes, `submittedDate` on the review submission | No field for it. Apple's notification records are dated, and can be read afterwards |
| Google Play | No field found; our own upload step has the time | No field found; our own promotion has the time | No time, only the release's state (`releaseLifecycleState`): in review, approved and not published, published, not approved |

TestFlight: the beta review submission has a `submittedDate` too, and its state. How soon an internal tester has a build is a row in the file today, and where that time would come from was not looked into.

## Google Play: look once a minute

Approval has taken 20 to 40 minutes, on the eight releases timed exactly. A job started by the production promotion looks at the state once a minute and notes when it becomes published. That is right to about a minute.

## App Store: two ways

Approval has taken from 5 h 27 min to 22 h 32 min, on the ten releases timed exactly. A GitHub job may run for six hours, so one job can't wait for it.

1. **Apple's notifications, which Claude recommends.** Apple sends a message to a web address when the version's state changes (a webhook, event `APP_STORE_VERSION_APP_VERSION_STATE_UPDATED`). It keeps a dated record of each message, which we read afterwards from `/v1/webhooks/{id}/deliveries`. It needs an address on Andrew's website and one setting at Apple.
2. **A look every 30 minutes.** Simpler, and right only to within about 30 minutes, longer when GitHub starts it late. It adds up to 48 runs a day to the Actions list.

Andrew has not chosen between them.

**Seen on 2026-12-30:** Apple's public listing, which needs no key (`https://itunes.apple.com/lookup?id=6824823717&country=au`), has a `currentVersionReleaseDate`. For 0.8.266 it said 21:14 UTC, and Andrew gave 19:22 UTC (6:22 am in Melbourne) as when it became available. That is 1 h 52 min apart on one release, so it is not the approval time, and what it does mark is not known.

## To find out before building

- Whether Apple keeps the record when the address does nothing with the message, and for how long.
- Whether the date in the record is when the state changed, to the minute, against one of Apple's emails.
- Whether our Google key may read the release's state, and how soon the state changes after Google's email.
- Whether our Apple key may create and read a webhook.

## How the times reach the file

The rows are added on this PC before the next commit, beside `ci-job-times.py`, since no workflow commits to `dev`. A time from a look every 30 minutes is marked in the file as not exact.

## The checks

- Tests on recorded answers from each store: approved, still in review, refused, and no answer.
- One real release's rows, written with no time typed by Andrew, agree with the stores' emails.
