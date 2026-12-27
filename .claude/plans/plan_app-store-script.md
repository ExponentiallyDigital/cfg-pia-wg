# Plan: two faults in `scripts/app_store_connect.py` (ID-1209, ID-1208)

## ID-1209: the purchase language check believes the API

What Apple's API returned on 26 December 2026 for the unlock purchase's localisations:

- Every approved language is listed twice: `APPROVED` and `PREPARE_FOR_SUBMISSION`. ID-1200 fixed the failure this caused, by treating a language as sent when any copy is with App Review.
- `zh-Hans` is listed once, as `PREPARE_FOR_SUBMISSION`, although App Store Connect's page showed it "Waiting for Review" and "Add for Review" was greyed out.

So the promotion still failed on `zh-Hans` (run 51940547653), after the version had already been sent to App Review. The App Store job shows red with everything done.

To settle before building: whether another endpoint says what is with App Review (the review submissions, for one). If none does, the choice is between a warning in place of a failure, and leaving it to fail. ID-1139 made it fail on purpose, because Chinese once stayed behind unnoticed, so this is Andrew's choice.

A production dry run prints every language and its state. It can only run from `dev`, `main` or a `v*` tag.

Andrew's choice on 26 December 2026: ID-1224 sends the purchase's name and description in all twelve planned languages to App Review ahead of their releases, so they are approved before any promotion reads them. ID-1209 stays for a language added later and is built after ID-1224. If the API offers nothing better, the recommendation is a warning in place of the failure, with each language's state read from the website in the release report (ID-1217); Andrew hasn't decided that.

**Decided and built, 2026-12-27:** Andrew chose the warning. Apple's documentation, read that day, does have a better source: a purchase has `versions`, each with a state of its own (`WAITING_FOR_REVIEW` and `IN_REVIEW` among them), and a review submission's items can name one (`inAppPurchaseVersion`). That would also explain why each approved language is listed twice, once for each version (inferred). It isn't used, because its real answers can only be read with the store key, in a workflow run, and nothing was to be pushed that day.

## ID-1208: the two age rating questions

Apple added `datingAndRelationships` and `sharedLocation`. Andrew answered both No by hand on 23 November 2026 (ID-694). The script sends only the answers it lists (`AGE_NONE`, `AGE_NO`), so every listing run warns about these two.

`python scripts/app_store_connect.py age-rating` prints each question's shape, which says which list each belongs in. The test is in `scripts/test_app_store_connect.py` (ID-510).

## Not covered

Whether the purchase's Chinese wording will read `APPROVED` once Apple has reviewed it. If it does, ID-1209 only bites while a new language is waiting.
