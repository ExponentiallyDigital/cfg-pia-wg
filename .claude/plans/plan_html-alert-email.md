# Plan: the HTML alert email (ID-884 onward)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. This file holds what Andrew and Claude agreed on 2026-12-18, the design, what is not known yet, the order of the build and a dated log. The mock-up the decisions were made on is not in the repository, because it was drawn from a real router's email and so carries a real router's name and address; the design below is the record.

## Why

Alert emails reach one person, often hours after the event, on a phone. Today they are plain text, built in two places that must say the same thing: `lib/watchdog_email_layout.dart` (the test email, in Dart) and the shell script in `lib/router_watchdog.dart` (`send_alert`), with a test that asserts the script reproduces the Dart constants. Andrew asked on 2026-12-18 for an HTML email in the app's own dark look, since every alert now goes through Gmail.

## Decisions (Andrew's, 2026-12-18)

Look and feel:

- A dark card matching the app: background `kBg` #12141A, tiles `kField` #1E2128, borders `kBorder` #2E3240, text `kText` #E8EAF0, muted `kMuted` #8892A4, teal `kHighlight` #00D4AA for headings and links, red `kError` #FF5C5C, amber `kWarn` #EF9F27. Sans-serif text, monospace for values (server names, addresses, times, the log).
- A status banner: teal "SUCCESS - TUNNEL REBUILT", amber for RECOVERED, red "FAILED - TUNNEL NOT REBUILT". The slot label in its slot colour (wgc5 lime #BBDC17, wgc4 #FE7CE8, wgc3 #AC88FD, wgc2 #80B3FD, wgc1 #19D7F9).
- Two headline tiles under the banner. SUCCESS: "Tunnel was down for" and "Reconnected to". FAILED: "Tunnel has been down for" and "Attempt". Under each figure, bullets (a `ul`), the colour `kMuted`:
  - Down-for tile: "last seen good <date time zone>" as one bullet, then "tunnel was up for 3d 4h".
  - Reconnected tile (SUCCESS only): "8 ms ping through the tunnel" first, then the server address and port in monospace, then "was <previous server>", then "traffic now exits from <exit IP>, <place>".
  - Attempt tile (FAILED): "since the last success".
- Sections, in this order: WHAT HAPPENED, the default-connection note (amber bar) when it applies, SERVER LIST note when it falls back, CHECKS AFTER THE REBUILD (SUCCESS and RECOVERED only), WHAT TO DO (FAILED only), TIMELINE, ROUTER, HISTORY, ROUTER LOG (FAILED only). Headings in teal, spaced bold 12 pt.
- A hidden preheader (the line an inbox shows beside the subject), for example "Down 5m 06s, rebuilt on Server-11518-2a (8 ms). Nothing for you to do."
- Underlined teal text links wherever text is tappable. Buttons have a filled background and white text.
- No images, no tracking pixel, no script. HTML only, with no plain-text part (changed 2026-12-18, ID-885): Gmail showed the two-part message broken, see the log. The rare fault email, "This watchdog could not do its job", stays plain text.

FAILED email only:

- A LIKELY CAUSE block inside the banner, under "could NOT be rebuilt", shown only when the script can name the cause (an HTTP 503 from PIA, a 403, no internet). Wording for a 503: "PIA's login service isn't answering. This is at PIA's end and usually fixes itself. The watchdog retries automatically, you don't need to do anything."
- A "Next attempt" row in WHAT HAPPENED and a final entry in the TIMELINE, in amber `kWarn` with white text: "Next attempt at approximately 05:16:40, in 5 minutes". It uses the backoff ladder (`kBackoffLadder`), raised to the check interval when that is longer, and shows the clock time of the first cron tick after the attempt started plus the backoff.
- "Failed check" row, as today.

Wording changes agreed:

- "down 5m 06s in total" became, in the timeline's last entry: "VPN is now active and operating again on <server>. This VPN was down for 5m 06s".
- The history counters read "successful reconfigures" and "failed reconfigures".
- WHAT TO DO steps 1 and 2 name the full app path in the app's own colours: WATCHDOG and CREATE/EDIT in `kWatchdogColour` #699CFC, VIEW ROUTER WATCHDOG LOG in `kRouterLogColour` #FD932F, the slot label in its slot colour. No README links (they went to two sections that don't answer the steps).
- The ROUTER LOG block uses the app's own rules: errors (error, failed, connectivity lost, down or absent, never answered, no internet) red #FF5C5C, a successful rebuild teal, everything else lavender `kWatchdogText` #B69CFF, slot labels in their slot colour, on `kConfigBg` #0E1016.

