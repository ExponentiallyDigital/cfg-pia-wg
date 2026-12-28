# Plan: screen checks and the Chinese pictures (ID-1158, ID-1144, ID-1136)

Where each item stands is its `Now:` line in BACKLOG.md, not here.

## Measured on 2026-12-26

**The boxes: cause confirmed.** The main menu was pumped in Chinese with the fallback font the picture test adds, and every paragraph was asked whether its style carries that font. Eleven Chinese paragraphs did not, among them the button labels. Those labels get a `ButtonStyle.textStyle` of their own (`_MenuRow` in `lib/screens/main_menu_screen.dart`; `lib/widgets/app_button.dart` does the same with a size), which replaces the style that carried the fallback. The app log's boxes are the empty kind and are traced too: `LogPanel` (`lib/widgets/common_fields.dart`) gives each part of a line `_style.copyWith(color: ...)`, which names `monospace` again. A span that names a font family replaces the whole list, fallback included (seen: the outer span has the fallback and each inner one has none). The inner spans need the colour only.

**The menu: reproduced at one step up in font size.** At 412 x 892 (top inset 48, bottom 24), with the Chinese font copied from the emulator (Noto Sans CJK):

| Text scale | English, Spanish, French | Chinese |
| --- | --- | --- |
| 1.0 | fits, rows 48 | fits, rows 48 |
| 1.15 | fits, rows 48 | scrolls by 9, rows 51 |
| 1.3 | scrolls by 4, rows 50 | scrolls by 52, rows 54 |

The cause is the taller Chinese line: a label of 17 points stays under the 20-point icon when enlarged a little, and one of 20 does not. The app does not limit text scaling. Andrew's phone is at 1.15 (its settings, seen on 2026-12-26). A side-by-side render is in `.claude/testing/languages/chinese/2026-12-26_menu-en-zh-1.15.png`; the emulator's installed build predates Chinese, so it has not been seen there.

## To do

1. ID-1158: find every paragraph without the fallback, screen by screen, with the paragraph walk above (router screens with the fakes `test/release/readme_screenshots_test.dart` uses), and give those styles the theme's fallback. On a phone the fallback is null, so nothing changes there.
2. Add to `test/screens/translated_screens_test.dart`: no missing character, no clipped text. Add every language to `test/screens/main_menu_fit_test.dart`.
3. ID-1144: make the Chinese rows no taller than the others at scale 1.15, and have the fit test run every language at 1.0 and 1.15, with a Chinese font's line height, or it passes on the fault.
4. Bring `.claude/testing/languages/chinese/boxes.py` into `scripts/` as the pictures' check. It was seen to find the five pictures Andrew reported, and nothing in English or French. It is not reliable on the shrunken store copies, so it reads the drawings they are made from.
5. ID-1136: redraw once, after all wording is final.
