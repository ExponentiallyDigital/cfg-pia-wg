# Plan: the live tests log in with the SSH key (ID-1282)

Where it stands is ID-1282's own lines in BACKLOG.md or CHANGELOG.md, not here.

## Why

The live tests in `live/` check the app's own code against the real router. They take only a password, which Andrew has to type into `CFG_LIVE_PASS` for each session, so Claude can't start one. Claude already reaches the router with an SSH key through `scripts/router.sh`. With the same key, a live test can be started and watched without Andrew at the keyboard.

## What is there now

Read on 2026-12-29:

| Live test | Logs in | Also needs |
| --- | --- | --- |
| `live/abstraction_live_test.dart` | once | the PIA login, only for the part that creates and deletes a throwaway VPN |
| `live/app_live_test.dart` | once | the emulator, with the app already logged in to the router by Andrew |
| `live/day_of_runs_live_test.dart` | twice, once in each version | nothing |
| `live/devices_live_test.dart` | once | the addresses of a tablet and a desktop |
| `live/network_live_test.dart` | once | nothing |
| `live/scripts_live_test.dart` | once | nothing |
| `live/slots_live_test.dart` | once | the VPN to use, which must be up |

- All eight logins call `openSshClient(router, user, pass, hostKeys: keys)`. The password is used for nothing else.
- Each test names the settings it needs in its own list, and skips itself when `CFG_LIVE_PASS` isn't set.
- The app already logs in with a key, for the home screen widget: `openWidgetSshClient` in `lib/widget_refresh.dart`. It takes the key as text, offers no password, and refuses a router whose identity (its host key) isn't already recorded.
- The key is in WSL and has no passphrase. The login name and address are in `.claude/testing/router-login`, which git ignores.
- WSL already has the router's identity on record, as an ED25519 fingerprint.

## How I would build it

No change to the app. Everything is in `live/`, with its tests in `test/unit/`.

1. **One login for all of them, in a new file, `live/live_login.dart`.** It decides how to log in, and all eight calls use it instead of `openSshClient`:
   - `CFG_LIVE_PASS` set: the password, through `openSshClient`, exactly as the app does.
   - Not set: the key, through `openWidgetSshClient`.
2. **The name and address** come from `CFG_LIVE_ROUTER` and `CFG_LIVE_USER` when they are set, and otherwise from `.claude/testing/router-login`. Then nothing has to be typed.
3. **The key is read into memory and never written to a file.** On the PC that is `wsl.exe -e cat` on the key's path, and on the MacBook the file itself. The path is `ROUTER_KEY` in the login file, or the usual one, as in `scripts/router.sh`.
4. **The router's identity is checked, not taken on trust.** The fingerprint is read from WSL's own record with `ssh-keygen -lF` and put in the live tests' store before the first login. If there is none, the test stops and says so.
5. **A refused login is tried once.** The router drops SSH from this PC for a while after a wrong name. So a refusal is written to the same `router-login.refused` file that `scripts/router.sh` uses, and neither tries again until the login file is changed.
6. **Each test's list of needed settings loses the name, address and password.** `LiveConfig` in `live/live_plan.dart` changes the same way. A test skips only when neither way of logging in is there, and says which is missing.
7. **Documents:** the instructions at the top of each live test and in TESTING.md (DEV, NET, ABT, GRD and LOG) say the key is the usual way and the password the other.

### Rejected

- **A key option on `openSshClient`.** It is what every screen of the app uses, and the app would gain a way to log in that only a test needs.
- **Running the tests' commands through `scripts/router.sh`.** The live tests are there to exercise the app's own SSH code, and this would go round it.
- **Copying the key to Windows.** It would be a second copy of a key that opens the router.

## What stays as it is

- **Andrew's yes is still needed for each piece of router work.** The key removes the typing, not the asking.
- **A test still changes nothing unless `CFG_LIVE_GO=1` is set.**
- `live/app_live_test.dart` still needs Andrew to log the app in on the emulator first, and the PIA part of `live/abstraction_live_test.dart` still needs the PIA login, which Andrew sets. So those two are not fully unattended. The other five are.

## How it is shown to work

Without the router, in `test/unit/live_login_test.dart`:

- the password wins when it is set, the key is used when it isn't, and with neither the test skips and names what is missing
- no recorded fingerprint stops before a connection is made, and so does a `.refused` note newer than the login file
- a planted password and a planted key appear nowhere in what the login code prints or throws, including when the key can't be read. The check is first seen to fail with one printed on purpose
- no file in `live/` calls `openSshClient` itself except `live_login.dart`

On the router, with Andrew's yes:

1. `live/network_live_test.dart` with the key and no password. It changes no settings: it adds a routing rule for its lookups, takes it off again and checks that it has gone.
2. The other six with the key, without `CFG_LIVE_GO`, so each logs in, checks the start state and prints its plan. That is enough to show the login, which is all this changes. The one login it leaves out is the active version of `live/day_of_runs_live_test.dart`, which runs only with `CFG_LIVE_GO=1` because it rebuilds VPNs and restarts the firewall. It uses the same login code, and is seen the next time Andrew agrees to that run.
3. A wrong fingerprint planted in the store: the login is refused.
4. `live/network_live_test.dart` once with the password. Andrew types it, since Claude doesn't enter passwords.
5. The logs of all these runs are searched for the first line of the key. Andrew searches the log of run 4 for the password.

## The router's host key

The app's SSH library asks for ED25519 first (`ssh_algorithm.dart` in dartssh2 4.5.1), and WSL's record of the router is ED25519. SSH uses the first type the client asks for that the server has, so the two fingerprints will be of the same key. If the router ever stops offering ED25519, the login is refused as a changed key, which is the safe way to fail.

## Log

- 2026-12-29: plan written from the code. Nothing is built.
- 2026-12-29: checked again. The eight logins are as listed. `openWidgetSshClient` was run against Merlin's SSH server on the PC and logged in with a key, and refused a wrong fingerprint (ID-1036). The question about the host key's type is answered above.
- 2026-12-29: built. All seven live tests logged in with the key, none with `CFG_LIVE_GO`. `devices_live_test.dart` then stopped at its start state, since devices are pinned, a tunnel is the default and e2e.sh is not on the router. A wrong identity planted for the real router was refused. The key was in none of the 13 logs searched. A refused password is not noted in `router-login.refused`, only a refused key, so a mistyped password can't stop `scripts/router.sh`. Left: the run with the password.
- 2026-12-29: Andrew ran `live/network_live_test.dart` with the password. Every check passed, and the password was in neither its output nor its log.