Tail of the email, in this order:

1. A thin divider, then a little space.
2. Only when the app is licensed (Andrew's word; read in the licence bullet below as bought from a store): "Reviews are how other people find cfg-pia-wg. If it's kept your VPN up, **a quick 30-second review** really helps both the community and me. I read every review." and two buttons, REVIEW ON PLAY STORE (#01875F, white text) and REVIEW ON APP STORE (#0071E3, white text). Andrew confirmed the "30-second" and "I read every review" claims in his own wording.
3. Only when the app has not been bought from a store: "Please make a donation to keep this app free and available to the community." and two buttons, DONATE WITH PAYPAL and SUPPORT ON PATREON, with the links in README section 12. Whether this is the exact opposite of 2 is not known yet (see below).
4. "Thank you," then "cfg-pia-wg" in `kText`, "by" in `kMuted`, and "Exponentially Digital" as an underlined teal link to https://exponentiallydigital.com. The header carries the same link.
5. A footer, last: "You are receiving this email because alerts are enabled for <slot label> on this router. To turn them off, open WATCHDOG, CREATE/EDIT, then deselect "Enable email alerts"." (white for "Enable email alerts"), a blank line, then "Report a problem with cfg-pia-wg." where only "Report" is a teal underlined link to https://github.com/ExponentiallyDigital/cfg-pia-wg/issues/new and "cfg-pia-wg" is white.

New facts the email carries, each shown only when the script can read it and dropped otherwise, never guessed:

- The exit IP and its place, the previous server, how long the tunnel was up before the drop, the likely cause.
- CHECKS AFTER THE REBUILD (SUCCESS only; a RECOVERED email has no rebuild to check): handshake, ping, name lookups, each ticked or crossed from the script's own checks.
- A TIMELINE built from times the script already holds: last seen good, check began, first failure, "Connectivity lost; reconfiguring (attempt #N)", the attempt's outcome, and for FAILED the next attempt.
- A WAN outage entry (below).

The WAN outage state file (in scope, Andrew, 2026-12-18): today a WAN outage sends no email and logs "no Internet on WAN interface, exiting." (ID-064), because the router cannot send mail without internet and a WAN outage is not the tunnel's fault. A small file in /tmp, `watchdog_wan_down_<iface>`, records the first and last check that found no internet and how many. It is written when the WAN check fails, read by the next alert, shown as one timeline entry, and removed once the tunnel is healthy again or after a SUCCESS or RECOVERED alert. It is kept after a FAILED alert, because the next alert still belongs to the same outage. Accurate to one check interval.

Not in this build: deep links (ID-882), a README "Watchdog troubleshooting" section (ID-883), mute or snooze, digests, speed tests, device names, tracking.

## What stays the same

- The subject: `<user's prefix>: STATUS - wgcN:region`, STATUS one of SUCCESS, RECOVERED, FAILED. Deploy runs reuse SUCCESS and FAILED with their own opening lines ("Watchdog deployed and the tunnel is up." and "Watchdog deployed but the tunnel could NOT be brought up."); the test email from the WATCHDOG screen has no WHAT TO DO or ROUTER LOG, and the card says so.
- The mail path: BusyBox sendmail on Merlin with headers written by the script, mailsend-go on stock with headers built from flags. The missed-alert counter, the TLS checks, the Gmail EOF handling (ID-758), the private SMTP lookup.
- The first 7,940 bytes of the script (ID-484): nothing here goes before the self-check and fault email. Everything is in or after `send_alert`.

## Not known yet

- Answered 2026-12-18: it can't be relied on, so HTML only (see the log). Whether mailsend-go v1.0.15 can send a message with a plain-text part and an HTML part (a `multipart/alternative`). Its README (read 2026-12-18) lists `body -msg`, `-file` and `-mime-type` ("MIME type of the body content. Default is detected"), says `body` "can not repeat, if specified more than once, the last one will be used", and says nothing of raw MIME, multipart bodies or whether `-mime-type` is written into Content-Type verbatim. So one body cannot carry two parts through the flags, and `-mime-type 'multipart/alternative; boundary=...'` with a body file holding both parts is the thing to measure: it works only if the value goes into the header untouched and the body is not re-encoded. Do not hand mailsend-go a message with its own headers: it builds headers itself, and they would land inside the body. If the measurement fails, the fallbacks are HTML only on stock with `-mime-type text/html` (no text part), or BusyBox sendmail or `openssl s_client` on stock, which is a change to the mail path and Andrew's call.
- Answered 2026-12-18: the script avoids `date -d` (`tod_secs`, `next_tick`) and ran on the router with the right clock times. Whether BusyBox date can do the arithmetic for the "next attempt" clock time. Test on the router.
- Answered 2026-12-18: `Entitlement.boughtFromStore` (`purchasingAvailable && isUnlocked`, ABOUT's "licensed"), written at deploy as `wgcN_wd_store_bought`. Which states the licence flag needs. Read in `lib/entitlement.dart` on 2026-12-18: `isUnlocked` is `!purchasingAvailable || _held`, so a self-built copy with no store key (`purchasingAvailable` false) is unlocked without buying anything. "Licensed" therefore also covers a self-built copy, and "bought from a store" is `purchasingAvailable && isUnlocked`. A store build that has not bought the unlock cannot write to the router (inferred from the gating, not yet read screen by screen), so it never deploys a watchdog or sends an alert. If that holds, the two endings are exact opposites among emails that are ever sent: review for a store purchase, donation for a self-built copy. Andrew's "licensed" in the review rule is then read as "bought from a store", and he is asked to confirm. The script runs on the router, so the app writes the flag to NVRAM at deploy; the email follows the last deploy.
- Answered 2026-12-18: Andrew read the router's emails in Gmail, in light and dark modes, and they appear correctly. Gmail's rendering of the dark card (dark mode inversion, `ul` bullets, the hidden preheader) is only known by reading a real message in Gmail on a phone and the web; Andrew does this.
- The size of the script after the change against the integrity limit (plan_script-integrity.md).
- Answered 2026-12-18: Andrew chose PIA's own lookup through the tunnel, as NETWORK does, so no other party learns anything (`exit_info`). The exit IP and place: the script does not have them now. Candidate: ask a service through the tunnel once after a rebuild. A new outward request needs Andrew's decision, because it tells a third party the router's exit address; if it is not wanted, the line is dropped.

## Answers from Andrew, 2026-12-18

- SSH to the router to measure the mailer: yes, with a test email to the address in the slot's own settings.
- The exit IP and place: from PIA's own lookup through the tunnel, as the NETWORK screen does (`lib/network_lookup.dart`, `https://www.privateinternetaccess.com/site-api/get-location-info`), so no other party is contracted.
- The ending: the review ask and the store buttons only when the app was bought from a store; a self-built copy gets the donation text and buttons instead. The test is ABOUT's licence status (`licenceStatus` in `about_screen.dart`): "licensed" is a store purchase, "homegrown" a copy built without a store key, and "unlicenced" a store build that has not bought the unlock, which cannot write to the router.
- "Go" means: sequence and implement every item in BACKLOG's Current Release.

## What the mailer does (measured on the router, 2026-12-18, mailsend-go v1.0.15 on stock 3.0.0.4.388_24386)

Sent to a sink on the PC through a reverse SSH tunnel, so nothing reached anyone:

- `-mime-type 'multipart/alternative; boundary="B1abc"'` goes into Content-Type as given, with `; charset=UTF-8` added, and the body file goes out as it is, apart from one thing: the message carries `Content-Transfer-Encoding: quoted-printable` at the top level, and the whole body is encoded that way. Every `=` in the body, including the `charset=` of each part's own header, was sent as `=3D`, and each non-ASCII byte as `=C3=A9`. A client that obeys the top-level encoding decodes it all and sees a good two-part message; one that ignores it, which RFC 2045 allows for a multipart, sees broken headers and HTML.
- `-mime-type text/html` alone is a plain, valid message: Content-Type text/html, quoted-printable, which every client decodes.
- No `-mime-type` gives text/plain, quoted-printable.
- Two test emails, one of each of the first two, were then sent through the slot's own SMTP settings to Andrew's address. Gmail on his phone (dark theme), 2026-12-18 12:18: the two-part one (A) came out broken, with a bare "=" and "=E2=80=94" in the text and the card's styling lost, so Gmail ignores the top-level quoted-printable on a multipart and the inner parts arrive encoded. The HTML-only one (B) rendered: dark card, border, bullets, underlined link, "café" and the dash right. **Decision: the email is HTML only, on both firmwares** (`-mime-type text/html` on stock; the same Content-Type in the Merlin script's headers), which is what Andrew first asked for ("an html based email instead of plain text"). The plain-text builder from ID-884 and the script's plain tail are retired when ID-885 lands, and the "plain-text version beside it" in this plan's Decisions no longer holds.
- Gmail's dark theme changed one colour of the test card: the bold teal ("HTML part rendered.") and the link showed darker and greener than #00D4AA, against a #12141A card. The real email carries `<meta name="color-scheme" content="dark">`; the test did not. Whether that keeps the teal as drawn is seen on the first real email, and if not, the fix is a lighter teal for text in the email only.

## Build order

1. Measure the mailer: what mailsend-go and BusyBox sendmail do with a two-part message. Router SSH needs Andrew's yes first (memory: ask before router work).
2. The HTML builder in Dart (`watchdog_email_layout.dart`, `watchdog_email_html.dart`), with the test email using it, and tests that read the HTML back. The plain-text builder was built, then dropped with ID-885.
3. The shell side, from the same constants, with the test that the script reproduces them.
4. The new facts and the WAN state file in the script, each with its own test and a `check-claims.sh` check where it can run on the router.
5. The licence flag.
6. Andrew reads real messages on a phone and the web.

## Testing

Each fact the email states is read back from the thing it comes from. A WAN state file test runs the shell block in a shell. A claim about protection is not made here, so no `check-claims.sh` break-test is required, but the WAN file and the timeline get one anyway because they run on the router unattended.

## Log

- 2026-12-18: designed on a mock-up over about twenty rounds, sent as an HTML file each round. Andrew said "go" with the plan to be written first.
- 2026-12-18: ID-884 built and closed: `AlertEmail`, the plain-text builder and `buildEmailHtml` (`lib/watchdog_email_layout.dart`, `lib/watchdog_email_html.dart`), the log-line tone rule moved to `lib/router_log_paging.dart` so the email and the watchdog log screen share it, and the script's plain-text tail reworded in the new order. Full suite 3334 passed. Nothing sends HTML yet. mailsend-go's README read: `body` can't repeat, no raw MIME; whether `-mime-type 'multipart/alternative; boundary=...'` goes into Content-Type verbatim is the first thing ID-885 measures, on the router.
- 2026-12-18: ID-885 to ID-888 built. HTML only on both firmwares; the Dart pieces and the script's shell functions come from one source and `email_script_test.dart` compares a whole FAILED document. Script state files: `watchdog_up_since_`, `watchdog_last_server_`, `watchdog_first_fail_`, `watchdog_wan_down_`. The licence flag is `wgcN_wd_store_bought`. Full suite 3356 passed, 43 skipped.
- 2026-12-18: ID-890 on the router (wgc1). `check-claims.sh` section 1e: `PASS WANFILE`, `PASS WANFILE-clear`, `PASS WANFILE-off`. Real sends from the build 612 script: RECOVERED (planted failure count, no tunnel change), a FAILED from a copy that stops before any rebuild, a deploy SUCCESS, and a SUCCESS from a real rebuild of wgc1 (server unchanged, handshake 2 s after the restart). A first rebuild attempt ended in a false FAILED because the test copy also changed the script's after-restart interface check; the second changed only the first check, at line 1458.
- 2026-12-18: Andrew read the emails in Gmail and called them ok. He asked for the donation and review button labels to be centred (ID-892): the table is full width, so each cell stretched and its label stayed left; each cell now has `width="50%" align="center"` and `text-align:center`. A RECOVERED email from a script generated by that code with the licence flag read as 1 was sent and called ok.
- 2026-12-18: ID-891: `check-claims.sh quick` on the router ended `== 69 passed, 0 failed` and `== restored`. ID-895: Andrew tested the emails in light and dark modes and they appear correctly. He redeployed both watchdogs, and the deployed email he sent back has the centred buttons.
- 2026-12-18: ID-893 and ID-896: README section 5.3.1 now shows `images/alert-email-success.png`, `-failed.png`, `-recovered.png` and `-deployed.png`, made by the app's own builder on made-up data (router `my-router.asuscomm.com`, device TABLET, addresses in the documentation range) with the review ending, rendered with headless Chrome. ARCHITECTURE.md and CONTEXT.md now say HTML only; TESTING.md R6 is untouched.
