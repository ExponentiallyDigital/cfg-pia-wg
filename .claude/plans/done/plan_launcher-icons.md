# Plan: replace flutter_launcher_icons

Written 2026-12-26. Nothing here is built. Related items: ID-375 (retire the wrapper), ID-374 (the wrapper itself), ID-825 (the hook that refuses the direct command), ID-592 (the `cli_util` override).

## Why

The package is not being actively maintained, and it damages our Xcode project.

- The latest release is 0.14.4, published 10 June 2025, and the newest commit on its `master` branch has the same date (read 2026-12-25).
- [PR #549](https://github.com/fluttercommunity/flutter_launcher_icons/pull/549), a one-line fix for the Xcode project damage, has been open since 11 March 2024. Our comment of 6 November 2026 is the last one on it, and the repository shows 151 open issues (read 2026-12-25).
- Writing iOS icons, it sets every `ASSETCATALOG` line of `ios/Runner.xcodeproj/project.pbxproj` to the icon set's name. `tool/launcher_icons.dart` puts those lines back (ID-374).
- It asks for `cli_util ^0.4.1`, so `pubspec.yaml` overrides it to `^0.6.0` (ID-592).

## Options

### A: remove the generator and keep the committed icons

The generated icons are already tracked in git. When the artwork changes, a generator is run once by hand and the output committed.

- Removes a dependency and, probably, the `cli_util` override. The packages have not been resolved without it, so this is inferred from the comment in `pubspec.yaml`.
- Removes the wrapper, its test, the hook rule and the icon step in every workflow and build script. It closes ID-375.
- Cost: changing the artwork becomes a manual job.

### B: move to icons_launcher

`icons_launcher` 3.1.0, published 22 March 2026. It was tried on 2026-12-25 on a scratch copy of the icon files with a straight copy of our settings.

| Check | Result |
| --- | --- |
| `project.pbxproj` | Not touched |
| `cli_util` | Not a dependency |
| iOS light and dark 1024 icons | Pixel-identical to the committed ones |
| Android adaptive icon | Wrong: it drops the 16% inset, so the artwork is about 1.5 times larger |
| iOS tinted icon | Wrong: comes out in colour, as there is no desaturate option |
| `ic_launcher_background` | Written as `#FF001620` for `#001620` |
| Extra files | `ic_launcher-playstore.png` and `mipmap-*/ic_launcher_foreground.png`; the old `drawable-*/ic_launcher_foreground.png` are left unused |

It would need a padded foreground image and a grey tinted image. Its own upkeep has been checked no further than the release date above.

### C: by hand

Android Studio's Image Asset Studio and Xcode's asset catalogue. The iOS dark and tinted sets would then be ours to keep by hand.

### D: remove the generator and automation layer, treating icons as static repo assets

Drop `flutter_launcher_icons`, its wrapper, the bash hook enforcement, and the CI generation steps completely so the Android and iOS icons live in git as plain static assets rather than generated outputs.

- Removes `flutter_launcher_icons` and tests resolving `pubspec.yaml` without the `cli_util` override (ID-592).
- Removes `tool/launcher_icons.dart` (ID-374), `test/release/launcher_icons_test.dart`, the hook rule (ID-825), and icon steps across workflows and build scripts.
- Keeps an explicit escape hatch: if artwork changes become frequent later, introduce a small repo-local script (never touching `project.pbxproj`) or update via Xcode / Android Studio.
- Cost: requires reconciling the 40-PNG CI drift before deleting the generator so you don't freeze a stale or wrong set in git.

## Recommendation

Option D (closely related to Option A): it takes a third-party tool out of the build instead of swapping one generator for another, while accounting for the CI drift and leaving a clear path if artwork updates become frequent. Andrew chose option D on 2026-12-26 (ID-1148).

## Before any option

The committed icons differ from what 0.14.4 writes today: 40 PNGs, none pixel-identical, with the same `image` 4.14.0 as our lockfile. Composited on black, the largest channel difference in the eight worst files was 57 to 61 of 255, on the small dark icons. The cause has not been established. CI generates the icons before building, so released apps carry the fresh ones.

For A, regenerate with the wrapper and commit the output first, so that what ships doesn't change. For B, compare its output with those. For D, pull the icons from a known-good release or CI artifact, inspect the eight worst-diff files against the committed PNGs, and commit the intended light, dark, and tinted assets before removing the generator.

## Files that name the package or the tool

- `pubspec.yaml`, `pubspec.lock`, `THIRD-PARTY-NOTICES.md`
- `tool/launcher_icons.dart`, `test/release/launcher_icons_test.dart`
- `scripts/check-bash-rules.sh`, `test/unit/bash_rules_hook_test.dart`
- `scripts/build.sh`, `scripts/build.ps1`, `scripts/ios-tests-mac.sh`
- `.github/workflows/release.yml`, `quality_and_security.yml`, `weekly_updates.yml`, `target_api_reminder.yml`
- `BUILDING.md`, `CONTRIBUTING.md`, `.claude/CONTEXT.md` section 1

## Checks

- Full `flutter test` and `flutter analyze --fatal-infos`.
- Resolve `pubspec.yaml` without the `cli_util` override (`flutter pub get`) when removing `flutter_launcher_icons`.
- Verify `ios/Runner.xcodeproj/project.pbxproj` is unchanged (`git diff --stat ios/Runner.xcodeproj/project.pbxproj`).
- The iPhone tests and a signed Simulator build on the MacBook, since `ios/` changes (CONTEXT.md section 1, ID-1089).
- The icon looked at on an Android device and on an iPhone in light, dark and tinted.
- Audit `THIRD-PARTY-NOTICES.md` / license retention notes for any static assets left behind.

## Measured on 2026-12-26

Generated afresh in a copy of the committed tree (Windows, the locked packages), against the 80 committed PNGs: 40 differ. iOS dark and tinted, 15 of 16 each (worst mean difference 2.8 of 255, largest single pixel 62); iOS light, 4 (largest 1); Android adaptive foreground, 5 (transparency identical, edge colours differ); one Android mipmap (largest 2). The differences are slight. Their cause is not established.

**Compared with the released build 631** (its `.aab`, from the release run's artifact): all 5 freshly generated `ic_launcher.png` and all 5 foregrounds are in it pixel for pixel, against 4 and 0 of the committed ones. The five `launcher_icon.png` are in it in neither form, so the build does not keep them. iOS was not compared (its icons are compiled), so that it matches too is inferred.

The fresh set is kept, untracked, in `.claude/testing/notes/2026-12-26_launcher-icons/`. The step before removing the generator is to copy it in and commit it.

`scripts/build.ps1` and `scripts/build.sh` call the wrapper and need that line taken out, as do `scripts/ios-tests-mac.sh` and the workflows.
