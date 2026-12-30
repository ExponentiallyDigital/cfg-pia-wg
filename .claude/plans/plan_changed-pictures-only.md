# Plan: only the pictures that changed are redrawn and sent to the stores

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here. Item: ID-1350.

## What Andrew decided, 2026-12-30

"when we get to that, only redraw the changed pictures and we'll only upload changed pictures to the stores ... I am ok with some screens showing a different version in the app header: old screens will show 636 and new screens will show 637". Pictures are still redrawn only when he says so. This replaces the rule that the whole set is always redrawn, in CONTEXT.md 1.0.5, CHANGE-PROCESS.md section 8 step 2 and the head of `scripts/redraw-pictures.py`.

## What does it the other way today

Read on 2026-12-30:

- `scripts/redraw-pictures.py` takes no options and draws everything, since each picture shows the build in its header.
- `test/release/picture_builds.json` records the build each picture was drawn at, and the script deletes it first. What `picture_builds_test.dart` asks of it has to allow pictures of different builds.
- `upload_screenshots` in `scripts/app_store_connect.py` deletes every picture of a set and sends the set again.
- `.github/workflows/play_listing.yml` replaces each set whole too.

## To find out first

- How to know which pictures changed. Drawing them all and comparing with the header left out is sure, and saves nothing in drawing time. Naming the screens that changed is quick, and can miss one.
- Whether each store lets one picture of a set be replaced and keep its place. Apple's order can be set, as `app_store_connect.py` already does when it sends one again. Whether Google Play's can is not known; if not, a language's set with a changed picture is sent whole, and the others are left alone.
- Apple's copies carry a checksum (`sourceFileChecksum`), which may tell an unchanged picture from a changed one.

## The first use

The logs and SETTINGS change with ID-1342: `images/03.02-watchdog-log.png`, `05.01-router-log.png`, `05.02-router-log-guard.png`, `06.0-app-log.png`, `06.01-settings.png` and the same in each other language, and any store picture made from one of them.

## What was built, 2026-12-30

- **Which pictures changed is said by name:** `python scripts/redraw-pictures.py 05.01 06.01`. Each is drawn in every language, with the tablet's picture of the same screen, the crops and the store pictures made from it. Naming can miss a screen, so the names come from the screens the release's work items changed. `--all` is the whole set, and with nothing named it draws nothing.
- **It checks itself:** it stops when a picture asked for wasn't drawn at this build, when one made from it wasn't written, and when any other picture under `images/`, `play-store/` or `app-store/` changed. The pictures are then read back against the build each was drawn at, from `test/release/picture_builds.json`.
- **`picture_builds_test.dart`** no longer asks for one build. It asks for a record of each picture, none for a picture that is gone, and the same build for one screen in every language.
- **Google Play** gives each picture's hash and lets one be deleted, and a new one goes last (the `edits.images` reference, read 2026-12-30: list, delete, deleteall and upload, with no way to order them). So `scripts/play_pictures.py` keeps the pictures at the start of a set that are the same, and sends again from the first that differs.
- **Apple** gives back the checksum a picture was sent with. `upload_screenshots` keeps those that match and are finished with, deletes the others, sends the changed ones and puts the set in order.
- **When a store gives no hash that agrees, the whole set is sent, as before.** Neither store's hashes had been read on a real run when this was written.
- **`play_listing.yml` has a rehearsal** (`-f rehearse=true`): everything but publishing, then Google Play checks the edit and it is deleted.

## Seen on real runs

Build 637's release, 2026-12-30, in which picture 7 changed in every language:

- **Google Play, rehearsal from dev** (run 52725471254): 270 kept and 90 sent, 6 and 2 in each of 45 sets. Google accepted the edit, and it was deleted. So Google's hashes are those of the files we send.
- **Google Play, published from main** (run 52740730380): the same 270 and 90.
- **App Store, published from main** (run 52740100158): 7 kept and 1 sent in each of 28 sets, 196 and 28, and the purchase's picture kept. Apple finished with all 225, and the run took under 4 minutes. The production promotion after it was not refused over a picture.
