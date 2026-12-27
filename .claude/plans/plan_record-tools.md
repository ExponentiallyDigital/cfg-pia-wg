# Plan: a work item tool and a failure count (ID-1220, ID-1221)

## ID-1220: the work item tool

On 26 December most throwaway scripts only added, moved, closed or updated work items, each written from memory of the file. The full test then caught their mistakes late: three items with no `Known:` line, and a `Partly done` line naming three remainders.

`scripts/work_item.py`, with tests, doing what CHANGE-PROCESS.md says:

- `add`: the next free ID across BACKLOG.md and CHANGELOG.md, into a named section, at a named place.
- `move`: within BACKLOG.md, or to the bottom of CHANGELOG.md's newest block.
- `close` and `partly`: the `Closed` or `Partly done` line, with one remainder that exists.
- `now`: replaces the `Now:` line.

It refuses a line of more than two sentences, a `DoD:` without a `Known:`, and bold. It keeps the file's line endings and reads the file back before saying it was written (`scripts/check-read-back.sh`).

The checks it must agree with: `changelog_ids_test.dart`, `work_item_length_test.dart`, `known_line_test.dart`, `closing_lines_test.dart`.

Andrew edits BACKLOG.md himself, so it reads the file fresh every time and never rewrites more than the item it was asked about.

## ID-1223: status lines that go stale

Twice on 26 December the record fell behind: wording approvals had closed no item, a closed line still said wording awaited approval, three pieces of unfinished work and one upload of Andrew's had no item. ID-1189 added the rule that his answers and actions are written in the same turn, with no check.

A `Stop` hook, beside `scripts/check-changelog-current.sh`: after a turn that committed, ran a release step, or followed an answer of Andrew's, with BACKLOG.md unchanged, list the open items' `Now:` lines so each is read against what just happened. It can't judge whether a line is wrong, only put it in front of me. The work item tool (ID-1220) gives it the list.

## ID-1226: corrections and where they went

On 26 December corrections were captured as they came, in rules, items, memory notes and the log, with no list to check against. Asked whether everything was noted, Claude said "most" and could not say what was not until Andrew asked, and four turned out to have nothing that would stop them recurring.

Each correction gets a line in the failures log as it happens, in one fixed form: `CORRECTION: <what> -> <where captured>`, where the capture is a CONTEXT rule, a work item ID or a hook. A `Stop` hook refuses to end a turn while such a line names none. The count script (ID-1221) lists them for the review.

`scripts/check-review-offered.sh` (ID-913) already spots a correction from its wording, so the same hook can ask for the line. That is a net and can miss a politely worded one, which this doesn't fix.

## ID-1221: the failure count

The log is `.claude/testing/failures.log`, written by `scripts/log-failure.sh`. The script sorts every entry into one kind, checks that the kinds add up to the whole, and prints each kind's count by day.

The kinds and counts at 209 entries, 19 to 26 December:

| Count | Kind |
| --- | --- |
| 48 | Another command that exited with an error |
| 40 | Python or Dart in a shell heredoc, refused |
| 26 | Rules not re-read after a summary, refused |
| 24 | Written by hand |
| 14 | SSH, the MacBook or signing |
| 13 | Commit or push without a fresh test or analysis, refused |
| 9 | `sed -i` or the formatter |
| 8 | A script's anchor did not match |
| 7 | A malformed tool call |
| 7 | An edit that did not match the file |
| 6 | A command the router does not have, refused |
| 4 | A write claimed without reading it back, refused |
| 3 | A file too big, or a tool missing |

Each is matched on the entry's text: "in a bash heredoc", "has not been read in this conversation", "run the full flutter test", "Router (ID-855)", "String to replace not found", "Traceback", and so on.

## Not covered

A failure that raises no error is only there if it was added by hand.
