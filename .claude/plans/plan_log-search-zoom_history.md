# History of the plan for ID-1342: how each point was agreed, 2026-12-30

What is to be built is in [plan_log-search-zoom.md](plan_log-search-zoom.md), and wins over this. Here later sections win over earlier ones.

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here.

## What Andrew asked, 2026-12-30

"enable text searching the app, router, and watchdog logs and to enable pinch gestures to zoom in and out the log contents plus a way to easily get to the start of the log (REFRESH takes you to the end)."

Two parts of this were closed before, and this request replaces both decisions:

- ID-229, pinch to zoom in the three logs: "will not be implemented".
- ID-295, ROUTER LOG can jump to the start and back: "not worth implementing". It came from LOG-4, where scrolling back through about 11,000 lines a page at a time took a long time.

## What the code does today

Read on 2026-12-30: parts of `lib/screens/router_log_screen.dart` (lines 58 to 185), `lib/widgets/common_fields.dart` (`LogPanel`) and `lib/widgets/slot_modal.dart` (`_WatchdogLogScreenState`).

| | APP LOG | ROUTER LOG | Watchdog log |
| --- | --- | --- | --- |
| Text held | All of it, in blocks of 100 lines | The newest 32 KB, and older pages as the reader scrolls up | All that was read, as one text |
| Letters | 11, fixed width | Not read | 11, fixed width |
| Opens at | The newest line | The newest line | The newest line |

## What each part has to deal with

- **Search in ROUTER LOG:** only part of the log is on the phone. A search of what is loaded could say "none" about a line that is on the router. Either the search reads the rest first, or it says how much it searched. The log and its older copy have been three quarters of a megabyte.
- **The start of ROUTER LOG:** the same, as every older page has to be read before the start can be shown. It says that it is reading, and can be stopped.
- **Zoom:** changing the size of the letters keeps the lines wrapped to the screen. Magnifying the whole picture would need sideways scrolling to read each line. A pinch must not fight with scrolling or with selecting text.
- **After a zoom or a search,** the reader's place is kept, and older pages arriving in ROUTER LOG don't move it (ID-099).
- **Colours:** a found word is marked without losing the colour its line has for an error or a warning.
- **Twelve languages:** new words on the screens need translations, which Andrew approves. The logs themselves stay left to right in Arabic.
- **Room:** the row at the foot already has three buttons, and four in the watchdog log, so where search and start go is a layout choice. A mock-up of each screen, in each state, at 320, 360 and 412, comes before anything is built.

## Added by Andrew, 2026-12-30: download, and three icons

- A download option, which takes nothing out of the log. COPY goes on taking out what identifies the network.
- Search, top and download are icons at the right of the row the title is on, each in its own colour: a magnifying glass, an icon for "top" to be found, and an arrow with a line under it.

The mock-up is `.claude/testing/notes/2026-12-30_log-icons-mock-up/log-icons.html`, with a picture beside it. It is not approved yet. What it proposes beyond the request:

- Colours: search `kHighlight` teal, top `kAssignColour` violet, download `kDnsColour` pink. None is the colour of a log's title.
- "Top" is Material's `keyboard_double_arrow_up`. `vertical_align_top` is the download icon turned over, so the two could be mistaken for each other. At the start it turns to point down and goes back to the newest line, since APP LOG has no REFRESH.
- Search opens a box under the title, with a count, a step up and a step down.
- In ROUTER LOG each of the three reads the rest of the log first, says how far it is, and can be stopped.
- The watchdog log's title takes two lines, the VPN's name on the second, shrinking at 320.
- After a download, a message says where the file is and that nothing was taken out of it.

What download has to deal with: Android saves in Downloads and an iPhone opens its own save window, neither of which the app does today (it only shares, `lib/screens/standalone_config_screen.dart` line 233). The file is named in SECURITY.md and the privacy policy is read for what it says about logs. Whether the widths fit is known only from the app's own drawing, in all twelve languages.

## Andrew's answers, 2026-12-30

He accepted the first mock-up, so what it proposes above stands, with these changes, which win where they differ:

- Icon set A (`search`, `keyboard_double_arrow_up`, `download`), all three in teal.
- Download opens the phone's own "save to" window, on Android and on iOS.
- The message after a download, in his words: "Saved in Downloads: router-log_2026-12-30_1842.txt", with Downloads in teal, then on the next line a red exclamation mark icon and "Log may contain credentials and sensitive information.", with "credentials" and "sensitive information" in amber.
- A line in APP LOG for each download: "(timestamp) (type of log) log downloaded to (location)". The type is router, app, or for a watchdog log its VPN's full name, such as wgc5:pia-aus_melbourne, in the slot's colour.
- The letter size is saved on the device, one size for all three logs. The privacy page and README say so.
- COPY takes the whole log while a search is open, as now.

The second mock-up, with only what changed, is `.claude/testing/notes/2026-12-30_log-icons-mock-up/log-icons-2.html`.

## Andrew's second answers, 2026-12-30

