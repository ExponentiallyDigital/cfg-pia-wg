# Plan: shorter, current rules (ID-1153)

Where it stands is ID-1153's `Now:` line or closing line, not here. Nothing below is removed or rewritten until Andrew agrees.

## Measured on 2026-12-26

`CLAUDE.md` is 11,600 bytes. `.claude/CONTEXT.md` is 190,700: section 1 (working agreements) 72,000, section 2 1,500, section 3 (file map) 30,000 and section 4 (feature reference) 87,000. Section 1 is read again after every summary of a long session.

## A. Out of date

| Where | Says | Is | Proposed |
| --- | --- | --- | --- |
| CONTEXT 1, first bullet | 115 test files, 69 of them in `test/unit/` | 291: 228 unit, 20 widgets, 17 screens, 7 release, 19 top level | drop the counts; say where tests live |
| CONTEXT 2 | eight destinations plus EXIT | ten plus EXIT | name none, point at `AppDestination` |
| CONTEXT 3, heading | 61 files | 96 | drop the count |
| CONTEXT 3 | a row for each file | 27 files have no row, among them every DNS, network and widget file | see C |
| CONTEXT 3, `session_controller.dart` | `AppDestination` has 9 values | 11 | drop the count |
| CONTEXT 4, conventions table | format on save through Dart-Code | section 1 forbids the formatter on any tracked file (ID-863) | delete the clause |

## B. Said twice or more

Each is one rule written in two or three places. Proposed: keep it where the check that enforces it points, and leave one line elsewhere.

| Rule | Where it is |
| --- | --- |
| Commit only when asked, subject line only, no attribution trailer | CLAUDE.md, CONTEXT 1 (two bullets), CHANGE-PROCESS 8 |
| Markdown is never hard-wrapped | CLAUDE.md, CONTEXT 1, CONTEXT 4 conventions |
| A release is driven to the end | CLAUDE.md (one long bullet), CONTEXT 1 (one long bullet), BUILDING 2.1.10 |
| No Dart or Python in a heredoc | CLAUDE.md, CONTEXT 1; the hook's own message says it |
| Record router changes in the app log and the router log | CONTEXT 1, CHANGE-PROCESS 3 |

## C. A test or a hook already enforces it

CONTEXT 1.1 already says a rung 3 check replaces its sentence with a one-line pointer. These sentences still carry their incident in full, and each names a check that fails on the fault: LAN identifiers and private names; no network in tests; duplicated lines; seven parameters; the formatter hook; `sed -i`; pushing with changes unstaged; build dates; shell scripts parsing; stray files in the root; the read-back hook; saved files named in SECURITY.md; an English word on a screen; translated labels; escaped Dart constants; the house style read hook; the review offer hook; the release-driven hook; the docs-read hook. Proposed: one table, "Checked for you", with the rule in a line and the check's name, and the incidents moved word for word to a `lessons` file that isn't read at every start.

## D. Sections 3 and 4

117,000 bytes describing the code, much of it also in ARCHITECTURE. Proposed: section 3 becomes a map of one line a file, without history, and section 4 keeps only what an agent can't learn from ARCHITECTURE or the code in a minute. CONTEXT's own rule that it is updated with every change stays.

## What it would save

Sections 1 to 4 as proposed would be about 70,000 bytes against 190,000, and section 1 about 25,000 against 72,000 (an estimate from the sizes above, not from a rewrite).

## Recommended order

A first, since wrong statements mislead. Then C, which gives the largest saving in what is re-read. B and D after.
