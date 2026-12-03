# plan_help-home-row.md - HELP beside HOME, teal-bordered, and even button rows (ID-808, ID-810)

## The items as raised (Andrew, 2026-12-01, word for word)

ID-808 UI: modify all occurrences of the HELP button appearing as a single line above the HOME button, move them adjacent to each other with HELP on the left and HOME on the right and both on the same horizontal axis; this allows more display area for app windows and screens. Also, alter the box surround from brown to teal to match the HOME button surround, retain the existing colour of the HELP text, so that for ALL occurrences of the HELP button throughout the app including pop-ups, the UI is consistent.

ID-810 UI: wherever the HELP button appears in a button row eg. in the REBOOT ROUTER popup, make that row evenly spaced. Currently the HELP button is left aligned with uneaven padding between it and the next two buttons. Scan all instances of where this occurs and change them to have even spacing between buttons; all buttons must be centred across the screen and must have even padding.

## Decided with Andrew, 2026-12-03

- The house style changes to the new standard: HOME is no longer full width on a screen that has HELP; the two share the bottom row in equal halves, HELP at the left. The HELP button's border is the house teal and its label keeps its peach (`kHelpColour`), the one button whose border and label differ.
- The same applies where HELP is a full-width line above another bottom button: the paywall, the region picker, the licences and the slot parameter editor.
- A dialog's button row may wrap to a second, still-centred row on a narrow phone.

## What was built

- `AppButton` and `LogButton` take a `borderColour`; `HelpButton` and `logHelpButton` pass `kHighlight` with the label's `kHelpColour`.
- `AppScaffold` puts HELP and HOME in one row, `Expanded` each with 12 between, as `LogButtonRow` spaces the log screens' buttons.
- `dialogButtons` lays HELP and the dialog's own buttons out as one `Wrap`, `spaceEvenly` and centred, so every dialog with HELP is even.
