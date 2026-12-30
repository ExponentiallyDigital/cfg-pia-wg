# Plan: test the whole app with a screen reader, and for people with impaired sight

Where it stands is in its items' own lines in BACKLOG.md or CHANGELOG.md, not here. Two items share this plan: ID-1348, screen readers, and ID-1349, impaired sight. Andrew asked for both on 2026-12-30, while the log screens' new icons (ID-1342) were being agreed: the whole app would need testing with a screen reader, not the logs alone.

## What is known already

- **ROUTER LOG:** a screen reader gets each chunk of the log as one piece, 480 lines in one of the widget tests of 2026-12-30. ID-1342 marks each line. Its way leaves an empty piece beside each line, and whether TalkBack or VoiceOver stops on those is the first thing to try. The measurements are in [plan_log-search-zoom_history.md](plan_log-search-zoom_history.md).
- **The code has few spoken names.** A search of `lib/` on 2026-12-30 for `Semantics`, `semanticLabel` and `tooltip:` found two uses: the main menu's rows and the button that browses regions. Buttons with words on them are read by their words, so what to look for is icons with none, such as the menu button in the header.
- **Colour as the only sign:** errors in ROUTER LOG and the watchdog log, which ID-1342 gives an icon. The slot colours always come with the slot's name.
- **Contrast** by calculation against the screen's background, `kBg`: teal 9.6 to 1, amber 8.5, lavender 8.1, wgc3's violet 6.7, red 6.1. The usual minimum for text is 4.5. On the light background that messages have, teal is 1.6 and amber 1.8, so neither is used there. The greys, `kMuted` and `kHint`, and the other colours were not calculated.
- An emulator's screen dump that shows no text is not evidence of a fault: ID-836 was raised from one and closed as not an app fault.

## Screen readers

Every screen, pop-up and form, with TalkBack on Android and VoiceOver on an iPhone:

- each control is reached, in a sensible order, and says what it is and what it does
- a change is announced: a message, an error, the "Applying" panel, a count in a search
- a main task is finished with the screen covered: make a VPN, assign a device, read a log
- a language that isn't English, and Arabic, which reads from the right

Flutter has checks for unnamed buttons and for the size of what is tapped, which could become a test of every screen. Look at those first, since they need no phone.

## Impaired sight

- the phone's text size at its largest, and its bold text setting, at 320, 360 and 412 wide; today only the main menu is tested with larger text, at 1.0 and 1.15 (`test/menu_fit.dart`)
- the phone's own magnifier
- contrast of every colour in `lib/app_colors.dart` on the backgrounds it is used on
- the common kinds of colour blindness: nothing is told by colour alone

## Not decided

- Who tests: Andrew, or someone who uses a screen reader every day, who would find more.
- Whether what is found is fixed in one release or several.
