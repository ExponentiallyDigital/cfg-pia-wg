# plan_app-store-whats-new.md - the App Store's "What's New" repeated an old release's (ID-813)

## The item as raised (Andrew, 2026-12-01, word for word)

ID-813 BUG: App Store "what's new" incorrect. v0.8.234 is on the app store but has the what's new (play) block from v0.8.225. The new "router DNS options" screenshot is correctly on the App Store.
  - the App Store shows the same what's new for versions 0.8.225, 232, and 234. Prior what's new blocks are correct.
  - Check what's changed with the release scripts to cause this regression issue.

## What the runs showed (2026-12-03)

- Promote run 46402960710 (build 604, beta to production) logged: `App Store version 0.8.234: PREPARE_FOR_SUBMISSION: attach this build, then send it to App Review`, then `Attached build 604.` and `Sent 0.8.234 (604) to App Review.` No "What's New" line: the version already existed, so `promote_production` took its `found` branch, where `fill_whats_new` kept any note that wasn't empty.
- A version made by the listing run (`cmd_listing`, which uploads screenshots and the description), by the release's `attach-build`, or by hand goes through `editable_version`, which makes a new version when none is editable. Apple copies the last version's localisation into it, "What's New" included, so 0.8.232 and 0.8.234 each started with 0.8.225's note, the last one promotion wrote into a version it made itself.
- Not a change to the release scripts as such: `fill_whats_new` (ID-549) was written to fill an empty note and keep a written one, and the regression appeared once versions began to be made ahead of promotion, which copied the old note in.

## The fix

`set_whats_new` writes the build's TestFlight notes, which `whats-new` sets from the release's Play note, whenever the version's note differs, and says when it replaced one carried over. It runs only while the version can still be edited (`attach` or `submit`); a version with App Review, or approved, is left alone. Tests: `scripts/test_app_store_connect.py`, `WhatsNewOnAVersionMadeElsewhere`.

Not covered: 0.8.232 and 0.8.234 are released, and their notes can't be changed now.
