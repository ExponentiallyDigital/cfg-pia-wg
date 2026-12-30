# Plan: the store captions fit their pictures

Where it stands is in its items' own lines in BACKLOG.md or CHANGELOG.md, not here. Items: ID-1352 (the script and picture 7) and ID-1353 (the other six pictures).

## What was seen, 2026-12-30

Looking at the redrawn store pictures of build 637, the Japanese caption of picture 7 ran off both edges. All 96 captions were then laid out as build 636's script does it, and measured against the picture's 1,080: seven were wider. Each was then seen cut off in the pictures committed in build 636, which both stores show.

| Language | Pictures |
| --- | --- |
| German | 8 |
| Dutch | 4 (its first line touches both edges), 8 |
| Japanese | 1, 4, 7 |
| Russian | 3 |

The words are as approved, and stay as they are.

## Root cause

`build` in `scripts/play-screenshots.py` never checked that a caption fits. It took any caption of three lines or fewer at the first size tried, and `wrap` gives a caption back whole when one word is wider than the picture ("WireGuard-Konfigurationen" at that size) or when it has no space to break at, as in Japanese. A caption with line breaks of its own was made smaller only down to a set size, and used even if it was still too wide.

The checks passed because `find_boxes.py`, `check_pictures.py` and `picture_languages.py` read what is in a picture, and none asks whether a word is cut off.

## Where else

Can't apply elsewhere: `build` is the only place a caption is laid out, for both stores, and every caption it is given was measured. The app's own screens have their own check for cut-off text.

## The fix

A line can also end after a Japanese comma. The size goes down until every line fits, a line of its own that is still too wide is broken once more, and a caption that doesn't fit even then stops the build and is named. `scripts/tests/test_captions.py` builds each caption but the Arabic ones and looks for a letter at either edge.

Picture 7 is built again in build 637, since the router log's picture is one of those Andrew approved for it. The other six need his word, since pictures are made again only when he says so. They need no drawing, only the captions put on the screens there are: `python scripts/play-screenshots.py 1 3 4 8` and `python scripts/app-store-screenshots.py 1 3 4 8`, keeping the pictures of the table above.
