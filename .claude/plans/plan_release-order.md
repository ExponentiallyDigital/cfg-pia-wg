# Plan: the release order and its guides (ID-1211, ID-1212, ID-1217, ID-1219)

## ID-1211: production only from beta, and a script that can wait

The documented order is internal to alpha, alpha to beta, beta to production, which `scripts/drive-release.sh` does. It also tags, publishes the listings and approves production in the same run. On 26 December Andrew wanted to try the test builds before production, so the script was not used, the promotions were run by hand, and internal went straight to production (run 51940547653). Alpha (51940863236), beta (51940941568) and beta to production (51941299838) followed.

Two changes:

1. `promote.yml`, in "Check the inputs", and the promotion scripts refuse production from any track but beta.
2. `drive-release.sh` takes a stage: tag and watch, listings, or promotion. Each can be run alone, in that order, and a stage checks that the one before it happened.

## ID-1212: outside settings

A new step in BUILDING.md 2.1.10: list every setting changed outside the repository, with what it was, what it became and whether it went back. CONTEXT.md already says to write each one down as it happens (ID-1203).

What that list would have held on 26 December: the `store-upload` branch rule added and removed; RevenueCat "Sandbox testing access", changed days earlier and put back to Anybody; the Play Console's trader status and AI asset declarations; 0.8.261 removed from App Review; 10 GitHub caches deleted.

## ID-1217: where a state was read

The report at the end of a release names, for each store, where its state was read: the run's log, the console's page or the public page. Apple's API said a draft where the page said "Waiting for Review".

## ID-1219: which branches may use the keys

The `store-upload` environment allows `dev`, `main` and `v*`. A trial from another branch needs a rule added by Andrew under Settings, Environments, `store-upload`, Deployment branches and tags, and removed afterwards. While it is there, code on that branch can use the signing keys and store logins.

## Not covered

The App Store refuses a new version while the last one waits for review. On 26 December Andrew had 0.8.261 removed from review to let 0.8.262 through.
