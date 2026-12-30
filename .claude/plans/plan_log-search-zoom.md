# Plan: search, zoom, top and download in APP LOG, ROUTER LOG and the watchdog log (ID-1342)

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here. This is the whole of what was agreed with Andrew on 2026-12-30, final and in one place. How each point was reached, with his words, the measurements and the packages compared, is in [plan_log-search-zoom_history.md](plan_log-search-zoom_history.md), which need not be read to build it.

Pictures, in `.claude/testing/notes/2026-12-30_log-icons-mock-up/`: `log-icons-3.png` (title, error icons, gap, the size pop-up), `log-icons-4.png` (search, the SETTINGS row) and `log-icons-5.png` (download). Where a picture and this text differ, this text wins.

## The title row

- The title stays where it is, top left. At the top right, three teal (`kHighlight`) icons, 44 wide each: `Icons.search`, `Icons.keyboard_double_arrow_up`, `Icons.download`. With an empty log all three are `kHint` and do nothing. In Arabic the row turns round.
- Spoken names: "Search the log", "Go to the start of the log" ("Go to the newest line" once at the start), "Download the log".
- The watchdog log's VPN name moves to a line of its own under the title, in its slot's colour. A title too long for the row shrinks, and the VPN's name takes the same size.
- The buttons at the foot don't change. All of it is free. Only these three logs change, not DNS STATUS or DNS PATHS.

## The lines

- Each error line in ROUTER LOG and the watchdog log starts with `Icons.error_outline` in red, as APP LOG's do. The icon is never in copied or saved text.
- A small gap between entries, 4 to 5 at letter size 11.
- ROUTER LOG keeps one text for each chunk. Each line's first coloured part carries the whole line as `semanticsLabel` and a `semanticsIdentifier`; its other parts have an empty label. The gap is a taller line break. Not tried with a screen reader (ID-1348), so nothing is claimed about one.

## Search

- The icon opens a box under the title and closes it, as the cross does. Placeholder "Find in the log". A count "1 of 4", an up arrow (next older), a down arrow (next newer), a cross. An arrow with nowhere to go is `kMuted`. Capitals don't matter.
- Under it, a tick box for each type of line, in the line's colour, wrapping on a narrow phone: APP LOG Error, Warning, Success, Info; ROUTER LOG Error, App, Watchdog, Router; watchdog log Error, Success, Routine. Several can be ticked; none means every type. Words and ticks together: lines of those types with the words in them.
- Number 1 is the newest found. Found words are tinted, the present one outlined in yellow, and the line keeps its colour; with ticks and no words the whole line is marked.
- The words and ticks are kept until the app closes, for all three logs, and never saved to the device. A type a log doesn't have is ignored there.
- ROUTER LOG shows what it finds in the part it holds at once, and reads the rest meanwhile. "Not found in the whole log." only after all of it was read. After STOP: "Only part of the log was searched."
- New lines or REFRESH search again, and the reader's place is kept (ID-099). The field asks the keyboard not to learn, as every field does.

## Top

Goes to the first line; the icon turns to `keyboard_double_arrow_down` and goes back to the newest. In ROUTER LOG the older chunks are read first; after STOP it stays at the oldest line read.

## Reading the whole of ROUTER LOG

One reader for search, top and download: "Reading the whole log: 312 of 748 KB", a bar, and STOP in red. It ends at the newest line there was when it began.

## Download

1. A pop-up: a red `error_outline`, "Log may contain credentials and sensitive information." with "credentials" and "sensitive information" in `kWarn`, and HELP, CANCEL, OK. CANCEL reads, saves and logs nothing.
2. ROUTER LOG reads the rest. STOP saves nothing.
3. The phone's own save window, from the `file_picker` package (`FilePicker.saveFile` with the bytes). Names: `router-log_2026-12-30_1842.txt`, `app-log_...`, `watchdog-log_wgc5-pia-aus_melbourne_...`, since a colon isn't allowed. Nothing is taken out of the text; COPY goes on taking out what identifies the network, and takes the whole log while a search is open.
4. A plain `SnackBar`, as the rest of the app: "Saved to Downloads/router-log_2026-12-30_1842.txt". Where the phone doesn't tell the folder: the name of the app it was saved with, or the file name alone.
5. A line in APP LOG: "router log downloaded to Downloads", "app log downloaded to ...", "wgc5:pia-aus_melbourne watchdog log downloaded to ...", with the slot in its colour.

