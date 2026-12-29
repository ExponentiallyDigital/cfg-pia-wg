# Plan: a save that Windows refuses is tried again (ID-1331)

Where it stands is in its own lines in BACKLOG.md or CHANGELOG.md, not here.

## Root cause

While `git diff` reads a changed file on Windows, it holds the file in a way that makes Windows refuse a save of that file. Dart reports it as error 1224, "user-mapped section open", and Python as error 22, "Invalid argument".

What shows it, measured on 2026-12-29 in a throwaway repository, with three loops of git running at once:

| While the file was saved | Saves | Refused |
| --- | --- | --- |
| nothing ran | 873 | 0 |
| `git status` ran | 2,625 | 0 |
| `git diff --stat` ran | 2,609 | 65, all error 22 |
| `git diff --stat` ran, saving to a new file and renaming it | 2,359 | 29, "access denied" |
| `git diff --stat` ran, trying again every 0.05 s | 4,889 | 140 at first, 0 in the end, longest wait 0.10 s |

It stopped `scripts/redraw-pictures.py` twice that day, on `test/release/picture_builds.json`, and is very likely what stopped `scripts/work_item.py` on BACKLOG.md once (the same error 22; what ran at that moment wasn't seen).

Both redraws failed about two seconds after one of Claude's turns ended (22:21:57 and 22:26:06, against failures at about 22:22:00 and 22:26:08). So something that starts at the end of a turn runs `git diff`. Which program was not seen: our own Stop hooks run `git diff` on CHANGELOG.md only, and in 45 quiet seconds no git ran at all. It isn't anything Andrew had open.

## Where else

Andrew's answer: "Approved and "go" for: search our scripts for other places that save files the way that fault needs, and then propose one fix for all of them" (2026-12-29). Every save in `scripts/`, `tool/`, `test/release/` and `live/` was listed. These 22 save over a file that git tracks (19 were counted at first; the new test found the two `network-traffic` scripts, and a failing one `build.sh`, which saves by copying):

- Python: `work_item.py`, `language_units.py` (and `add_language.py` through it), `ci-job-times.py`, `store_review_times.py`, `svg-dark-variant.py`, `widget-pictures.py`, `readme-crops.py`, `email-pictures.py`, `play-screenshots.py` (and `app-store-screenshots.py` through it), `network-traffic-logical.py`, `network-traffic-representative.py`.
- Dart: `test/release/picture_build.dart`, `tool/translations.dart`, `tool/third_party_notices.dart`, `tool/ios_package_pins.dart`, `tool/flutter_pin.dart`, `tool/helper_pins.dart`, `tool/android_tools.dart`.
- PowerShell and shell: `pin-actions-latest.ps1`, `build.ps1` and `build.sh` (Info.plist), `pin-actions-latest.sh`.

The rest save logs, temporary files or files git doesn't track, which `git diff` never reads.

## The fix proposed

One small helper for each language that saves a file, and when Windows refuses, tries again every 0.05 seconds for up to 5 seconds, then fails with the same error as now. The scripts above use it. A test holds a file the same way and sees the save go through, and another fails if one of these scripts saves a tracked file without the helper.

Not chosen: saving to a new file and renaming it, which was refused too; and stopping whatever runs `git diff`, which isn't ours to stop.

## Not covered

Flutter saves the pictures themselves, in its own code, so a clash on a picture would still stop a redraw. None has been seen.
