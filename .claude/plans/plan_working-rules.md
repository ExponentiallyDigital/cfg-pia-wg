# Plan: working rules from the session review of 29 December 2026

The fourth review of that day added two items, which Andrew agreed to ("Agreed to 1-4", then "Yes, "go" on all 4"): ID-1333, a hook that refuses a background command whose job's result would be lost, and ID-1334, the two rules in CONTEXT.md 1.0.4 about questions on a text and about what fits a screen. What went wrong is in `.claude/testing/reviews/2026-12-29_session-review-636-fourth.md`. The hook judges only commands started in the background: in the foreground Claude reads the output itself.

The six items this covers were chosen by Andrew on 2026-12-29. Where each stands is in its own lines in BACKLOG.md or CHANGELOG.md, not here.

## 1. Building starts only on Andrew's go

**Why:** on 2026-12-29 Claude asked whether to start, Andrew answered "Translated wording is also pre-approved", and Claude started. The same mistake was made on 2026-10-01, and the rule was only in Claude's memory.

- The first step of building an item is moving it to CHANGELOG.md. `scripts/work_item.py` refuses that step, by `move`, `close` or `partly`, without `--go "his words"`. `add --to block`, for work found and done in the same pass, names the item whose go it falls under.
- The words must be in a message Andrew sent in this session, read from the session's transcript with what `scripts/correction-words.sh` already has for telling his words from a hook's. They must hold a word that means go: go, build, implement, make, start, do.
- A plain "yes" counts only when the question before it asked for the go and nothing else.
- CONTEXT.md 1.0.4 gets the rule, with: an approval of wording, translations or scope is not a go, and the two are asked for as separate questions. The memory note is then deleted, since the tracked copy wins.
- An item closed without anything being built, such as one closed from the records, says so with `--not-built` in place of `--go`.

**It can't see** code changed before the item is moved. CHANGE-PROCESS.md section 1 already asks for the move with the first edit, and a hook asks about it after each one.

## 2. The root cause comes first, and Andrew is asked before the search

**Why:** cut-off text was fixed in two pop-ups (ID-1303) when the cause was in the pop-up they all share (ID-1304). The privacy page was corrected about the iPhone's Keychain and README section 10 was not (ID-1273). A line written when an item closes comes too late: the patch has been made by then.

When a fault is found, and before anything is fixed, Claude tells Andrew:

1. the root cause, and what shows it
2. where else in the code, the scripts and the documents the same cause could apply, and why
3. a question: may Claude search those places?

After the search, Claude shows what it found and proposes one fix for the cause, wherever it applies. If the cause can't apply anywhere else, Claude says why and doesn't ask.

- The rule replaces "A fault that is reported is looked for everywhere before it is called fixed" in CONTEXT.md 1.0.3.
- `work_item.py` refuses to start a BUG or a FIX, which is the step in section 1 above, unless its plan has a section headed "Root cause" and one headed "Where else". The second holds Andrew's answer and what the search found, or why the cause can't apply elsewhere.
- A document that is corrected because it was wrong is treated the same way.

## 3. Read what we have before asking for a test

**Why:** a router test was written into ID-1283 for something measured in September and December. Three Merlin items waited for a router and were settled on 2026-12-29 from the files.

- Before an item asks for a test, or is left waiting for a router, a device or a person, Claude reads ARCHITECTURE.md, ROUTER-DNS.md, TESTING.md and the measurements and run sheets under `.claude/testing/` on its subject. On Merlin, that includes Merlin's source in WSL.
- The item's `Known:` line names what was read and what it settles. Only what is left is asked for.
- The step goes in CHANGE-PROCESS.md section 3, beside the `Known:` line, since that is where an item is written.

## 4. Lines that are clear and concise (ID-1296)

CHANGE-PROCESS.md section 8 step 2, for a store note, and section 3, for the first line of a work item: the line says what someone gets from it, in plain words and as few as it needs. A line that needs explaining is rewritten before Andrew sees it.

## 5. The read-back hook

Its own section is "ID-1310" below. Its tests get a displayed script, which passes, and the same script run, which is still refused.

## ID-1310: the read-back hook, and the others that read a command

### Root cause

`scripts/check-read-back.sh` takes every word of a command that ends in `.py`, `.sh` or `.ps1` for a script being run. It never asks what the command does with it, so displaying a script is judged as running it. Seen twice: `cat` of one on 2026-12-28, and `sed -n` on 2026-12-29.

### Where else

- Andrew's answer: yes, search the other hooks, and fix what is found in this build (2026-12-29).

All of the hooks were read. Three others judge a command by words found anywhere in it:

| Hook | What it did | Now |
| --- | --- | --- |
| `check-bash-rules.sh` | A search for the words of a commit, a push, a formatter run, a watcher or a store workflow could count as doing it | Reads only what the command runs |
| `check-docs-read.sh` | The words "git commit" anywhere asked for CHANGE-PROCESS.md to be read | The same |
| `check-records-current.sh` | The same words in a search counted as a release step at the end of a turn | The same |

`check-release-driven.sh` had this fault and was put right on 2026-12-20 (ID-956). The rest read a file's path or the conversation, not a command. The rules on heredocs, on Git Bash paths and on reaching the router stay as they were: they are about the text itself, or guard the router.

The fix is one for all four: `scripts/command-lib.sh` takes out of a command the parts that only show, search, list or copy. When it can't be sure, it leaves the part in.

## 6. A check of only the screens that changed

**Why:** after a change to two pop-ups, every screen was checked in every language at four widths. That check doesn't open those pop-ups. The iPhone tests were run for a wording change.

- A new script takes the names of screens or pop-ups and checks only those, in all twelve languages at 320, 360 and 412, for cut-off text and missing characters. It stops when a name matches nothing, so a mistyped name can't pass.
- `scripts/full-test.sh` keeps the check of every screen, once before a commit. It leaves it out, and says so, when nothing that draws a screen has changed since that check last passed: `lib/`, the packages, the fonts and the picture test itself.
- CONTEXT.md 1.0.6: the iPhone tests run once, just before a commit. They run earlier only for a change to `ios/` or to code that only the iPhone uses.

## Log

- 2026-12-29: plan written from the review and Andrew's changes to three of its proposals. Nothing is built.
- 2026-12-29: built. The fault in section 5 was in three other hooks too. The screen check takes the names of pictures, or `popups`, `confirm_popups` or `settings_popups`; four screens and two pop-ups in every language took 63 seconds.
