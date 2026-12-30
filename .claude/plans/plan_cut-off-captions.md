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

Picture 7 is built again in build 637, since the router log's picture is one of those Andrew approved for it. The other six need his word, since pictures are made again only when he says so.

## The other six, step by step (ID-1353)

Every caption was laid out with build 636's script and with build 637's on 2026-12-31. Eight differ: the seven of the table, and Japanese 2, which wasn't cut off and now breaks before "VPN" instead of after it. The widest of the 96 is now 988 of 1,080, the Arabic ones included.

1. `python scripts/play-screenshots.py 1 3 4 8` and `python scripts/app-store-screenshots.py 1 3 4 8`. They need no drawing, only the captions put on the screens there are, so the headers go on saying build 636. The scripts build every language, and the files of the others come out byte for byte the same, as they did for picture 7.
2. `git status` shows 30 changed pictures, six on five devices, and no other. Anything else stops the work.
3. Each of the 30 is looked at, in the size it is sent.
4. The full test, then the commit, which is a build number of its own and needs no app release.
5. **Google Play:** `gh workflow run play_listing.yml --ref dev -f rehearse=true`, then the same without the rehearsal. It has to run from `dev`, since `main` still has the old pictures: a publish from `main` before the next merge would put them back. It should send 60 of the 360: from the first changed picture of a set to its end, that is 1 for German, 5 for Dutch, 8 for Japanese and 6 for Russian, on each of three devices. The rehearsal shows whether that is so.
6. **App Store:** its pictures can be changed only on a version that isn't yet in review, so they go with the next app release. Its run should send 12.

The item closes when both stores have them. If it is closed for Google alone, the App Store's part becomes an item of its own.
