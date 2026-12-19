# Plan: logs, keys and a lost phone (ID-937 to ID-940)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. These are findings F-29, F-06, F-07 and F-08 of the security review of December 2026, all Low. They are the phone's side, and none needs a script update on the router.

## ID-937: ROUTER LOG's COPY (F-29)

### Why

People copy a log to ask for help with it, usually in public. APP LOG has been filtered since ID-323. ROUTER LOG's COPY hands over the router's whole log as it stands, and the firmware writes more into it than you'd think. With ASUS's dynamic DNS switched on, its update request was in the log on 2026-12-19: the router's public name, its address and its MAC address, and an authorisation header. The header wasn't decoded or tried, so whether it would let someone else move the name is inferred. The app's own lines name devices.

### Design

1. A function `scrubRouterLog(text)`, used by COPY only. The screen keeps showing the log as it is, since the person reading it there owns the router.
2. It takes out:
   - the value of any `Authorization:` header, and of `key=`, `token=`, `pass...=` pairs;
   - MAC addresses, replaced by `<mac-1>`, `<mac-2>`, the same address always the same label, so a log can still be followed;
   - public IP addresses and the router's dynamic DNS name, replaced in the same way;
   - email addresses.
3. LAN addresses and PIA server names stay. They're what makes a log useful, and they point at nobody.
4. After COPY the app says `Copied. Passwords, MAC addresses and public addresses were taken out (14).` It counts what was replaced, and says none when there were none.

Andrew's decision: whether device names go too. Recommended: yes, as `<device-1>`, from the list DEVICES already has.

### Test

A log made up for the test, with one invented example of each, through the real COPY button; none may reach the clipboard, and the line count has to be unchanged. It fails on the code as it is. README 5.7 gains a sentence on what COPY takes out, and that a screenshot isn't filtered.

## ID-938: a quote mark in a password (F-06)

`redactCommand` finds a quoted value as everything up to the next `'`. The app writes a `'` inside a password the shell's way, as `'\''`, so the match ends early and the rest is logged. `scrubSecrets` is the second net and looks for the password as typed, which isn't the form that's there. It takes such a password, and a command that fails, for anything to be logged at all.

1. In both patterns, match a quoted value as `'(?:[^']|'\\'')*'`.
2. `scrubSecrets` also looks for each secret as the shell quoting function writes it. Use that function, so the two can't drift apart.
3. Check the double-quoted form the same way, for `\"`.

Tests: a password with a quote at the start, in the middle and at the end, and one that is nothing else but quotes and letters, in the `nvram set` form and the `-pass` form. Assert that no piece of three letters or more from it is left.

## ID-939: FORGET ROUTER IP and the SSH key (F-07)

`RouterHostKeys.forgetAll` swallows any error and returns nothing, and `forgetRouterIp` then logs that the address and the key were deleted, having read back only the address. If the key stays, the next login to a reset router is refused, so nothing is exposed. The message is still wrong, and it leaves the user stuck on a screen that says it worked.

1. `forgetAll` returns whether the file is gone, read with `exists()` after the delete.
2. The message has three forms: both gone, the address left, the key left. The last says what to do: try again, or clear the app's storage.

Test: a key store whose file can't be deleted.

## ID-940: a lost phone (F-08)

### Why

The widget's key lives on the phone and lets it read the router's device list: names, addresses and which tunnel each uses. It can't read a password or change anything, and the phone has to be on the home network. What does someone do when the phone is gone? There is an answer, and no document gives it: SETTINGS, HOME SCREEN WIDGET KEY, REMOVE, on any phone with the app, takes every widget key off the router.

### Design

1. README 5.13 and SECURITY.md section 8 gain a short "If you lose a phone" passage: REMOVE, then GENERATE again on the phones you still have, then change the router's password if it was saved on the phone.
2. Each key's comment gains the kind of device and the date, `cfg-pia-wg-widget android 2026-12-19`. Not the device's name, which the router's web interface would then show to anyone who opens that page.
3. Everything that recognises a widget key matches the start of the comment, so old keys are still found.

Known: ID-398 gave every key the same comment on purpose, since the key itself tells one from another, and ID-467 shortened the line. Keep the line as short as this allows, and check it against the limit that ID-407 ran into.

Test: an old and a new key together; GENERATE replaces only this phone's, and REMOVE takes both.

## Not covered

- Removing one phone's key and leaving the others. Known: ID-407's note says the router can't tell a leftover key from one in use. The new comment makes it possible; it hasn't been asked for.

## Log

- 2026-12-19: plan written. Nothing built.
- 2026-12-19: built, all four, each test seen to fail with the old behaviour put back. Differences from the design above:
  - ID-937: the names are read from the router when COPY is tapped, not when the log is loaded, so REFRESH costs nothing more. If the router can't be asked, the log is copied without that step and the message says so. The name a device gave in its DHCP lease line goes too, since it needn't be the one DEVICES shows. The session's own secrets are taken out as well, by the list `scrubSecrets` uses. Text selected by hand is not filtered, and README says that beside the screenshot.
  - ID-938: the six passwords tried include one that is mostly quote marks and one with a backslash.
  - ID-939: the message has a fourth form, neither gone.
  - ID-940: a key that moves from the long form keeps the plain comment, because the day it was made isn't known. An app older than build 617 finds a widget key only by a bare comment at the line's end, so its REMOVE leaves the new keys.
