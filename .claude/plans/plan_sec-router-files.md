# Plan: the app's files and lookups on the router (ID-925 to ID-928)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. These are findings F-19, F-18, F-05 and F-20 of the security review of December 2026, all Low. All four change the watchdog script, so they go out as one script update; the app replaces deployed scripts itself at the first connection (`checkRouterScripts`).

## ID-925: only root can change the app's files (F-19)

### Why

Root runs the watchdog from cron every few minutes. Read on stock on 2026-12-19:

- `/jffs/cfg-pia-wg` is `drwxrwxrwx`, and the watchdog scripts in it are `-rwxrwxrwx`.
- `/jffs` above it is `drwxr-xr-x`, so nothing but root can swap the folder itself.
- Two services that read network traffic run as `nobody`.

So a flaw in one of those services could become root by replacing a file. Inferred from the modes, not tried: the router has no `su` to try it with.

The cause is a umask of `0000` in the router's SSH sessions. `_writeFile` asks for `+x`, and under that umask `+x` gives `777`.

### Design

| What | Mode |
| --- | --- |
| `/jffs/cfg-pia-wg` | `755` |
| watchdog scripts, `guard.sh`, Merlin's guard, `widget-read.sh`, the helpers | `700` |
| the CA, the server list, `dns-backup`, `dns-carrier` | `600` |
| the boot file the app replaces | `755` |

1. `writeRouterFile` takes a number, never `+x`, and reads the mode back with the size it already checks.
2. `umask 077` at the top of every script the app deploys, after the part that checks the script is whole (ID-484).
3. At the first connection, alongside `checkRouterScripts`, put right the folder and any file whose mode is wrong, and say how many. Only for an unlocked app, as that check is.

### What it doesn't close

The fix narrows this; it doesn't end it. The firmware leaves `/tmp` and the USB stick's startup folder open to every process, and root runs things from there. The app can set the mode of its own file in that folder, and the folder is the firmware's. Say so in SECURITY.md's section on the router when this is built, as a limit.

### Log lines

- App log: `Permissions put right on <n> of the app's files on the router.` Nothing when there is nothing to do.
- Router log: the same.

### Check

`FILES-modes` in `check-claims.sh` lists the folder and fails on anything that a process other than root could write. To see it fail, put `777` back on one file and on the folder in turn.

## ID-926: the token stays off the command line (F-18)

The PIA login has gone to `curl` on its input since build 487. The token that follows it, in the `addKey` request, is still an argument (`--data-urlencode "pt=$TOKEN"`). ASUS's `curl` writes its command line to a file on flash, which the script empties afterwards. For that moment the token is on flash and in the process list.

1. Send `pt` and `pubkey` through `-K -` with a here-document, as the login is. Here-documents only, because `printf` and `echo` are programs on stock, and their arguments would show the same way.
2. `data-urlencode = "pt=..."` is the config file's form of the same option. Escape it with the script's own `cfgesc`.
3. The token's file in `/tmp` is covered by the `umask` above.

Check: widen `SECRET-curllst` to look for the token in the record and in `ps` while a real rebuild runs. Each run registers one key with PIA, so use the rebuild that `full` mode already does.

Not known yet: that stock's `curl` and Merlin's both take `data-urlencode` with `-G` from a config. Measure both before changing the script.

## ID-927: PIA's CA is pinned (F-05)

### Why

Registering a key is trusted because the server's certificate is signed by PIA's CA. The app and the watchdog download that CA from GitHub and check only that it is a certificate. Someone would need a wrongly issued certificate for GitHub and a place in the path to abuse it, and they'd gain a short-lived token and a tunnel ending at their server.

### Design

1. Carry the certificate in the app, as `kPiaServerListKeyPem` is carried for the server list. The phone uses it directly and downloads nothing.
2. The watchdog's deploy writes it to the router. At each rebuild the script compares the SHA-256 fingerprint with the one built into it. A different file is replaced with the app's copy, and if that can't be done the rebuild stops with a plain reason.
3. The router then needs no download of the CA, and one lookup and one request leave the rebuild.

The fingerprint seen on 2026-12-19, without its separators, is `1FD25658456EAB3041FBA77CCD398AB8124EDCC1B8B2FC1D55FDF6B1BBFC9D70`. The certificate is valid to 12 April 2034. **Compare it with a second source before pinning it**: PIA's desktop client carries the same CA in its public source.

What if PIA changes its CA? Every rebuild would stop until the app is updated, which is the cost of pinning. Add it to the daily check that already watches PIA's server list key (`pia_key_check.yml`, ID-409), so Andrew hears before the users do.

### Log lines

- App log: `PIA's CA certificate on the router was not the one the app carries, and has been replaced.`
- Router log: the same, and in the watchdog's log.

Check: `CA-pin` puts a self-made CA in the file's place and runs the script's own check. It has to be seen to pass the wrong CA with the comparison taken out.

## ID-928: an unencrypted lookup says so (F-20)

`lookup()` logs when it falls back to ordinary DNS. Three others in the script don't: `exit_info`, `router_can_look_up` (through `no_answer_why`) and the email's failure note.

1. One helper, `plain_lookup <name> <why>`, makes the request and writes `Looked up <name> in ordinary DNS: <why>`. All three use it.
2. With no encrypted resolver chosen the script already says once that lookups aren't encrypted. Don't repeat it for every name.
3. `exit_info` only dresses up an email. If the encrypted lookup fails, skip it: an exit address isn't worth a lookup in the clear.

The email's failure note is different. It asks in the clear on purpose, to find out whether ordinary DNS works. It keeps the lookup and gains the line.

Check: each of the three under the test harness with the encrypted resolver pointed at nothing, expecting its line, and seen to fail on the script as it is.

## Not covered

- Encrypting what the router stores about PIA and the mail account. Known: SECURITY.md section 6 states that NVRAM isn't encrypted, and the review accepted it.

## Log

- 2026-12-19: plan written. The modes above `/jffs/cfg-pia-wg` were read the same day. Nothing built.
- 2026-12-19: ID-925 to ID-928 built, deployed to the stock test router and checked there with the old scripts first. Differences from the design above:
  - The boot file is 700, not 755: the firmware runs it as root, and nothing else needs to read it.
  - The watchdog script writes the CA's two log lines itself, to the router's log and its own, because it is the one that replaces the copy. The whole file's SHA-256 is compared, not the certificate's fingerprint, so a file holding PIA's certificate and another one is refused too (`CA-pin-two`).
  - The certificate comes with the scripts, so nothing downloads it. `pia_key_check.yml` compares it with PIA's published copy every day.
  - `/tmp` and the startup folder on the USB disk stay as the firmware makes them, and SECURITY.md section 6 says so.
