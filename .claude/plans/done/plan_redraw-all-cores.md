# Plan: redrawing the pictures takes less time (ID-1346)

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here. Asked for by Andrew on 2026-12-30.

## Brought up to date, 2026-12-31

- **There is much less to save since ID-1350.** Only the pictures of changed screens are redrawn, and `--all` is for a new language or a change to every screen.
- **Most of the time isn't drawing.** On 2026-12-30 the five changed screens were drawn in twelve languages. Each language took about 16 seconds by the times on its files, and the test's own clock said 2. The rest is Flutter building the same test again, since the language is given to it as it is built (`--dart-define=STORE_LANGUAGE`).
- **So there is a simpler way to try first:** build the test once and give it the language as it runs, from the environment, or have one run go through all the languages. By those figures it saves about 14 seconds for each language after the first, 2 and a half minutes in all, without running anything side by side and without the risks below.
- **The check for missing characters is slow again.** The script says "PyTorch is not there", though it is installed: on this PC it stops with "DLL load failed while importing _C" (2026-12-31). The reason isn't known. With it the whole set was checked in about a minute (ID-1335).

## What it takes today

`scripts/redraw-pictures.py` runs its steps one after another: English, then each of the eleven other languages, then the store pictures, the emails, the widget and the checks. Read from the script on 2026-12-30.

Worked out from the times on the picture files of the last whole redraw, 2026-12-29 from about 23:29 to 23:37:52. It is one run, and the times are inferred from the files, not taken by a timer.

| Part | Took about |
| --- | --- |
| Each language's screens | 21 s |
| The eleven other languages together | 4 min |
| The store pictures | 1 min 45 s |
| The emails and the widget | 2 min 45 s |
| All the drawing | 8 to 9 min |
| The three checks after it, measured apart (`plan_picture-checks.md`) | 2 min 48 s |

A figure of 34 minutes for six languages, given to Andrew on 2026-12-30, was wrong as a drawing time: that run also made the store pictures and the emails, and ran the old check for boxes, which took more than 20 minutes and now takes about one.

So there are minutes to save and not half an hour.

## To find out first

- How many cores one language's drawing uses. If it already uses many, several at once gain less.
- The time of each step, by a timer, on one whole run. A redraw is made only when Andrew says, so this waits for the next one, or is measured on copies in a folder of their own.

## What to watch for

- **`test/release/picture_builds.json` is written by every language's run.** Two at once could lose each other's lines. Each run needs its own file, joined at the end.
- **Windows refused that file twice on 2026-12-29** while another program was reading it (error 1224, ID-1331).
- **Two `flutter test` runs share the `build` folder.** Whether they disturb each other there is not known.
- **The store pictures and the emails** go through the languages one by one in Python, so they can be shared out too.
- **A failure must stop the whole run and name its picture,** as now, and not be hidden among several at once.
- The PC stays usable: not every thread is taken.

## How it is known to be right

The pictures drawn several at once are the same, file by file, as those drawn one after another at the same build.
