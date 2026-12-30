# CONTEXT.md

Android (Flutter) app that provisions Private Internet Access WireGuard configurations and manages PIA WireGuard slots + a self-healing watchdog on an ASUS / Asus-Merlin router over SSH.

## 1. Working agreements

Each rule is stated without the story behind it. The stories, word for word as they stood before 2026-12-26, are in [lessons.md](lessons.md); read the matching one when a rule seems arguable (ID-1167).

### 1.0.1 Tests and code

- **Tests are required for every change**, and coverage is at least 80%. Every widget a test needs carries a `snake_case` `Key`; add one with a new control.
- **The run that counts before a commit is `sh scripts/full-test.sh [--coverage]`.** It runs the whole project's analysis first and records both (ID-1271); a plain `flutter test` records nothing (ID-1107). Read a full run from its whole output: grep for `[E]` and `All tests passed!`.
- **A test that something is absent also checks that what should be there is** (2026-12-26, ID-1171: a problem report held no planted secret because it held no log either).
- Before adding a top-level declaration beside a class, read where the class ends.
- **The whole project's `flutter analyze --fatal-infos`**, not `dart analyze` on changed files.
- **Change files with the Edit tool.** A script is for an anchored edit, or a bulk change that asserts each anchor's count, and it reads the result back. Code under `lib/` and `test/` is never rewritten by `sed -i`.
- **A scripted Markdown edit is anchored on text that appears once, checked, and compared afterwards** (headings; in CHANGELOG also `---` lines).
- **Do not line-wrap Markdown.** The 130-character limit is for Dart.
- NVRAM records are numbered from 0, and the word is "index", not "field". Slot numbers stay `wgc1` to `wgc5`.
- A build number in README or ARCHITECTURE carries its date.
- Update this file in the same change as any architecture or behaviour change.
- **Name every NVRAM variable the app writes in §4.9 here and explain it in ARCHITECTURE**, never the explanation twice.
- If this file disagrees with the code or another document, say so and ask; don't silently fix either.
- **Choose a well-used package before writing our own code** (Andrew, 2026-12-30, ID-1343).
- Don't read `.claude/plan_*.md` as current state.

### 1.0.2 What the app may do to the router

- **Only through its SSH session, never by driving the web interface.**
- **Every change to the router is logged to the app log and the router log, success and failure**, never with a secret. A change's DoD names both lines.
- **DNS settings change only when the user saves them in DNS SETTINGS**, after a backup, with a lookup test and a restore if it fails. A VPN the app creates uses the DNS the user gave for it, and nothing else.
- **The Network Services Filter changes only for the app's own entries**, never as an allow list; pings are the user's choice (SECURE STARTUP).
- **Our scripts live in `/jffs/cfg-pia-wg`, never loose in `/jffs`.**
- **Stock is the primary firmware, Merlin the secondary.** Both are supported and tested. Porting between them starts with a list of every code path that reads or writes the state, and of every sentence the port makes untrue. A difference found while writing documentation is a decision for Andrew or a work item.
- Keep the stock boot-persistence mechanism low-key in user-facing text: the requirement and the consequence, never the mechanism.
- Commands for the router use what its BusyBox has (§4.7).

### 1.0.3 Evidence