- **Zoom limits accepted:** letters from 8 to 33. Without a limit a pinch by accident could leave a log unreadable, and the size is remembered. The phone's own text size setting still applies on top.
- **The watchdog log's title is his layout:** the title at the top left, the icons at the top right, the VPN's name on the next line. Where a long title has to shrink, the VPN's name takes the same size.
- **The saved message is a pop-up in the centre of the screen,** with OK in teal at the right. It has HELP too, as every pop-up does (ARCHITECTURE 13.3).
- **Search keeps the last words used since the app started,** and never saves them to the device.
- **Privacy wording, his:** the app offers the ability to save unredacted router, app and watchdog logs to local storage, which may contain credentials and sensitive information.
- **Accessibility, agreed:** a spoken name for each icon; a red exclamation mark beside each error in ROUTER LOG and the watchdog log; a small gap between entries.
- **LOG VIEW SIZE, the last row in SETTINGS,** opens a pop-up with a horizontal slider, example text, the size as a number that can be typed within 8 to 33, and HELP, CANCEL and OK.
- **Searching for errors:** a box to tick in the search box, used with words or without them.

The third mock-up, with only what changed, is `.claude/testing/notes/2026-12-30_log-icons-mock-up/log-icons-3.html`. What it settles that he has not said:

- With words and the tick together, only errors that have the words in them are found. The tick is remembered as the words are.
- The error icon is APP LOG's, an exclamation mark in a circle. The tick finds what each log shows in red, so not APP LOG's amber warnings.
- In LOG VIEW SIZE the example changes at once and nothing is saved until OK. A number outside the limits dims OK and says "Enter a size from 8 to 33." A pinch and the slider set the same saved size, in whole numbers.
- The row is teal, as LANGUAGE above it is, with Material's `format_size` icon.

## Andrew's third answers, 2026-12-30

These win where they differ from what is above.

- **After a download** the pop-up's first line is "Saved to " and then the location and file name in teal. An empty line comes before the exclamation mark.
- **The SETTINGS row is LOG DISPLAY SIZE,** and so is its pop-up. Its note is "Set log display text size. Currently: 11."
- **The size is saved on the device** whether it was set by a pinch or by LOG DISPLAY SIZE, and all the logs open at it. It is one saved size, written when the fingers lift, not at each movement.
- **Search starts from the newest line** and goes to the oldest. Number 1 is the newest found, and the up arrow goes to the next older one.
- **Search by the type of line.** His sentence stopped at "allow searching on the different types of line entries in...", so this was a proposal, and he approved it as drawn ("it is perfect"), in place of the one tick for errors: APP LOG has Error, Warning, Success and Info; ROUTER LOG has Error, App, Watchdog and Router; the watchdog log has Error, Success and Routine. They are the types the logs are already coloured by. Several can be ticked, and none ticked means every type.

The fourth mock-up, with only what changed, is `.claude/testing/notes/2026-12-30_log-icons-mock-up/log-icons-4.html`.

## What building it has to deal with

- **The location's name.** The save window gives back a reference, not always a folder's name. The name is shown when the phone gives one; otherwise the message and the APP LOG line name the app it was saved with, such as a cloud drive. What each phone gives back has not been tested.
- **Cancelling** the save window saves nothing, shows nothing and logs nothing. A save that fails says so, and is logged as an error.
- **Three documents say the PIA username is never stored on the device,** "in any configuration": `play-store/privacy.html` 1.4, README's "What the app keeps on your device" and SECURITY.md 8. The watchdog log has the username in it ("Requesting PIA token for user ..."), so a downloaded log makes that untrue. Each needs the exception: a log you choose to download, saved where you choose.
- **The saved letter size** is a file in the app's private storage, as the language is. It is named in the same three documents, and SECURITY.md's count of what is kept changes. Andrew publishes the privacy page on the website.
- **Redrawing while pinching:** ROUTER LOG can hold three quarters of a megabyte, so laying all of it out at each movement may be too slow. Measure it first.
- **New words in twelve languages,** which Andrew approves from their back-translations.

- **The three "never stored" sentences** keep their promise and gain the exception. His wording, 2026-12-30: "The app can save unredacted router, app and watchdog logs to local storage. They may contain credentials and sensitive information. This occurs only when you choose to download these logs."
- **The error icons are not part of the text:** COPY and download leave them out.

## Reading ROUTER LOG a line at a time: measured and agreed

Andrew, 2026-12-30: "The router log is read and displayed in chunks today starting from the most recent entries", and he asked whether reading by line would make the display less smooth. The chunks have two reasons on record: `lib/router_log_paging.dart` says fetching three quarters of a megabyte over SSH is not something to do as the screen opens, and `_colourise` in `lib/screens/router_log_screen.dart` draws a page as one text so that a selection stays whole. None of the ways below changes the fetching.

Measured on this PC on 2026-12-30 in a throwaway widget test in debug mode, 23 pages of 480 lines, middle of three rounds, taken in turn; a run of five rounds before it agreed. A phone's times will differ, so only the ways are compared.

