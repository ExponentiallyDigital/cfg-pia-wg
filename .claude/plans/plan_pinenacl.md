# Plan: pinenacl 0.7.0 (ID-1299)

Where it stands is ID-1299's own lines in BACKLOG.md or CHANGELOG.md, not here.

## What it is used for

`lib/widget_key.dart` makes the home screen widget's login key with it, and works out the public half from the saved half at each refresh. `dartssh2` signs with it too. So a fault would show as a widget that can't log in, on a new key or on one made before the update.

## What was read on 2026-12-29

- pub.dev has 0.6.0 (2024-05-22) and 0.7.0 (2026-12-19). `dartssh2` 4.5.1 allows `>=0.6.0 <0.8.0`.
- `pubspec.yaml` says `^0.6.0`, which stops below 0.7.0. The weekly pull request 127 lists it as held back.
- The tests in `test/unit/widget_key_test.dart` check the package against itself: the expected public key comes from the same package. They would pass if both halves changed together.

## Steps

1. **First, on 0.6.0, a test with a published answer:** the first Ed25519 test key of RFC 8032 (section 7.1), whose private and public halves are both printed there. It passes on 0.6.0, and shows that a key saved by an older build still gives the same public half.
2. `pubspec.yaml` to `^0.7.0`, then `flutter pub get`. The lock file is read to see that only this package moved.
3. `dart run tool/third_party_notices.dart`, since the version is listed there.
4. The widget key, widget refresh and SSH tests, and the whole project's analysis.
5. The iPhone tests, once, before the commit. A package update needs them (ID-1251), so this item goes just before them.
6. On real devices, with the build that has everything else in it, so the app is installed once:

| Who | Does | Passes if |
| --- | --- | --- |
| Claude | installs the build on the Android emulator, which logs the app out, and a signed one on the iPhone Simulator | |
| Andrew | logs in on each, adds the widget, taps GENERATE | the widget fills in (WGT-2) |
| Claude, with Andrew's yes for the router (given 2026-12-29) | reads the router's log for each key's login | one accepted login for each new key |

An emulator and a Simulator use the same Dart code as a phone, so they show the key and the login. They don't show the phone's own background refresh, which this package has no part in.

If 0.7.0 fails any of these, `pubspec.yaml` goes back to `^0.6.0` and the item records why. 0.6.0 had no known vulnerability on 2026-12-29.

## Log

- 2026-12-29: plan written. Nothing is built.
- 2026-12-29: steps 1 to 4 done. Only pinenacl moved in the lock file, the published key passed on both versions, and `live/network_live_test.dart` logged in to the real router with 0.7.0 signing.
- 2026-12-29: on the Android emulator Andrew tapped GENERATE at 14:00. The router's log has the key installed at 14:00:23 and two logins with it from this PC in the next two seconds. The iPhone Simulator refused (-34018): `scripts/ios-tests-mac.sh` installs the signed app and then runs the tests, whose unsigned build replaces it. A signed one was put there by hand, with its entitlements read back.
