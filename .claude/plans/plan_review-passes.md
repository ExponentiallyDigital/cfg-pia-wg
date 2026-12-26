# Plan: the testing and review passes (ID-1154, ID-1155, ID-1156, ID-1157, ID-1150, ID-1151)

Where each item stands is its `Now:` line in BACKLOG.md, not here. These only read the project or work on a copy, and report before anything is fixed.

- **ID-1154, faults in the safety code.** One fault at a time in a copy of the guard and watchdog scripts, such as a rule left out or a condition reversed, running the tests that cover that part. A fault no test catches is listed.
- **ID-1155, a bad day.** The script tests' stand-in router (`test/watchdog_harness.dart`): a garbled PIA answer, a write that fails, a run killed partway, a wrong clock, and a save during a rebuild. For the last: `deployWatchdog` deletes `/tmp/watchdog_backoff_wgcN` before its own run, and nothing looks for a run already going (read on 2026-12-26, not reproduced). The diagram of a run in ARCHITECTURE also leaves out the wait for the clock.
- **ID-1156, first-time users.** A separate reader for each language, given only the quick start and README.
- **ID-1157, claims.** README, store listings and HELP, claim by claim, each with the code or test behind it.
- **ID-1150, translations.** A separate reader for each language against the English: safety warnings and email strings first.

## What can run early (agreed 2026-12-26)

- ID-1154 and ID-1155 only read or work on copies, so they run alongside the fixes, and any fault is fixed before the code is frozen.
- ID-1152 only reads, so it runs early too.
- The mock-ups for the screen changes, and the wording Andrew has to approve, are prepared first, so they wait for him rather than holding work up.

## ID-1154: what was run on 2026-12-26

One fault at a time in a copy of the project: a condition reversed, an `&&` swapped for `||`, or an action line taken out.

- Guard: all 39 faults the method finds. One got through, the weekend window of the filter's timetable, and has a test now.
- Watchdog: 30 of 284 possible faults, spread evenly. Nine got through. Five have tests (`watchdog_fault_gaps_test.dart`). Four are recorded with no test: the NVRAM read's timer loop (`&&` to `||`) and the `kill -9` of a hung resolver probe leave a process behind and change nothing the script does; the `sleep 2` in the handshake wait is time only, and the tests stub `sleep`; the SMTP probe's temporary file is removed by a path the tests reach only with a real `openssl s_client`.

The other 254 watchdog faults were not tried.

## ID-1151: the security review

- Run once the code is final, over the whole of build 632, not only the changes.
- The `codecheck` skill: reviewers hunt by kind of weakness, then other reviewers try to disprove each finding, and what survives is scored.
- It reads a frozen copy of the committed or staged code outside the project, so edits don't change what is being read, and it contacts no router or network host.
- The report goes in `.claude/testing/`, which git ignores, as the earlier two reports are. Findings become work items only when Andrew sequences them, and none is fixed without a go.