Cancelling the save window does nothing more. A failure says "The log could not be saved." and the reason, and is logged as an error.

## Size of the letters

- From 8 to 33 in whole numbers, 11 at first, one size for all three logs. The phone's own text size still applies on top.
- A pinch in any log: the picture is stretched while the fingers move, and the letters are laid out once and the size saved when they lift. The reader's place is kept, and a pinch doesn't start a scroll or a selection.
- SETTINGS, last row, teal, `Icons.format_size`: "LOG DISPLAY SIZE", note "Set log display text size. Currently: 11." It opens a pop-up of that name: an example of three log lines in a box of fixed height, a horizontal slider, the number in a field, 8 and 33 at the ends, and HELP, CANCEL, OK. The example changes at once and nothing is saved until OK. A number outside dims OK, outlines the field in `kWarn` and says "Enter a size from 8 to 33."
- Saved as a small file in the app's private storage, as `language.txt` is. FORGET ROUTER IP leaves it.

## Documents

- `play-store/privacy.html` 1.4, README "What the app keeps on your device" and SECURITY.md 8 each gain the saved size (SECURITY.md by file name and in its counts), and his words: "The app can save unredacted router, app and watchdog logs to local storage. They may contain credentials and sensitive information. This occurs only when you choose to download these logs." Their "never stored ... in any configuration" sentences gain that exception, since the watchdog log holds the PIA username.
- README's sections on the three logs and SETTINGS; ARCHITECTURE 13; TESTING.md; BUILDING.md's table of packages; THIRD-PARTY-NOTICES.md; README's testing figures.
- Pictures go out of date and are not redrawn (ID-1350 comes first).

## Changed after Andrew's first try, 2026-12-30

Where these differ from the text above, these win.

- Everything found has one quiet tint, a quarter less bright than the first build's, and the present one two thin yellow lines as well (option A of the mock-up).
- "No match found" in place of "Not found in the whole log.", and "Log saved." in place of "Saved to ...", since the name can be changed in the save window. APP LOG's line names the folder, as in "Router log downloaded to: Downloads", or says "Log saved." where the phone doesn't tell it.
- The privacy page has his three sentences. Nothing says what FORGET ROUTER IP does with the size; it leaves it.
- A 599 KB router log took 36 seconds to search for errors and 46 for a word, and the screen jerked. Cause, inferred for the tablet: 19 round trips, each drawn, and a screen-reader mark on every line, built whenever any app uses Android's accessibility service. Timed on the PC with a router that answers in 50 ms: 13.7 seconds of the app's own work with the marks and 1.3 without. Now the rest is read in pieces of 256 KB and drawn once, the marks are made only for a screen reader, and the reader's place is held in the same frame: 4 round trips and 0.5 seconds.
- What is found is painted behind the text. Marked in the text, each letter typed laid the whole log out again: 450 ms a letter on the PC, and 80 now.
- Drawing the whole log once is still one frame of about 0.4 seconds on the PC. A list that builds only what is in view took 2 to 4 ms, but the phone's own select all would then not cover the whole log, so it is not done.

## Order of work, with one stop

1. Shared parts first, each with its tests: the size and its file, the search over lines, the title row, the reader, the save.
2. APP LOG, then the watchdog log, then ROUTER LOG, then SETTINGS. `sh scripts/check-screens.sh` on the changed screens only.
3. All new strings in twelve languages at once, near the end, when no English will change; a second reading of the warnings.
4. Documents, then `sh scripts/full-test.sh --coverage` and `sh scripts/ios-tests.sh` once each, side by side if the PC allows it.
5. Try the save window on the emulator and the iPhone Simulator: what the saved address looks like, whether a permission is asked for, and that no temporary file is left.
6. **The one stop.** Andrew gets everything together: the translations to approve, the emulator to log in to and try, the store note. The commit waits for his word.

A fault in something outside this item is filed, not fixed.
