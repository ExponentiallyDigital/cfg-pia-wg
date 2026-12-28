# Plan: the GitHub issue button gathers diagnostics (ID-1159)

Where it stands is ID-1159's `Now:` line in BACKLOG.md, not here.

## Read on 2026-12-26

- `bugReportUrl` in `lib/screens/about_screen.dart` puts the whole body in the link's query.
- A scrubber exists: `scrubRouterLog` (`lib/router_log_scrub.dart`) removes credentials, authorisation headers, email addresses, public addresses, MAC addresses, device names and the dynamic DNS name. Both log screens' COPY use it. It keeps LAN addresses and PIA server names, on purpose.
- The app log is scrubbed as it is written for the session's secrets only (`scrubSecrets`).
- Device names are read from the router only when there is already a login (`copyScrubbedLog`, `lib/widgets/log_copy.dart`). Logged out, names in the log stay in the copy, and the user is told so.

## Design, with Andrew's decisions of 2026-12-26

1. The button asks for the router login before it opens the issue, so device names can be read and removed.
2. It shows the whole report: build details as today, the app log and the last part of the router log, through `scrubRouterLog`.
3. Home network addresses and credentials are removed. `scrubRouterLog` keeps LAN addresses today and stops keeping them in ID-1160, which is built first, so the report uses the same scrub as COPY.
4. With no login (cancelled, or the router cannot be reached, which may be the fault being reported) the logs are left out.
5. A link cannot carry a long report (the limit is not measured), so the report is copied to the clipboard and the issue opens asking for it to be pasted. Nothing is sent by the app itself.

The mock-up is agreed before anything is built. The two log screens' COPY removes home network addresses as well (Andrew, 2026-12-26, ID-1160). To decide when building: whether each address becomes the same mark, or one numbered per address so lines about one device can still be followed.

## Mock-up 3, with a date and time range (Andrew, 2026-12-26; not yet agreed)

```text
  REPORT A PROBLEM

  This goes on a public GitHub page. Passwords,
  addresses and device names have been taken out.
  Read it before you post it.

  ROUTER LOG: 200 lines
  [FROM 24 Dec 09:10] [ TO 24 Dec 14:32 ]
  [     EARLIER     ] [      LATER      ]

  +-------------------------------------------+
  | Version 0.8.262 build 632                 |
  | ...                                       |
  | APP LOG                                   |
  | [11:01] Connected to the router at <lan-1>|
  | ...                                       |
  | ROUTER LOG (24 Dec 09:10 to 14:32)        |
  | Dec 24 09:10 ... from <lan-2> to <lan-1>  |
  | ...                                       |
  +-------------------------------------------+

  [          COPY AND OPEN GITHUB            ]
  [       HELP        ] [       CANCEL       ]
```

- FROM and TO are bordered buttons, as every picker in the app is. Each opens the phone's date chooser and then its time chooser, limited to the days the router's log holds.
- It opens on the newest 200 lines, with FROM and TO showing their times. EARLIER and LATER move by 200 lines and update both.
- A range chosen by hand takes every line in it, up to 500, which keeps the report within what GitHub accepts (65,536 characters). Over that, the newest 500 of the range are taken and an amber line says `Showing the last 500 of <n> lines. Choose a shorter range to see the rest.`
- A range with nothing in it shows `No router log lines between those times.` and the report goes without a router log.
- A FROM later than TO moves TO to match it.
- At 320 points the two halves of a row hold `FROM 24 Dec 09:10` at the small button's size.
- Everything else is as mock-up 2: one mark for each address through the whole report, logs left out without a login, and the report copied for pasting.

## Mock-up 2 (superseded)

His notes: a report may be filed some time after the trouble, so a different block of router log lines must be choosable; and removed addresses must be consistent through the report.

```
  REPORT A PROBLEM

  This goes on a public GitHub page. Passwords,
  addresses and device names have been taken out.
  Read it before you post it.

  ROUTER LOG: 24 Dec 09:10 to 24 Dec 14:32
  [   EARLIER   ] [    LATER    ]

  +-------------------------------------------+
  | Version 0.8.262 build 632                 |
  | Router firmware: stock 3.0.0.4.388        |
  | ...                                       |
  | APP LOG                                   |
  | [11:01] Connected to the router at <lan-1>|
  | ...                                       |
  | ROUTER LOG (200 lines)                    |
  | Dec 24 09:10 ... from <lan-2> to <lan-1>  |
  | ...                                       |
  +-------------------------------------------+

  [          COPY AND OPEN GITHUB            ]
  [       HELP        ] [       CANCEL       ]
```

- The router log block is 200 lines. It opens on the newest; EARLIER moves back 200 lines and LATER forward, each greyed at its end. The line above names the block's first and last times.
- **One address, one mark, everywhere.** The whole of both logs is read once and cleaned as one piece before any block is cut from it, so `<lan-1>` is the same address in the app log, in every router log block and in the build details.
- Without a login, and after COPY AND OPEN GITHUB, as below.
- EARLIER and LATER share a row in equal halves, so they fit at 320, 360 and 412 points.

## Mock-up 1 (superseded)

ABOUT is unchanged: CREATE GITHUB ISSUE stays where it is. Pressing it shows the router login popup the app already has. Then a full screen, since a report is long.

```
  REPORT A PROBLEM

  This goes on a public GitHub page. Passwords,
  addresses and device names have been taken out.
  Read it before you post it.

  +-------------------------------------------+
  | Version 0.8.262 build 632                 |
  | Router firmware: stock 3.0.0.4.388        |
  | ...                                       |
  | APP LOG                                   |
  | [11:01] Connected to the router at <lan-1>|
  | ...                                       |
  | ROUTER LOG (last 200 lines)               |
  | ...                                       |
  +-------------------------------------------+

  [          COPY AND OPEN GITHUB            ]
  [       HELP        ] [       CANCEL       ]
```

With no login (cancelled, or the router can't be reached) the box holds the build details only, and an amber line above it says: `No router login, so the logs are left out.`

After COPY AND OPEN GITHUB: a short bar says `Report copied. Paste it into the issue.`, and the issue page opens with `Paste the report here.` where the details were.

The wide button is on its own row, so it fits at 320, 360 and 412 points; HELP and CANCEL share the row under it, as on other screens.

## Test

Plant a device name, a MAC address, a public address, an email address and a password in both logs; none appears in the report, logged in or out; and the test fails with the scrub taken out.
