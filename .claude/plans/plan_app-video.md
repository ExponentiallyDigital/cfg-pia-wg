# Plan: a short video of the app working (ID-1325)

Where it stands is ID-1325's own lines in BACKLOG.md or CHANGELOG.md, not here.

Someone deciding whether to buy the unlock can't see what the app does for them: without it, WATCHDOG is an empty screen. A short video shows it working. Andrew put it in Next Release on 2026-12-29, while the unlock screens were being reworded (ID-1324).

## What was discussed on 2026-12-28

- **Andrew asked** whether Claude could make a short video of the app in use, with the features a user needs most.
- **What was offered:** a 60 to 75 second portrait video with no sound, made on the PC with ffmpeg from the screen pictures in `images/`, whose device names and addresses are invented. It moves from screen to screen, zooms in on what matters, shows where to tap, and has a short caption for each step.
- **Its limits:** it would be animated from still pictures, so typing and waiting don't look real. A real recording needs Andrew's router and login, and could show his devices and addresses. Claude can check frames, text and timing, but Andrew has to watch it.
- **Andrew's order:** he makes a watchdog first, as that creates the tunnel too, and sets a tunnel as the default connection. So MANAGE was dropped from the story.
- **The story then proposed:** the problem (PIA's WireGuard connections expire without warning); WATCHDOG, which creates the tunnel and keeps it running; the default connection; the exceptions in DEVICES; checking it in NETWORK, with the alert email; and where to get the app.
- **No draft was approved or made.** The talk moved to what happens to a device that isn't pinned while the default tunnel is off.

## What has changed since

- The quick start now says to pin every device, and to keep the default connection for new ones. The video tells the same story, so step 3 becomes "pin everything" and the default connection catches what is new.
- What happens to a device that isn't pinned was measured and written up (ID-1283, README 5.4.3). A caption about it says no more than that section does.

## Still to decide

- Where it is shown: the website, YouTube, the store pages, or a link from the unlock screens and the quick start. A video inside the app would make the download bigger, and the app fetches nothing it doesn't need, so a link fits better.
- Whether Apple and Google accept an animated video on their store pages. Claude recalled on 2026-12-28 that Apple wants real screen recordings, and that hasn't been checked.
- Whether the unlock screen for WATCHDOG also shows a small example of the email that says a VPN was rebuilt. It proves the same point without a video.

## Not to be confused with

`app-store/demo_video_shot_list.md` is the recording made for App Review (ID-456). It shows a real home network, goes to Apple only, and is never posted.

## Whether it works

The app tracks nothing. The stores give the number of installs and of purchases, so the two can be compared before and after. With few sales that is a rough guide only.
