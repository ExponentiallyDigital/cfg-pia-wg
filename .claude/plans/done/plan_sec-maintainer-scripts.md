# Plan: three scripts outside the app (ID-943 to ID-945)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. These are findings F-09, F-21 and F-22 of the security review of December 2026, all Low. None of them is in the app. They're last because only someone running a script by hand is affected.

## ID-943: `scripts/get-bins.sh` (F-09)

The app installs `jq` and `mailsend-go` at fixed versions and refuses a file whose SHA-256 is wrong. README 4.1.4 sends anyone whose router has no published build to this script, which fetches whatever is newest, prints one checksum for the reader to compare, and prints none for `jq`.

So does it help the people README sends to it? No. The script handles `aarch64` and `armv7l` and refuses everything else, and the app's own list (`kSupportedArches` in `lib/binary_installer.dart`) is the same two. Anyone the app turns away, the script turns away too.

- **Remove it.** This is the recommended outcome, and the smaller one. It means the script, README 4.1.4's sentence, and the mentions in `lib/binary_installer.dart`, `lib/router_watchdog.dart` and the two tests that name it (`binary_installer_test.dart`, `curllst_test.dart`). README then says plainly that the watchdog needs one of those two.
- **Or keep it** for someone who'd rather not let the app install anything, which is Andrew's call. Then give it the app's versions, addresses and SHA-256 values. Download to a temporary file, compare, and only then move it into place. A mismatch stops with a message and leaves the installed helper alone. A test compares its values with the app's, so the weekly helpers job can't move one without the other.

Whichever it is, correct the comment in `lib/binary_installer.dart` that says stock's `wget` hardly checks certificates. Measured on stock 3.0.0.4.388 on 2026-12-19, `/usr/sbin/wget` refused a self-signed, an expired and a wrong-name certificate, and fetched the control. The checksum is still what matters.

Test, if it's kept: a changed download of each helper is refused, and what was installed is unchanged, byte for byte.

## ID-944: `scripts/capture-baseline.sh` (F-21)

It saves the router's whole settings to `/jffs/baseline`, so that a later run can show what changed. Those settings hold the PIA and mail passwords and every WireGuard private key. They then sit on the router's flash until someone deletes them, and `clearall.sh` doesn't.

1. For any setting whose name marks it as a secret (`pass`, `passwd`, `priv`, `psk`, `key`, `token`, `user`, `auth`), store `sha256:` and the first 12 characters of the hash of the value. A change still shows. Salt it with a random value made at the first snapshot and kept beside it, because a short password could be guessed from a bare hash.
2. Some lists hold secrets inside an ordinary-looking setting, `vpnc_clientlist` for one, which can carry a user name and password. Go through the settings by value on the test router once, to find the rest.
3. The folder is `700` and the files `600`.
4. `clearall.sh` removes `/jffs/baseline`, and the script's last line says where the files are and how to remove them.

Andrew's router commands have no `sha256sum`; `openssl dgst -sha256` is there.

## ID-945: `scripts/webui-presence.ps1` (F-22)

It logs in to the router's web page with certificate checks switched off, because the router signs its own. Anything on the network that answered at that address would be handed the login.

1. Add a `-Thumbprint` parameter, the SHA-256 of the router's certificate. Without it, the script prints what it was offered, says how to read the same value from the browser's padlock, and stops before the login.
2. With it, open a TLS connection, compare, and go on only if it matches. Compare for the connection that carries the login, not only for one made beforehand.
3. Put nothing in the script or its help that came from a real router.

PowerShell 7's `Invoke-WebRequest` has no callback for this, so use .NET's `HttpClient` with a `ServerCertificateCustomValidationCallback` for both requests.

Test by hand: a wrong value stops before the login, and the router's own log shows no attempt; the right one reads the list.

## Not covered

- The other scripts in `scripts/` that log in to the router over SSH. Known: a search of `scripts/` on 2026-12-19 found none that switches off SSH's own host key check.

## Log

- 2026-12-19: plan written. Nothing built.