| | As now, a chunk is one text | Each line its own text | A chunk is one text, each line named for the screen reader |
| --- | --- | --- | --- |
| Pieces a screen reader gets from 480 lines | 1 | 480 | 480 |
| Add a chunk to a short log | 12 ms | 35 ms | 20 ms |
| Add a chunk to the whole log | 18 ms | 73 ms | 25 ms |
| One step of scrolling, whole log | 3.4 ms | 9.6 ms | 3.4 ms |
| Change the letter size, whole log | 250 ms | 748 ms | 436 ms |

- Andrew chose the third way on 2026-12-30: "One block, lines marked". Each line's first coloured part carries the whole line as its `semanticsLabel` and a `semanticsIdentifier`, and the line's other parts have an empty label. It also draws the gap between entries, by a taller line break, which is part of its extra time.
- It leaves one empty piece beside each line. Whether TalkBack or VoiceOver stops on those is not known. It is not tried with this item (Andrew, 2026-12-30): the whole app needs testing with a screen reader, which is ID-1348.
- Changing the letter size lays the whole log out again in every way, so a pinch can't do that at each movement. The picture is stretched while the fingers move, and the letters are laid out once when they lift.

## Agreed last, 2026-12-30: all four, as proposed

1. The types to search by, as in the fourth mock-up.
2. What the pop-up and the APP LOG line say when the phone doesn't tell the app the folder. Proposed: the name of the app it was saved with, such as Google Drive, and if that isn't known either, the file name alone.
3. What STOP does while ROUTER LOG is being read. Proposed: a download saves nothing, since half a log could be taken for all of it; a search keeps what it found and says that it covers only part of the log; top stays at the oldest line read.
4. New words not yet seen by him. The icons' spoken names: "Search the log", "Go to the start of the log", "Go to the newest line", "Download the log". When a save fails: "The log could not be saved." and the reason. When a search was stopped: "Only part of the log was searched."

Still to come: his go, his approval of the translations from their back-translations, and he publishes the privacy page. No test with a screen reader is part of this item, so nothing is claimed about one in the release note or the documents.

## Told to Andrew before his go, 2026-12-30

Two questions, and he said yes to both:

- Whether search, zoom, top and download are free for everyone. Proposed: yes, as reading a log and COPY are.
- Whether build 637 may be committed with this item alone if the allowance runs out after it. Proposed: yes, and the rest goes into the next build.

Done this way unless he says otherwise:

- The save windows come from a package and not from code of our own, as he prefers (2026-12-30): "I prefer that we not reinvent the wheel". See "The package for the save window" below.
- Only the three logs change, not the text boxes in DNS STATUS and DNS PATHS.
- In Arabic the title is at the right and the icons at the left, as every row turns round.
- A read of the whole of ROUTER LOG ends at the newest line there was when it began, though the router goes on writing.
- The pictures of the logs and of SETTINGS go out of date, and are redrawn only when he says.

What he does: logs the emulator in after a build is put on it, approves the translations, has the MacBook on for the iPhone tests before the commit, and publishes the privacy page.

## The warning comes before the save

Andrew, 2026-12-30: "The popup warning after saving a log should instead occur before a file is saved, and include a cancel button." This wins over what is above. The fifth mock-up is `.claude/testing/notes/2026-12-30_log-icons-mock-up/log-icons-5.html`.

- Tapping download opens the pop-up with the warning, and HELP, CANCEL and OK. In ROUTER LOG it comes before the rest of the log is read, so CANCEL costs no wait.
- OK goes on to the read, where there is one, and then the phone's save window. CANCEL reads, saves and logs nothing.
- Where the file went can't be known before the save, so "Saved to" and the location and name become a short message at the foot of the screen afterwards. It is the app's usual one, a snackbar, light with dark text, as he asked on 2026-12-30: a plain `SnackBar(content: Text(...))`, as `lib/screens/about_screen.dart` and `lib/widgets/paywall.dart` have. The location is not in teal there, since teal on that background is 1.6 to 1. The line in APP LOG stays.

## The package for the save window

Read from pub.dev on 2026-12-30. `share_plus`, which STANDALONE's SHARE uses, opens the share window: it sends a file to another app, and doesn't tell ours where a file was saved. So a second package is needed.

| Package | Save window on Android and iPhone | Notes |
| --- | --- | --- |
| `file_picker` 13.6.3 | Both | MIT, 6.2 million downloads in 30 days, updated 13 December |
| `flutter_file_dialog` 3.3.8 | Both | BSD, 126,000 downloads |
| `file_saver` 0.9.1 | Both | BSD, 397,000 downloads, not yet at version 1 |
| `file_selector` 1.1.0, Flutter's own | Neither: its table has a cross for both | BSD |

`file_picker` is the choice. Its documentation says that `saveFile` is given the bytes and returns the saved file's address, or nothing when the person cancels. It holds the whole file in memory, which is no trouble at under 1 MB.

To check when it is built: what the address looks like on each phone, and so whether a folder's name can be shown; whether it asks for any permission; that it leaves no temporary file on an iPhone, which a recent version fixed. THIRD-PARTY-NOTICES.md and BUILDING.md's table of packages gain it.
