# Plan: the iPhone tests leave a signed app on the Simulator (ID-1314)

Where it stands is ID-1314's own lines in BACKLOG.md or CHANGELOG.md, not here.

## Root cause

`scripts/ios-tests-mac.sh` builds the app signed, installs it on the Simulator and launches it, and then runs the iPhone tests. `scripts/ios-sim-tests.sh` builds those with `CODE_SIGNING_ALLOWED=NO`, and running them installs that build over the signed one. Nothing looks at what is on the Simulator at the end.

Seen on 2026-12-29: the app there was installed at 13:14, when the tests ran, and had no `application-identifier` entitlement in it, which the Keychain goes by. GENERATE answered -34018, "A required entitlement is not present". With a signed build installed by hand, four entitlement lines were read back, and Andrew's key was made and logged in to the router at 14:17.

## Where else

- Andrew's answer: yes, search the emulator's install script and the release workflow (2026-12-29).

Neither has it:

- `scripts/emulator-app.sh` builds once and installs what it built, last of all.
- `.github/workflows/release.yml` exports the signed `.ipa` and then reads its identifier, team and certificate back from that file before Apple is sent it. Nothing builds over it.

## How I would build it

1. In `scripts/ios-tests-mac.sh`, the signed build, its install and its launch move to after the tests.
2. The app installed on the Simulator is then read back for its `application-identifier` entitlement. Without it the script fails, so `IOS-SIMULATOR-PASSED` is never printed for an unsigned app.
3. The app is left open, since it is there for Andrew to try.
4. A test of the script's order and of the failure, with stand-ins for `flutter` and `xcrun`. The failure is first seen on today's script.
5. One run on the MacBook, with the entitlement read afterwards from this PC.

## Log

- 2026-12-29: plan written, and the search made.
- 2026-12-29: built. Two of the three tests failed with the old order. The first version of the check looked for `keychain-access-groups`, which a signed Simulator build doesn't have, and would have failed a good app: reading the real one showed it. A whole run on the MacBook then left the signed app there, installed at 14:37 and open.
