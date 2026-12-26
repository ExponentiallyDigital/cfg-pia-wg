# Plan: watchdog troubleshooting in the README (ID-883)

Where it stands is ID-883's `Now:` line in BACKLOG.md, not here.

## Read on 2026-12-26

- The email's WHAT TO DO has five steps, the same in every alert (`emailWhatToDo`, `lib/watchdog_email_layout.dart`): check the PIA login, read the watchdog log, wait after a 403, read the router log, check the PIA account.
- The script has 23 distinct reasons for stopping a rebuild (`abort` in `lib/router_watchdog.dart`, the `mailFail*` strings): no description, no `jq`, no user, certificate, login refused, down, slow, unreached, empty or odd, server list unread or forged, region, no ping, register, `addKey`, not up, no handshake.

## Decided by Andrew, 2026-12-26: group by reason

A reader usually has one of the 23 reasons, which the email already states, so the sub-headings are by group of reason: login, PIA unreachable, server list and certificate, the router itself, and tunnel not up. The five steps link into them.

## To do

1. Write the English section from the script's real messages, then the other three languages, each translation read back.
2. Each step links to its anchor in the email language's README. The links add to every script, so the 7,940-byte test for the damaged-script report is run first.
