# Plan: the pictures' checks are quick and right (ID-1335)

Where it stands is in its own lines in BACKLOG.md or CHANGELOG.md, not here.

## Why

`scripts/redraw-pictures.py` ends with three checks. On 2026-12-29:

- `scripts/find_boxes.py`, which looks for a box drawn in place of a missing character, took more than 20 minutes for 487 pictures.
- `scripts/check_pictures.py`, which reads the build number in each picture, said `images/es/alert-email-recovered.png: names no build`. The picture does say "v0.8.266 build 636". It stops the script, so the last check never ran.

## Measured, 2026-12-29, one picture of 1440 x 3120

| How | Time | Best score |
| --- | --- | --- |
| `find_boxes.py` as it is, one core, while the redraw ran | 16 s | 0.6670 |
| the same sum with PyTorch on 16 threads | 1.5 s | 0.6670 |
| the same on the graphics card | 0.2 to 0.5 s | 0.6670 |

The whole set, on the pictures of build 636, after the change:

| Check | Before | After |
| --- | --- | --- |
| `find_boxes.py`, 487 pictures | more than 20 min | 1 min 9 s |
| `check_pictures.py`, 1,063 pictures | 4 min 49 s | 29 s, and no false complaint |
| `picture_languages.py`, 968 pictures | not changed | 1 min 10 s |

The scores were the same on the three pictures compared. The PC has 16 cores, 32 threads and an RTX 5070 Ti. The PyTorch on it was the version without graphics-card support; Andrew put in `2.16.0+cu132`, the same version with it. The first command Claude gave him had `--no-deps`, which left out the 14 packages it needs, and PyTorch didn't load until they were in.

## How

- `find_boxes.py` does its sums with PyTorch, on the graphics card when there is one and on the whole processor when there isn't. Without PyTorch it does them as it does now, so the script still needs only numpy and Pillow.
- What counts as a box doesn't change: the sizes, the shapes and the cut at 0.90 stay. The test plants a box and sees it found by each way of doing the sum.
- `check_pictures.py` reads a picture again, enlarged, when the first reading is missing the build, and complains only if the second is too. It shares the pictures out over half the processor's threads.
