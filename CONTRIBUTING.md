# Contributing to cfg-pia-wg

Want to fix something, or add to it? Good. This page says how a change gets in, and what it has to pass on the way.

- [1. Before you start](#1-before-you-start)
- [2. Setting up](#2-setting-up)
- [3. Making a change](#3-making-a-change)
- [4. What a change has to pass](#4-what-a-change-has-to-pass)
- [5. Dependencies and workflows](#5-dependencies-and-workflows)
- [6. Changes that touch secrets or the router](#6-changes-that-touch-secrets-or-the-router)
- [7. Opening the pull request](#7-opening-the-pull-request)
- [8. Bugs and feature requests](#8-bugs-and-feature-requests)
- [9. Conduct and licence](#9-conduct-and-licence)

---

## 1. Before you start

cfg-pia-wg is a Flutter app for Android and iOS. It makes Private Internet Access (PIA) WireGuard configurations and, over SSH, manages them on ASUS routers running stock or Asuswrt-Merlin firmware.

For anything larger than a small fix, please [open an issue](https://github.com/ExponentiallyDigital/cfg-pia-wg/issues) first, so we can agree what success looks like before you spend an evening on it. [ARCHITECTURE.md](ARCHITECTURE.md) explains how the app and the router scripts fit together, and what has been measured on real hardware.

Found a security problem? Please don't open a public issue. [SECURITY.md](SECURITY.md) says how to report it privately.

## 2. Setting up

You need:

- the Flutter version pinned as `flutter:` under `environment` in [pubspec.yaml](pubspec.yaml);
- JDK 25, and Android Studio with the Android SDK command-line tools; and
- for iOS only, a Mac with Xcode.

[BUILDING.md](BUILDING.md) has each step, and how to check them. Then:

```bash
flutter pub get --enforce-lockfile
dart run tool/launcher_icons.dart
```

Use that wrapper for the icons, never `flutter_launcher_icons` directly, which damages the Xcode project.

## 3. Making a change

Fork the repository and branch from `main`:

```bash
git checkout -b fix/<short-description>
```

A name starting `feature/` or `fix/` runs the checks on your fork each time you push.

Code style is `package:flutter_lints`, with lines up to 130 characters. Format new files if you like, but don't run `dart format` over a file that already exists: it relays the whole file, and the real change is lost in the noise. Markdown isn't line-wrapped.

## 4. What a change has to pass

```bash
flutter analyze --fatal-infos
flutter test
```

- **Tests come with the change.** New behaviour and fixes both need them, including the error paths. A pull request without tests won't be merged.
- **Coverage stays at or above 80%.** `flutter test --coverage` writes the figures.
- **A few limits are tests:** cognitive complexity of 15 or less, at most 7 parameters, no string literal used three or more times in a file, and no duplicated block of ten lines or more.
- **The router is faked in tests.** Never connect a test to a real router or the network.

The pull request then runs SonarCloud, CodeQL, OSV-Scanner, mobsfscan, zizmor and real builds. SECURITY.md lists what each covers.

## 5. Dependencies and workflows

Versions are pinned, and builds fail if a lockfile is out of date. After changing a Dart package, commit `pubspec.lock`. After changing Android dependencies, rewrite the Gradle lockfiles and commit them:

```bash
./android/gradlew -p android :dependencies :app:dependencies --write-locks
```

Either way, regenerate the notices with `dart run tool/third_party_notices.dart`.

Every GitHub Action is pinned to a full commit SHA. `scripts/pin-actions-latest.sh` (or `.ps1` on Windows) does the pinning and checks each one.

## 6. Changes that touch secrets or the router

The app handles PIA credentials, router logins and WireGuard private keys, so changes to sign-in, cryptography, memory handling or anything written to the router get a closer look.

A change to a protection (the kill switch, the watchdog, certificate or signature checks) is only done when a check that breaks the protected path has been seen to fail. If you can't test on a router, say so in the pull request and we'll work it out. Please don't put real IP addresses, MAC addresses, host names or credentials in code, tests or logs you attach.

## 7. Opening the pull request

Push your branch and open a pull request against `main`. Say:

- what was wrong or missing, and what is now true;
- how you tested it, on which phone and firmware if it matters; and
- what you didn't test.

Screenshots help for anything on screen. A short subject line that says what changed is all a commit needs. Each change is recorded in [CHANGELOG.md](CHANGELOG.md) the way [CHANGE-PROCESS.md](CHANGE-PROCESS.md) describes; I'll add the entry if you'd rather not.

## 8. Bugs and feature requests

Use [GitHub issues](https://github.com/ExponentiallyDigital/cfg-pia-wg/issues). For a bug, include the steps to reproduce it, your phone and its OS version, the router model and firmware (stock or Merlin, with the version), and the log. The app's COPY BUILD INFO button and the COPY button on either log give you text that's safe to paste, though do read it first.

## 9. Conduct and licence

The [code of conduct](CODE_OF_CONDUCT.md) applies. By contributing, you agree your work is licensed under the GNU GPL, version 3 or later, the same as the rest of the project.