- **Nothing is reported done unless the real state was read back afterwards**, and no script prints "saved" or "updated" without reading the thing back.
- **A protection isn't done until a check that breaks the protected path has been seen to FAIL**, in `scripts/check-claims.sh` where it can run on the router. A test of command text alone is a shape test, not evidence.
- A check names what is safe by matching it exactly; "anything but the bad value" is never safe.
- Test fakes model measured behaviour, with the date; an outside tool's stand-in answers as the real one was seen to.
- **A claim about what the app does names the function or test that does it, read through first**, in a reply as much as a release note.
- **A claim about firmware names what it rests on (measured with date, source at a tag, or inferred) and which firmware**; unnamed reads as stock's. That includes code comments. Read the path through, every call opened. Merlin's source is cloned in WSL at `/home/andrew/gitrepos/asuswrt-merlin.ng`; don't download it.
- **A statement about the router, the emulator or what Andrew did quotes the line it rests on**; anything more is marked inferred. CI, tools and platforms likewise.
- A single hardware observation is provisional; say what was measured, then the inference. Retract in place. Say how many observations a statement rests on.
- **After the second same refusal by an outside service, read the state of each thing it names before trying again** (2026-12-28, ID-1271: Apple refused the App Store version five times in 34 minutes over one stuck picture, seen only when each picture's state was read).
- **When the router disagrees, watch it rather than reason about it**: snapshot, change through the reference, diff whole namespaces, sample over time, early rather than after the guesses run out. Writing a setting is not applying it: check the layer that enforces it.
- Before using a check as evidence, say what it would show under each answer. Count the events a test can expect before running it, interleave conditions, and give a long test a lock and a launch that survives logout. A loop started on the router ends itself.
- Measure DNS with each candidate setting set differently, and a control. A device-side "it works" is tested with an uncached page on a fresh connection.
- `notify_rc` only queues and can wedge: poll for the effect, and don't judge by `rc_service_pid`. Two consecutive sightings before an interface is "up".
- **A statement about what a test or file covers says how much was read.** After an edit, grep for the change before saying it is made.
- A number, an "all" or an "every" is counted from the items it names, listed first. Wording that could mean done or still to do is asked about.
- A record names what was and was not seen.
- **When a fault is found, and before anything is fixed, tell Andrew three things** (2026-12-29, ID-1308: cut-off text was fixed in two pop-ups when the cause was in the pop-up they all share): the root cause and what shows it; where else in the code, the scripts and the documents the same cause could apply, and why; and the question, may Claude search those places? After the search, show what it found and propose one fix for the cause, wherever it applies. If it can't apply anywhere else, say why and don't ask. A document corrected because it was wrong is treated the same way.
- A new scanner is seen to find something planted before "nothing found" is reported.
- **A script that moves or changes many files is run without a pipe, and its result is read before the next step starts** (2026-12-28, ID-1281: a failed check was hidden by a pipe and the next step ran). In the background a hook sees to it (ID-1333).

### 1.0.4 Working with Andrew

- **Commit only when asked**; the subject line only, `v<x.y.z> build <n> - <title>`, no date, no attribution trailer. Every commit is a build (CHANGE-PROCESS §8). On `dev` a commit is pushed; on `main` stop and confirm. Before a push, nothing tracked is left modified.
- **A release asked for is driven to the end** and approved by the asking (CLAUDE.md has the whole rule; BUILDING 2.1.10 the steps). A handover gives each store's state in its own words and who does what next. A time for a running job comes from the job. A runbook step is copied from the command that ran.
- **Andrew approves every play block and every translation**, from its back-translation read row by row. Before a new language, he confirms each key term.
- **A screen change is shown whole, in every state, before it is built**, controls placed, layout options with widths at 320, 360 and 412. A before and after also shows each changed part close up and marked, and a pair that differs only somewhere else is left out (2026-12-27, ID-1232: every pair on the page looked like the header change). ARCHITECTURE §13 is read before a screen file is edited. **Whether something fits, or shows without scrolling, is said only from the app's own drawing of the screen**, never from a mock-up (2026-12-29, ID-1334: a mock-up's narrower letters showed a buy button that the real screen didn't). **A prototype is checked with `sh scripts/check-prototype.sh FILE...` before it is shown** (ID-1254: one he had approved was over the complexity limit).
- **Wording Andrew gives is never edited to fit a limit.** Show it as he wrote it, its length and the limit, and ask (2026-12-26, ID-1214).
- A wording that is agreed goes into the plan in the same turn.
- **Explain a label the first time it's used, use one set of labels for one piece of work, and when a job is stuck, say what it's waiting for** (2026-12-30, ID-1343: "xcode-27", and "pass 4" beside "D", weren't clear, and he had to ask why a job wasn't being retried).
- **Answer every question he asks**, including one sent while work is running, before carrying on (2026-12-26, ID-1225: "Can ID-1164 be included?" went unanswered until he asked again).
- **While a run is going, check it in short steps and tell him what each shows.** A long command is not watching: nothing reaches him until it returns (2026-12-26, ID-1225).
- **A long review or audit comes with a short page:** what needs him, what isn't fixed and why, what is. A revised list shows only what is new since he saw it (2026-12-26, ID-1225).
- **Don't put asked-for work off to a later release on your own judgment.** Say what it takes and risks, and let him choose (2026-12-26, ID-1225).
- **A setting changed in an outside service** (a store console, RevenueCat, GitHub, the router) is written in the guide that has the procedure, with what it was before and whether it went back, in the same turn (Andrew, 2026-12-26, ID-1203: a RevenueCat change for a purchase test was lost within days).
- Check every recommendation against a principle he has stated. A question to him states the consequence in plain words, and one about a text names the screen it is on, as the app names it, with the words now and the words proposed (2026-12-29, ID-1334: "the logs" meant APP LOG and ROUTER LOG, and he had to ask twice). A word that could mean two things is asked about, and his latest message is read before a status is written.
- **Building an item starts only on his go** (2026-10-01 and 2026-12-29, ID-1307). An approval of wording, translations or scope, or a choice of option, is not a go, even as the reply to "shall I start?". Ask for the go as its own question, apart from any approval.
- **Before saying nothing is needed from him, walk every remaining step**: a debug install logs the emulator out, and only he logs in.
- **Before asking him to do something, look at whether it is already done**, wherever that can be seen: his website, a store's page, GitHub, the files (2026-12-28, ID-1295: he was asked to upload a privacy page that was already on his website).
- **Tell him before a call that will raise a permission prompt.**
- **Never show an image in the chat** unless he asks. A dump with no content means unreadable, not empty.
- **A diagram or picture Claude makes is looked at before Andrew sees it** (`python scripts/look_at_diagrams.py FILE...`, then read the pictures; reading an image is always allowed). A new diagram starts with the facts it has to show, listed from the records, and the first showing has two or three different designs (2026-12-29, ID-1319: one took 17 drafts, judged by measurements alone).
- Say what a Current Release edit changed. A work item's number is written into its file before it is used.
- Hardware work gets a runsheet or script: each step's exact command and expected result first, preconditions checked and printing STOP, no tables, nothing typed goes unconfirmed, mobile data off for reachability tests.
- A destructive router test says what it leaves for the later test. Before using a changed credential, say what is recorded about a wrong one, and add new logins and device names to `.claude/testing/private-names.txt` that day.

### 1.0.5 Release blocks and documents

- **Security reports live in `security/`**, which git ignores, and nowhere else (Andrew, 2026-12-26, so they don't get lost).
- **CHANGE-PROCESS.md carries the instructions for CHANGELOG and BACKLOG and wins.** CHANGELOG's structure must not change. A release block has no prose under its header but its finished release plan (CHANGE-PROCESS section 1): the ```` ```play ```` fence is the note (500 characters; one per store language).
- **README follows the ordinary rules; prose is in Andrew's voice** (`.claude/testing/voice-guide.md`, never committed).
- **A translated document takes every button and screen name from the app's strings.**
- **Pictures are redrawn only when he says, and only those of the screens that changed**, by name: `python scripts/redraw-pictures.py 05.01 06.01`. The others keep the build they were drawn at in their header (Andrew, 2026-12-30, ID-1350). `--all` is for a new language or a change to every screen. Say whether they were looked at.
- A file the app newly saves on the phone is named in SECURITY.md.
- **What goes in `.claude/testing` goes in one of its folders**, named `YYYY-MM-DD_what-it-is`; its README.md says which folder, and where a file moved on 2026-12-28 is now (ID-1276).
- **A plan with no open work item, and that no code or current document names, is in `.claude/plans/done/`.** Move it there when its last item closes, with the links to it (ID-1277).
- **Never record real network identifiers in a tracked file**: addresses, host and DDNS names, MACs, logins, PIA username, router models. Use invented values; real readings go under `.claude/testing/`. Before a commit, grep for the current WAN address prefix.

### 1.0.6 Tools

- **A command for the router goes through `sh scripts/router.sh run FILE`** (`put FILE PATH` to copy one), and only with Andrew's yes for the work. The login is in `.claude/testing/router-login`; a refused one is tried once.
- **Work items are changed with `python scripts/work_item.py`** (`add`, `move`, `now`, `close`, `partly`, `open`), not by a throwaway script (ID-1220). Starting an item takes `--go "his words"`.
- **A workflow change is tested from `dev` with `gh workflow run --ref dev`**, one release run at a time, a trial build only when keys, the release workflow or its machine changed, and ask first. Rehearse a new job's fetches by hand.
- Snyk scans are few: the release preflight's one is the only one unless said first. mobsfscan runs in WSL (`sh scripts/mobsfscan.sh`). Tesseract (all twelve of the app's languages; a new language needs its own pack), ShellCheck and actionlint are in WSL too (Andrew, 2026-12-28).
- **While working, check only the screens or pop-ups that changed:** `sh scripts/check-screens.sh NAME...`, in every language at 320, 360 and 412 (Andrew, 2026-12-29, ID-1311). The check of every screen is `full-test.sh`'s, once before a commit, and it leaves that out when nothing that draws a screen has changed since it passed.
- **The iPhone tests run once, just before a commit.** They run earlier only for a change to `ios/` or to code that only the iPhone uses, never for wording (2026-12-29, ID-1311).
- A change that touches the iPhone app is run on the MacBook before commit; a Simulator build for Andrew is signed. After "not acquired by Runner", run the iPhone tests there rather than waiting. A Flutter or package update needs them too, since no GitHub check builds the iPhone app (ID-1251).
- A screen's behaviour is told from a test that lists what is on it, or from Andrew's report. The emulator is read with `scripts/emulator-lib.sh`, a timed run rehearsed first; never start your own `flutter run`. An emulator build for a purchase check carries the store key.
- Launcher icons are files in the project.

### 1.0.7 Checked for you

A test or hook fails on each of these, so the rule is one line. Do what the failure says rather than working around it.

| Rule | Check |
| --- | --- |
| No Dart constant sent to the router escaped as text | `no_escaped_constants_test.dart` |
| No network in tests | `flutter_test_config.dart` |
| No ten lines duplicated in `lib/` | `duplicated_code_test.dart` |
| No more than seven parameters | `parameter_count_test.dart` |
| A DoD carries a `Known:` line | `known_line_test.dart` |
| Build dates match their commits | `build_dates_test.dart` |
| No real network identifiers | `no_lan_identifiers_test.dart` |
| Translated guides use the app's labels | `translated_labels_test.dart` |
| No English word on a screen | `no_english_in_code_test.dart` |
| The privacy policy and SECURITY.md say the iPhone's side of what they say of Android | `both_platforms_named_test.dart` |
| A saved file is named in SECURITY.md | `saved_files_named_test.dart` |
| Shell scripts parse | `shell_scripts_parse_test.dart` |
| A test starts a shell only through `test/posix_shell.dart` (`runScript` for a project script), which uses WSL | `script_shell_test.dart` |
| No stray file in the repository root | `no_stray_root_file_test.dart` |
| No loose file at the top of `.claude/testing`; a live test's log goes in its `logs` folder | `testing_folder_test.dart` |
| A count of "all" or "every" in a work item is questioned | `work_item.py` |
| An item leaves BACKLOG only with Andrew's words saying go, read from the session's transcript | `work_item.py`, `go_words.py` |
| A BUG or FIX is started only with its root cause, and where else it could apply, in its plan | `work_item.py` |
| No formatter on a tracked file; no BusyBox-missing command; no `sed -i` under `lib/` or `test/`; no push with tracked changes | `check-bash-rules.sh` |
| The router only through `router.sh`; no `gh run watch` or `gh pr checks --watch`; no Git Bash path given to Python | `check-bash-rules.sh` |
| BACKLOG.md's Current Release opens with a release plan in its form | `release_plan_test.dart` |
| A correction names where it was captured; the release plan and the open items are re-read after a commit, a release step or Andrew's answer | `check-records-current.sh` |
| What to read is listed after a memory summary | `list-docs-to-read.sh` |
| Production is promoted only from beta | `promote.yml`, `play_promote.py`, `ci_config_test.dart` |
| A write is read back before it is claimed | `check-read-back.sh` |
| ARCHITECTURE §13 read before a screen edit | `check-house-style-read.sh` |
| A release tag is promoted | `check-release-driven.sh` |
| A store workflow starts only from `main`, `dev` or a tag | `check-bash-rules.sh` |
| Every workflow shows what Python prints as it comes, each run has a title that says what it is for, and the names GitHub and our scripts look for stay | `workflow_names_test.dart` |
| No workflow stores Flutter itself; no pull request check needs a Mac | `ci_config_test.dart` |
| The iPhone tests are recorded for `ios/` and the packages, before a commit and a release | `check-bash-rules.sh`, `release-preflight.sh` |
| A release watcher runs with the Monitor tool, not into a log | `check-bash-rules.sh` |
| A GitHub job that begins to fail is named, and no commit is made until its cause is written down | `ci-job-times.py`, `watch-pr.sh`, `check-bash-rules.sh` |
| A store approval time Andrew gives is added to `scripts/ci-data/store-review-times.csv` with `store_review_times.py add` | `check-store-times.sh` |
| The go is asked for in a question of its own, apart from any approval | `check-go-asked-alone.sh` |
| A script saves over a tracked file only through `patient_save` (one for Python, Dart, PowerShell and sh), since Windows refuses it while git reads the file | `patient_save_test.dart` |
| A new version of a GitHub action waits seven days | `action_cooldown_test.dart` |
| A background command ends with its job, so that a failure is reported as one | `check-bash-rules.sh` |

### 1.1 Learning loop

- **Lessons live in files; nothing else carries between sessions.** Claude starts each session knowing only what CLAUDE.md, this file, the docs and Claude's own memory say. A lesson not written down is relearnt at Andrew's expense. Adopted 2026-11-13, after a §1 rule (a single observation is provisional) was read at the start of a session and broken the same day: capture was working, use wasn't.
- **Build on what's known; never relearn it.** The point of the loop, in Andrew's words: build on knowledge rather than repeating the same mistakes and relearning them again and again. Before investigating, designing or stating how something works, search what's recorded on it: this file, ARCHITECTURE (section 12 for readings already disproved), ROUTER-DNS, TESTING, the area's `.claude/plans/` and `.claude/testing/` notes, and BACKLOG and CHANGELOG by keyword. Say what that already settles, and spend the measurement on what it doesn't. A new finding that extends or contradicts a recorded one links to it, so the record grows as one body instead of as repeats. On 2026-11-12 the router's DNS on Merlin was measured toward again, though ID-306 and ID-337 already recorded that Merlin routes the slots' DNS servers in the main table rather than by rule.
- **Capture when:** Andrew corrects something; a claim is withdrawn; a measurement or the firmware's source disproves a hypothesis; a closed item reopens; something reaches `dev` or a release wrong; anything that cost a repeat or a wait and would happen again, such as a hook refusing a commit, a tool behaving unexpectedly or a re-run by hand, even when nothing was wrong and nobody corrected it (Andrew, 2026-12-24, ID-1108: "we should always be capturing them"). Capture it in the same session, and say so in the reply.
- **Every failure and change of approach is in `.claude/testing/failures.log`** (ID-1162). The Stop hook `scripts/log-failure.sh` writes each tool call that came back as an error. What raises no error is added by hand, as it happens: `sh scripts/log-failure.sh add "what failed or changed, and why"`, for an approach dropped, a check that passed and was wrong, or a failure hidden by a pipe. A correction of Andrew's is added in one form, `CORRECTION: <what> -> <the rule, item or hook that has it>`, and a turn can't end while one names no place (ID-1226). The session review reads the log with `python scripts/failure_count.py`, which counts every entry, and anything seen twice becomes a check or a hook (rung 3 or 4).
- **Where:**
  - A rule for working on this project: §1 here, with the incident (date, ID) and how to apply it.
  - Something about Andrew, or how replies to him read: Claude's own memory, which lives on one machine and is never committed. A way of working he wants held to is a rule in §1 (Andrew, 2026-12-26).
  - A firmware reading that turned out wrong: ARCHITECTURE 12, retracted in place.
  - Never a memory note and a rule here for the same thing: the tracked copy wins and the memory note is deleted. Memory notes that repeated §1, CLAUDE.md or CHANGELOG's header (now CHANGE-PROCESS.md) were removed on 2026-11-13.
- **A rule broken again moves up a rung, and gets the new date:**
  1. a sentence in §1;
  2. a step at the point of action: CHANGE-PROCESS.md's commit steps, a paste block's precondition, a line a reply or plan must carry;
  3. a test or script that fails: `changelog_ids_test.dart`, `router_script_paths_test.dart` and `check-claims.sh` are this rung;
  4. a Claude Code hook, only where no test can see it, as the `PostToolUse` and `Stop` hooks in `.claude/settings.json`, which run `scripts/check-changelog-current.sh` to ask whether what was built is in CHANGELOG's current block (CHANGE-PROCESS.md section 1, ID-649).

  A rule broken twice that is still only a sentence is what this loop exists to stop. Relearning something already recorded counts as breaking it.
- **Work after a compaction starts from the documents, not the summary** (Andrew, 2026-12-19: rules were broken one after another on a summary alone). A PreToolUse hook denies an Edit, a Write, a `git commit` or a `git push` until section 1 of this file has been read since the last compaction, and a commit until CHANGE-PROCESS.md has too (`scripts/check-docs-read.sh`, `test/unit/docs_read_hook_test.dart`, rung 4, ID-912). Reads that sit in the verbatim tail the compaction keeps can count as before it, so the hook may ask for a read already in context; read the file again. The check stays exact: a read even one line short is refused, and loosening it is not to be proposed again (Andrew, 2026-12-28, ID-1281).
- **A rung-3 check replaces its sentence** with a one-line pointer to the check, so §1 stops growing.
- **Offer a review at the end of a session that had a correction** (Andrew's choice, 2026-11-13; required from 2026-11-22: "it is important that we regularly do a review so that we improve our working processes"): one line at the end of the reply, and a step in CHANGE-PROCESS.md section 8 (step 7), since a commit is where a session usually ends. It was skipped through 2026-11-22 until Andrew noticed, and again on 2026-12-19, so a Stop hook now blocks the end of a turn that follows a correction until the reply mentions a review (`scripts/check-review-offered.sh`, `test/unit/review_offered_hook_test.dart`, rung 4, ID-913); it matches wording, so it is a net. When he takes it up: what went wrong, the proposed capture and its rung. He says go before anything is written.

### Links into the app (ID-882)

`https://www.exponentiallydigital.com/app/<screen>` opens one of fourteen screens; `lib/app_links.dart` holds the list and `PiaWgApp` opens them. A link only opens a screen. Flutter's own deep linking delivers the address, with no package. The website holds `assetlinks.json` (copy in `play-store/`), `apple-app-site-association` (copy in `app-store/`) and a fallback page at each address, all published by Andrew.

### Conventions in force (observed, not aspirational)

| Area | What the codebase actually does |
| --- | --- |
| Lint | `package:flutter_lints/flutter.yaml` (`flutter_lints ^6.0.0`), **no custom rules enabled or disabled**. `analyzer.exclude` drops `build/`, `android/`, `ios/`, `web/`, desktop dirs. |
| Line length | 130 (`.vscode/settings.json` `dart.lineLength`, `.prettierrc` `printWidth`). **This file is exempt** - one logical unit per line, however long. Do not re-wrap it; a hard-wrapped table row breaks the table. |
| State management | No package. `SessionController extends ChangeNotifier`, published through the `SessionScope` `InheritedWidget`; subtrees that must repaint wrap `ListenableBuilder`. Screens are `StatefulWidget` + `setState` for local form state. **No Provider/Riverpod/Bloc — do not introduce one.** |
| Dependency injection | Constructor-injected nullable factories used purely as test seams: `PiaService? service`, `Future<SSHClient> Function(...)? testClientFactory`, `RouterSlotService Function(SSHClient)? slotServiceFactory`, `RouterWatchdog Function(SSHClient)? watchdogServiceFactory`, `SessionController? controller`, `PiaService({int probePort})`, `RouterSlotService(..., verifyPollInterval, verifyMaxAttempts)`. Follow this pattern instead of a service locator. |
| Error handling | Services `throw`; UI catches, strips `'Exception: '`, and routes through `AppErrors.system` (one at a time) or `AppErrors.inputs` (batched). Every error is also appended to the app log. Router mutations are additionally wrapped by `RouterWatchdog._guard`, which logs to the app log **and** the router syslog before rethrowing. Best-effort side calls (`_logRouter`, ping helpers) swallow with `catch (_)`. |
| Async + UI | Every `await` across a widget boundary is followed by a `mounted` check. Spinners are cleared **before** awaiting a modal (a spinner must never animate under a dialog) — see `SlotModal._runSlot`. |
| SSH algorithms and overlays | Every `SSHClient` in `lib/` is given `kRouterSshAlgorithms` (`router_slot_service.dart`), with no group exchange (ID-1019, `test/unit/ssh_algorithms_test.dart`). `MainActivity.guardAgainstOverlays` hides overlays from Android 12 and filters obscured touches before it (ID-1020). |
| SSH lifetime | **One connection per app session**, shared by every action - `RouterSession` in `router_session.dart`, owned by `SessionController`. Opened lazily, reused, reconnected once on a transport failure, and closed by `wipeAll()`, or once the app has been in the background for `kBackgroundSessionGrace` (5 minutes; coming back sooner cancels the close). Until 406 it was a fresh `SSHClient` per action, closed in a `finally`; **an action must never call `close()` now** - it would pull the connection out from under the next one, and a source scan in `test/unit/router_session_test.dart` fails the build if one appears. |
| Licence header | Every `lib/` file opens with the GPL-v3 header block + `Copyright (C) 2026 Andrew Newbury.` Keep it on new files. |
| Colours | Never inline a hex colour in a screen; use the constants in `lib/app_colors.dart`. Anything named after a destination - a menu row, a drawer row, a screen heading, a slot action - takes its colour from `kDestinationColours` / `kSlotActionColours` in that file, not from its own copy (ID-112). |

## 2. Snapshot

The app opens on a main menu (`MainMenuScreen`) offering every destination plus EXIT (`AppDestination`); a hamburger drawer rendered *above* the Navigator offers the same destinations under the same names. Screen 1 generates a standalone PIA WireGuard config (region → credentials → `GENERATE CONFIG`) with a 60-second clipboard auto-clear and SHARE/SAVE. Screens 2 and 3 SSH into an ASUS router and then push a shared full-screen `wgc1..wgc5` slot list: *manage* mode does CREATE / ENABLE / EDIT / DISABLE / DELETE of WireGuard slots; *watchdog* mode does CREATE-EDIT / DELETE / VIEW ROUTER WATCHDOG LOG and deploys a router-side POSIX-sh watchdog that re-negotiates PIA on ping failure. **Both Merlin and stock ASUS firmware are supported** — the firmware is detected once per session on entry to either router screen and every router command branches on it (§4.13). Screen 4 pins individual LAN devices to a tunnel, through VPN Fusion on stock and VPN Director on Merlin (§4.14) and screen 5 shows the in-memory app log. Three more screens page through the router's syslog, remove things - the router uninstall lives on SETTINGS - and carry the build information; they were drawer-only once, and every destination now sits on the main menu as well (ID-102). All credentials and generated config are volatile — held only in `SessionController` and wiped on every exit path — though PIA and SMTP credentials *are* written to router NVRAM in plaintext when a watchdog is deployed.

## 3. Architecture - `lib/`

One line a file, from its header. The fuller descriptions are in [reference.md](reference.md); ARCHITECTURE.md explains how the parts fit.

- `lib/app_colors.dart`: Shared colour palette for the reorganised UI.
- `lib/app_language.dart`: which language the app shows, and remembering a pick (ID-1047).
- `lib/app_links.dart`: the addresses that open the app on one of its screens (ID-882).
- `lib/app_shell.dart`: Application root: owns the SessionController, the global chrome, navigation,
- `lib/background_refresh_log.dart`: when the phone let the widget refresh in the background, and what
- `lib/battery_optimisation.dart`: Whether Android is optimising the app's battery use (ID-521).
- `lib/binary_installer.dart`: installs the stock-firmware helper binaries onto the router.
- `lib/build_info_service.dart`: Build and runtime provenance, read from the Android host.
- `lib/clipboard_service.dart`: Emptying the system clipboard without a system popup.
- `lib/default_connection.dart`: which tunnel is the router's default connection, and whether it is answering (ID-844); also whether a given slot is it, for DISABLE's and DELETE's confirmations (ID-1302).
- `lib/device_assignment.dart`: which LAN device goes through which tunnel, as pure data.
- `lib/device_assignment_service.dart`: reading and writing device-to-tunnel assignments over SSH.
- `lib/device_delete.dart`: deleting a stale device record over SSH, on stock (ID-971).
- `lib/device_liveness.dart`: which devices are online now, from the router's live tables (ID-965).
- `lib/dns_options.dart`: DNS SETTINGS (ID-594): the resolver presets, what the router's DNS settings are now, the
- `lib/dns_wording.dart`: what the app says about whose lookups depend on the router's resolver, for each firmware (ID-640).
- `lib/entitlement.dart`: one place that answers "has this user paid?".
- `lib/fail_closed_guard.dart`: keeps a device pinned to a tunnel off the internet while that tunnel is down.
- `lib/firmware.dart`: Router firmware detection flag + the stock-only paths that hang off it.
- `lib/help_anchors.dart`: Where each screen's and dialog's HELP button opens the README (ID-739).
- `lib/input_checks.dart`: what a typed value has to look like before it goes near the router (ID-237).
- `lib/issue_report.dart`: what ABOUT's GitHub issue report holds and how it is cut to size (ID-1159).
- `lib/l10n.dart`: the app's text in the user's language (ID-442), and what Arabic needs to read from the right (ID-1050, ARCHITECTURE 13.5).
- `lib/license_text.dart`: The project's GNU GPL v3 licence, embedded for the About screen.
- `lib/main.dart`: Application entry point.
- `lib/merlin_guard.dart`: DEVICES on Merlin: the app's rules beside VPN Director's (ID-557).
- `lib/merlin_vpn_director.dart`: DEVICES on Merlin, as pure data: VPN Director's rules (ID-557).
- `lib/network_lookup.dart`: the public IP address, country, town and provider of this device and of each
- `lib/pia_ca.dart`: PIA's certificate authority, the only one key registration trusts (ID-927)
- `lib/pia_service.dart`: WireGuard provisioning engine. Native HttpClient, concurrent probing.
- `lib/plain_error.dart`: an exception's message as a user reads it.
- `lib/quickstart_prefs.dart`: remembers that the quick start pop-up is not to be shown again (ID-866).
- `lib/review_service.dart`: sending the user to the app's store listing to leave a review.
- `lib/router_command.dart`: one router command, its output, and whether it actually worked.
- `lib/router_dns.dart`: what DNS's DNS STATUS and DNS PATHS show (ID-194).
- `lib/router_facts.dart`: the router's own identity, for the box at the top of NETWORK (ID-706).
- `lib/router_host_keys.dart`: the router's SSH host key, recorded at first connect and checked after.
- `lib/router_log_paging.dart`: reading a very large router log backwards, in pages. A page's bytes are counted from the file's start, at the size it had when the reading began, and a log rotated since is answered `ROTATED`. `LogReading` keeps how far back it has been read (ID-1342).
- `lib/router_log_scrub.dart`: takes credentials and the network's own identifiers out of a copied router log (ID-937).
- `lib/router_ops.dart`: what starting, stopping and restarting a slot is on each firmware (ID-449).
- `lib/router_prefs.dart`: the one value this app keeps on device storage: the router's LAN address.
- `lib/router_script_integrity.dart`: the scripts the app puts on the router are whole, and a broken one
- `lib/router_service_queue.dart`: the router's own service queue, and how to survive it.
- `lib/router_session.dart`: one SSH connection to the router, shared by every action.
- `lib/router_slot_service.dart`: SSH-driven WireGuard slot operations for ASUS / Merlin routers.
- `lib/router_watchdog.dart`: Self-healing VPN watchdog deployment & control for ASUS Merlin routers.
- `lib/s50_template.dart`: The stock-firmware cron-persistence script and its replacement-block editor.
- `lib/script_fingerprint.dart`: a short fingerprint of the code in each script the app writes to the router, so two
- `lib/server_list_signature.dart`: PIA's signature on its server list, checked before the list is used (ID-325).
- `lib/server_list_verify.dart`: PIA's server list key, and the check of a list's signature against a key
- `lib/session_controller.dart`: App-wide volatile session state shared across screens.
- `lib/share_cache.dart`: clears the copy of a shared config that share_plus keeps (ID-312).
- `lib/tunnel_status.dart`: each tunnel's status from `wg show`, and a speed test through it, for the NETWORK
- `lib/watchdog_dialog.dart`: EDIT form for a slot's watchdog parameters (spec 2.1.3).
- `lib/watchdog_email.dart`: a watchdog's email settings as one set, and where the form pre-fills them from (ID-050).
- `lib/watchdog_email_html.dart`: the HTML version of the watchdog's alert and test emails (ID-884, ID-885).
- `lib/watchdog_email_layout.dart`: the watchdog's alert and test emails: their sections, wording and order.
- `lib/watchdog_email_words.dart`: puts the language files' words into the watchdog script (ID-1092).
- `lib/widget_bridge.dart`: turns WidgetStatus into what the Android and iOS widgets read (ID-376, ID-438).
- `lib/widget_key.dart`: the widget's own restricted SSH key: made, encoded, kept, removed (ID-376).
- `lib/widget_key_service.dart`: installs and removes the widget's key on the router (ID-376).
- `lib/widget_refresh.dart`: the widget refreshing itself, without the app being open (ID-376).
- `lib/widget_status.dart`: what the home-screen widget shows, as pure data (ID-376).
- `lib/widget_status_service.dart`: the widget's status read, over the app's existing session (ID-376).
- `lib/screens/about_screen.dart`: Build provenance, project links, and the GPL v3 licence.
- `lib/screens/dns_options_screen.dart`: DNS SETTINGS (ID-594).
- `lib/screens/dns_screen.dart`: DNS (ID-594): where the router's lookups go, and every option for them.
- `lib/screens/log_screen.dart`: Scrollable application log viewer (spec 2.1.4).
- `lib/screens/main_menu_screen.dart`: The opening menu screen (spec 2.1).
- `lib/screens/manage_router_screen.dart`: "Manage router PIA WireGuard configuration" (spec 2.1.2).
- `lib/screens/network_screen.dart`: NETWORK: the public address, place and provider of this device and of
- `lib/screens/report_screen.dart`: REPORT A PROBLEM, what goes into a GitHub issue, shown before it goes (ID-1159).
- `lib/screens/router_dns_screen.dart`: DNS's DNS STATUS and DNS PATHS windows (ID-194).
- `lib/screens/router_log_screen.dart`: the router's own syslog, read over the shared SSH session.
- `lib/screens/settings_screen.dart`: the things that undo what the app has done.
- `lib/screens/slot_params_editor.dart`: WireGuard slot parameter editor (spec 2.1.2 EDIT + 3.3).
- `lib/screens/standalone_config_screen.dart`: "Generate standalone PIA WireGuard configuration" (2.1.1).
- `lib/screens/watchdog_management_screen.dart`: "Watchdog WireGuard management" (spec 2.1.3).
- `lib/widgets/app_button.dart`: the house button, and the one place a button's colour is decided.
- `lib/widgets/app_drawer.dart`: Hamburger navigation drawer + destination routing.
- `lib/widgets/app_scaffold.dart`: Global app chrome (static header + hamburger + countdown) and the
- `lib/widgets/applying_panel.dart`: "Applying - do not leave this screen." while the router is being changed.
- `lib/widgets/common_fields.dart`: Reusable input fields, buttons, badges and the log panel.
- `lib/widgets/device_assignment_screen.dart`: which LAN device goes through which tunnel.
- `lib/widgets/error_presenter.dart`: Consistent, single-at-a-time error modals.
- `lib/widgets/firmware_notice.dart`: Dismissible warnings with a tappable README link.
- `lib/widgets/help_button.dart`: The HELP button on every screen and dialog (ID-739).
- `lib/widgets/install_binaries_dialog.dart`: offers to install the stock helper binaries.
- `lib/widgets/helper_offer.dart`: looks for those binaries and makes the offer, on connecting and, for someone who was locked then, at the first paid button after an unlock (ID-1290).
- `lib/widgets/language_dialog.dart`: SETTINGS > LANGUAGE's box (ID-1047).
- `lib/widgets/log_chunk.dart` and `lib/widgets/log_frame.dart`: what APP LOG, ROUTER LOG and the watchdog log share above their buttons: the lines a block at a time, the title's search, start and download icons, the search box and the pinch (ID-1342). `lib/log_search.dart` is the search, `lib/log_size.dart` the letter size kept in `log_size.txt`, `lib/log_download.dart` the save through `file_picker`'s window, which takes nothing out of the text.
- `lib/widgets/anchored_scroll.dart`: a scroll view that stays where it is while lines go in above it (ID-1342).
- `lib/widgets/log_size_dialog.dart`: SETTINGS' LOG DISPLAY SIZE.
- `lib/widgets/log_buttons.dart`: the three-button row both log screens carry.
- `lib/widgets/log_copy.dart`: COPY on ROUTER LOG and APP LOG, with what identifies this network taken out.
- `lib/widgets/paywall.dart`: the one place the app asks to be paid.
- `lib/widgets/quickstart_offer.dart`: the pop-up that offers the quick start to a new user (ID-866).
- `lib/widgets/region_picker_sheet.dart`: Scrollable, filterable PIA region picker bottom sheet.
- `lib/widgets/router_slots_screen.dart`: Shared SSH-credentials form + CONNECT for the two router screens.
- `lib/widgets/slot_modal.dart`: Parameterised wgc1-5 slot management modal (spec 2.1.2 / 2.1.3 / 3.2).
- `lib/widgets/slot_text.dart`: a VPN slot's label in its own colour, wherever it appears (ID-515).
- `lib/widgets/ssh_creds_dialog.dart`: the router login prompt used away from the router screens.

## 4. Feature reference

Kept here: navigation and the house style, what the router's BusyBox has, and the NVRAM variables. The other parts are in [reference.md](reference.md):

- 4.2 Session state (`SessionController`)
- 4.3 Standalone generation — `PiaService`
- 4.4 Slot modal button matrix (`SlotModal._buttons`)
- 4.5 Manage-mode action semantics
- 4.6 Slot parameter editor (`slot_params_editor.dart`)
- 4.8 Router-side script `_kWatchdogScriptTemplate` (POSIX sh, `__SLOT__` is the only placeholder)
- 4.8.1 Alert and test email layout
- 4.8.2 The shared SSH connection
- 4.8.3 The Play Store review link
- 4.10 About screen & build info
- 4.10a Edge-to-edge (Android 15+)
- 4.10b Dialogs that contain fields
- 4.11 Errors, logging, clipboard
- 4.12 Security posture (as implemented)
- 4.13 Firmware detection & the stock branch
- 4.14 Device assignment

### 4.1 Navigation & destinations

| `AppDestination` | `routeName` | `title` | On main menu? | In drawer? |
| --- | --- | --- | --- | --- |
| `menu` | `main_menu` | Main menu | — (is the menu) | yes, as **HOME** |
| `standalone` | `standalone` | STANDALONE | yes | yes |
| `manageRouter` | `manage_router` | MANAGE | yes | yes |
| `watchdog` | `watchdog` | WATCHDOG | yes | yes |
| `deviceAssignment` | `device_assignment` | DEVICES | yes | yes |
| `routerLog` | `router_log` | ROUTER LOG | yes | yes |
| `log` | `log` | APP LOG | yes | yes |
| `settings` | `settings` | SETTINGS | yes | yes |
| `about` | `about` | ABOUT | yes | yes |

- **Every destination is on the main menu as well as in the drawer.** Decided 2026-09-13. SETTINGS, ROUTER LOG and ABOUT used to be drawer-only, on the grounds that an uninstall is not something to offer on the way in; the decision now is that nothing should need the hamburger to be found. The menu builds its buttons from `AppDrawer.destinations`, so the two cannot drift. `SettingsScreen` holds everything that REMOVES something - the router uninstall, REMOVE CACHED PIA CERT, REMOVE CACHED PIA SERVERS and FORGET ROUTER IP, the cert and the address there rather than on ABOUT, which is a page people open to read.
- **Menu and drawer labels are identical: the destination titles, in capitals, with no footnote markers.** The superscripts for "requires SSH connectivity to an ASUS router" and "stock firmware only", and the two footnotes under the buttons, were removed 2026-09-13.
- Menu also has `EXIT` (`Key('menu_close_app')`); drawer also has `EXIT` (`Key('drawer_close_app')`). On iOS both read CLEAR (ID-394): the same `wipeAll`, then `popUntil` the main menu instead of `SystemNavigator.pop`, which iOS ignores.
- Navigation **pushes** (`navigateToDestination`) — the stack grows deliberately so back can retrace.
- Active destination is `kHighlight` (teal) via `ListTile.selectedColor`.
- **`RouterSlotsScreen` IS the slot list once it has connected - it does not push one.** The connect form and the list are two states of one screen, the way the device assignment screen works, so the back button leaves for the menu instead of returning to a spent login form. Neither navigates at all, so there is no extra route to name, to observe, or to go back to. `SlotModal` still pushes `WatchdogDialog` as a page, with `settings.name` set to the watchdog destination so `DestinationObserver` keeps the drawer highlighting it - an unrecognised name silently resets that to the menu.
- Neither calls `enterModal`/`exitModal`: `modalDepth` says something is stacked OVER a screen, and these are screens.
- **A router screen that will reconnect on its own NEVER renders its login form.** All three set an `_autoConnecting` flag synchronously in `didChangeDependencies`, so the first frame shows `ReconnectingBody` instead; the flag clears in the same `finally` that clears the connect spinner, which is the point at which a failure means the form is genuinely needed. Rendering the form during a reconnect asks for credentials the app already holds and offers fields that are about to be replaced.
- **HOUSE STYLE: one control, one size, on every screen.** `HOME` is pinned at the bottom EVERYWHERE, sharing that row with `HELP` in equal halves, HELP at the left, 12 apart (ID-808, Andrew 2026-12-03, which replaced HOME full width with HELP a line of its own above it), including on screens whose body is capped by `maxContentWidth` - the cap is for content, not for chrome. A control that changes size between screens reads as an accident even when each screen looks fine on its own. Wherever HELP was a full-width line above another bottom button it shares that button's row the same way: CANCEL in the slot editor and the watchdog form, NOT NOW on the paywall. Where HELP is alone at the foot, the licences page and the region picker, it stays full width.
  - **Explanation text on the DNS screens** (ID-789, Andrew 2026-11-30): grey (`kMuted`) at 12 on DNS SETTINGS, where you set things, like the rest of the app; the house teal (`kHighlight`) at 12 on DNS PATHS and DNS STATUS, which only report, with their lead sentences white at 13 and their config boxes at 11. ARCHITECTURE.md 13.2 has it.
  - **The three LOG screens are the deliberate exception**: each carries a row of three bordered equal-width buttons, so no single button can be full width there. `COPY REFRESH HOME` on the router log, `COPY CLEAR HOME` on the app log, `COPY CLEAR CLOSE` on the watchdog log - the last closes because it is pushed from the slot list rather than reached from the menu. Do not "fix" any of them back.
  - All three also open scrolled to the NEWEST entry. The reason anyone opens a log is to see what just happened; opening at the top means scrolling past a session to reach it.
- **HOUSE STYLE: every button is bordered and unfilled, with the border and the label in ONE colour.** Decided 2026-09-13. One button is the exception: **HELP has the house teal border with its peach label** (`kHelpColour`), everywhere, screens and pop-ups (ID-808, Andrew 2026-12-03), through `HelpButton` and `logHelpButton`, which pass `borderColour`; nothing else passes one. **A pop-up's buttons, HELP first, are spaced evenly and centred**, wrapping to a second centred row on a narrow phone (`dialogButtons`, ID-810). One screen is exempt and nothing else is: the **paywall** keeps its filled purchase button and its borderless restore and NOT NOW links, because it is the one screen built to sell rather than to operate. Do not "fix" that exemption, and do not add a fill anywhere else. The **main menu** was exempt until ID-031 and now follows the style in a row layout of its own: each row has a `kBg` fill - the screen colour, so it reads as unfilled - with a teal border and label, and EXIT is red.
  - **Colour is the button's role, not its screen.** Teal (`kHighlight`) for an action. Red (`kError`) for anything that destroys, removes, discards, reboots or exits. Grey (`kMuted`) for a way out that changes nothing: CANCEL, CLOSE, NOT NOW.
  - **Disabled is `kHint` for both border and label.** A greyed-out action must never look like a live CANCEL, which is why disabled is darker than the dismiss grey rather than the same colour.
  - **Labels are upper case.** Actions on a screen are full width; actions in a dialog keep their label's width.
  - **A picker is a button.** Device assignment's per-device selector is grey-bordered, and amber when it holds a staged change that has not been applied.
  - **A button beside a heading is `AppButton(compact: true)`** (DEVICES' REFRESH at the right of its pinned heading, ID-965; the only one): the same colour, upper case and border as any other, with 10 and 14 of padding so it does not outgrow the 12-pixel heading.
  - **State-driven pairs follow their state.** Device assignment's DISCARD is red and APPLY teal while changes are pending; with nothing pending both are grey and disabled rather than hidden.
  - **Nobody styles a button by hand.** Buttons are `AppButton` (`widgets/app_button.dart`). Controls with a layout of their own - HOME, the log button row, the settings rows - keep that layout but take their colour from `AppButton.tint`, so a new screen cannot drift from this.
- **Screens that were 480-wide cards pass `AppScaffold(maxContentWidth: kFormMaxWidth)`.** Without it a slot row on a tablet sits alone at the far left of a very wide line. The cap covers the HOME button too, or it runs the full width under a narrower column. A phone is narrower than the cap and is unaffected.
- Every HOME is `AppScaffold`'s: pinned at the bottom, beside HELP in a row the full width of the screen, outside the scroll view, pushing a fresh menu. No screen builds its own.
- Exit paths (back key on menu, menu button, drawer entry) → `confirmAndExit` → `wipeAll` → `SystemNavigator.pop()`.

### 4.7 Watchdog

**Preconditions.** The watchdog runs on **both** firmwares; the firmware gate in §4.13 is what decides which path a command takes. `jq` is still required: `isJqInstalled()` checks `which jq` on Merlin and `[ -x /jffs/cfg-pia-wg/jq ]` on stock; if absent the dialog shows a red banner naming the expected path and SAVE is disabled.

**`WatchdogDialog` fields:** region (a `RegionRow` pre-filled with the slot's own region and browsable, the same row STANDALONE has), check interval (min, default 5), primary IP (8.8.8.8), secondary IP (1.1.1.1), PIA username/password (pre-filled from session, mirrored back on every exit path via `_rememberPiaCreds`), and — behind the `Enable email alerts` switch — From, To, Subject (`cfg-pia-wg alert`), SMTP server `host:port`, SMTP username/password, plus `TEST EMAIL`.

**`WatchdogConfig.validate()`** returns human-readable strings: interval > 0; both IPs required and valid IPv4; PIA username + password required; when email is on — From/To valid addresses, subject, `host:port` SMTP server, SMTP username + password.

**SAVE flow (`WatchdogDialog._save`):** jq gate and, on stock, the Download Master boot-directory gate → `validate()` → a region is required; when the watchdog is not currently enabled or the region has changed, the region is checked against PIA's list, then confirm-overwrite (when the slot is non-empty; when the region changes it says the tunnel is rebuilt on it, is down meanwhile, and assigned devices use the default connection) → WAN-ping both targets (`pingHostViaWan`, warn-only, "The settings will still be saved.") → `deployWatchdog(cfg, desc)` → if the slot was empty, `enableVpnSlot` → pop.

**`RouterWatchdog.deployWatchdog` — the order is load-bearing:**

1. `enableJffsScripts` (Merlin: `jffs2_scripts=1`, `jffs2_on=1`; stock: `mkdir -p /jffs/cfg-pia-wg`)
2. `_writeWatchdogNvram` (per-slot `wgcN_wd_*` + global PIA creds + optional `wgcN_desc`) + commit
3. `enableVpnSlot` — with `alreadyUp` when the slot's interface is up and the deploy keeps its region (both read before step 2 rewrites `wgcN_desc`): the enable flags and the clientlist row are still written, but no service call is made, because stock's `restart_vpnc` rebuilds VPN routing for every tunnel. A changed region is a rebuild instead: before step 2, `_clearForRebuild` stops a running tunnel (`RouterSlotService.disableSlot`, which waits for the interface to go) and blanks `priv`, `ppub` and `ep_addr` so nothing can bring the old server back; `enableVpnSlot(rebuilding: true)` then takes the full enable without waiting for an interface, and step 7's deploy run finds no working tunnel and builds one on the new region - the empty-slot shortcut's path. Without it the old server kept running under the new name (2026-09-14), because the deploy run leaves a tunnel with a recent handshake alone and a restart reloads the old keys.
4. heredoc-write `/jffs/cfg-pia-wg/watchdog_wgcN.sh` (`watchdogScriptPath`, 30 s timeout) + `chmod +x`
5. `cru a watchdog_wgcN "*/M * * * *" …` and `cru a watchdog_log_rotate_wgcN "0 0 * * *" …`
6. `_ensureServicesStart` — Merlin: recreate `/jffs/scripts/services-start` if absent, strip prior entries for this slot, append both `cru` lines. Stock: back up the original `S50downloadmaster` once, rewrite its REPLACEMENT block with both `cru` lines, stub out `S50asuslighttpd`, then run `S50downloadmaster start` to install the entries now
7. run the script once immediately — deliberate: a failure lands in the router log now instead of at the next cron tick. The dialog must NOT enable the slot again afterwards; step 3 already did, and a second enable bounces the tunnel this run just established.

**`stopWatchdog`:** `cru d` both jobs, `rm` the script, `_removeCronPersistence` (Merlin: strip the `services-start` lines; stock: rewrite the `S50downloadmaster` block without this slot, keeping the file; `chmod 700` on both), `rm` `/tmp/watchdog_wgcN.log{,.old}`, `/tmp/watchdog_unsent_wgcN`, `/tmp/watchdog_last_ping_success_wgcN`, `/tmp/watchdog_backoff_wgcN`, `nvram unset` all 10 `wgcN_wd_*` keys, commit, then `_disableVpnSlot`. JFFS is left enabled. The **global** `cfg_pia_wg_user` / `cfg_pia_wg_password` are unset **only when no other slot still has a watchdog cron entry** (`_otherWatchdogsRemain`) — with concurrent watchdogs, clearing them early leaves the survivor unable to authenticate with PIA at its next renegotiation.

**`disableWatchdog` vs `stopWatchdog`:** DISABLE is schedule-only — `cru d` both jobs and drop the boot-persistence lines (`_removeCronPersistence`, shared with `stopWatchdog`); the script, the `wgcN_wd_*` settings and the running tunnel all stay. `enableWatchdog` puts the schedule back, reading the interval from `wgcN_wd_check_interval` on the router rather than taking it as an argument, and throwing if nothing is stored. `SlotInfo.watchdogConfigured` (that key being non-empty) is what lights the watchdog ENABLE button; `watchdogActive` (the cron entry) lights DISABLE.

**`getWatchdogStatus`:** enabled ⇔ cron entry **and** `wgcN_enable==1` **and** `wgcN` in `wg show interfaces`. `lastSuccessfulPing` parsed from `/tmp/watchdog_last_ping_success_wgcN`.

**BusyBox has no `comm`, no `diff` and no `seq`** - both confirmed 2026-09-08, `-sh: comm: not found`. To compare two sorted lists use `grep -vxF -f b.txt a.txt` in both directions; to count, use `i=0; while [ $i -lt N ]; do ...; i=$((i+1)); done` rather than a `seq` loop; for an NVRAM list, split records with `tr '<' '\n'` first so the comparison is per record rather than per line. Add it to the list of things that are simply absent on this shell alongside `command -v` and `find -type f`. **`sh` over SSH is not the shell on stock** (2026-09-30): the remote PATH finds `/usr/sbin/sh`, a link to `/bin/memaccess`, a Broadcom memory tool, so `ssh router "sh x.sh"` prints "Address ... is invalid"; run `/bin/sh`. Also absent on stock: `timeout`, `uniq`, `logread` (read `/tmp/syslog.log`), `scp` (copy with `ssh router "cat > /jffs/cfg-pia-wg/f" < f`, or Andrew pastes into `vi`), `sha256sum`, `hexdump`, `od`, `xxd`, `base64`, and `tee`, whose pipe kills a script at its first output by SIGPIPE before its EXIT trap runs (write to a file and `cat` it). `usleep`, `sort`, `awk` and `cmp` exist; count in awk rather than `sort | uniq -c`. Stock's curl refuses a host given as an address (ARCHITECTURE 2, row 7). `scripts/check-bash-rules.sh` denies a router command using any of these (ID-855). **BusyBox syslogd truncates a long `logger` message.** `_logRouter` goes through `buildLoggerCommand`, which splits at `kSyslogChunkChars` (200) into `(n/total)`-prefixed parts joined with `;` - one SSH call, nothing lost. Never hand `logger` an unbounded diagnostic. **BusyBox `nc` on stock takes no options** - it is `nc IPADDR PORT` and nothing else, so `nc -w 5 host port` exits on a usage error. Never use it as a reachability probe; `openssl s_client -connect` is the portable answer and reports why it failed. **`testEmail`:** returns `Future<bool>` (true = the mailer exited 0) and sends every diagnostic to the app log as well as the router syslog, marked `isError`. The dialog raises a dismissible warning on false. Never tell the user to go and read the router log - they are holding a phone. Writes `/tmp/mail.txt`, runs BusyBox `sendmail -H "exec openssl s_client -quiet -tls1_3 -CAfile /etc/ssl/certs/ca-certificates.crt -verify_return_error -connect host:port"` on Merlin and `mailsend-go` on stock. On non-zero exit it reports two diagnostic layers - the mailer's stderr (`tail -20`, the error is the *last* thing said) and an `openssl s_client` probe - to **both** logs. SMTP port defaults to **465** when unparseable.

### 4.9 NVRAM variables

**Per-slot WireGuard (`kSlotNvramKeys` in `router_slot_service.dart`) - `wgcN_` prefix, N = 1..5:**

```text
addr  alive  desc  dns  enable  enforce  ep_addr  ep_addr_r  ep_port
fw  mtu  nat  ppub  priv  psk  rip  aips
```

What each one means to the firmware is in [ARCHITECTURE.md, Field reference](../ARCHITECTURE.md#field-reference), which is the authority and the version a user reads. Only what the APP does with them belongs here:

- **Four are read-only** in `SlotParamsEditor`: `enable` (ENABLE and DISABLE own it), `ep_addr_r` and `rip` (the firmware fills them in) and `psk` (PIA does not use one). Ten text fields and three switches are editable, and SAVE stays disabled until all ten text fields are non-empty.
- **`desc` is `pia-` + the PIA region id** (`pia-aus_melbourne`). The prefix is what marks a VPN as this app's among any others on the router, and the watchdog re-reads the region from it on every reconfigure - so a slot renamed by hand can no longer be rebuilt.
- **Three are Merlin-only** (`kMerlinOnlySlotKeys`): `enforce`, `fw`, `rip`. Writing them on stock creates keys nothing reads, and DELETE does not clean them up.

**Per-slot watchdog (`WatchdogConfig.toNvram`) — `wgcN_wd_` prefix:** `check_interval`, `primary_ip`, `secondary_ip`, `email_enabled`, `email_from`, `email_to`, `email_subject`, `email_lang` (ID-1051), `smtp_server`, `smtp_user`, `smtp_pass`.

`wd_primary_ip` / `wd_secondary_ip` are **shared**: written by `RouterSlotService.writeWatchdogPingTargets` during manage-ENABLE, read by both the ENABLE check and the router script, and unset by both `deleteSlot` and `stopWatchdog`.

**Global (not slot-scoped):** `cfg_pia_wg_user`, `cfg_pia_wg_password` — plaintext PIA credentials shared by every slot's watchdog. `cfg_pia_wg_sdate` (`yyyy-mm-dd` the app first configured this router), `cfg_pia_wg_reconfig_ok` and `cfg_pia_wg_reconfig_fail` — lifetime re-configuration counters across all slots, reported in the HISTORY section of every alert email. The three are seeded together by whichever of a watchdog deploy or a test email happens first (`kSeedCountersCommand`) and incremented by the router script's `bump()`, which commits once per alert — never per check, because `nvram commit` writes flash. Also read: `3rd-party` (firmware detection), `jffs2_scripts`, `jffs2_on` (Merlin only), `vpnc_clientlist` (stock only), and for email bodies `ddns_hostname_x`, `lan_hostname`, `lan_ipaddr`, `productid`, `buildno`, `extendno`.

**Stock `vpnc_clientlist`.** The schema, the field numbering and the three different numbers that name one profile are in [ARCHITECTURE.md, Stock `vpnc_clientlist`](../ARCHITECTURE.md#stock-vpnc-clientlist). What the app writes into a record it creates: the region id at field 1, `WireGuard` at field 2, the slot number at field 3, the active state at field 6 (ENABLE / DISABLE / CREATE all write it), `10 - slot` at field 7 and `Web` at field 12. **Fields 4, 5 and 8-11 are left empty when creating and preserved byte-for-byte when updating** - the app must never assume it knows what a field it does not understand is for. Field 7 is the number the `vpncN_*` runtime keys are indexed by, so wgc1 leaves `vpnc9_*` behind.

Modelled by `VpncRecord` + `parseVpncClientlist` / `serialiseVpncClientlist` / `buildVpncRecord` / `upsertVpncRecord` / `removeVpncRecord` in `router_slot_service.dart` (all pure).

**`wgcN_desc` on stock** is not a real firmware field. The app writes it anyway as a key of its own, mirroring `vpnc_clientlist` index 0, because the router-side watchdog script needs the region name from a bare `nvram get` — the same practice already used for the invented `wgcN_wd_*` keys. Both copies are kept in step by `createConfigToSlot` and `writeSlotParams`.
