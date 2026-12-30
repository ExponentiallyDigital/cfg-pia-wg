# CHANGE-PROCESS.md

How work items are written, sequenced, moved and committed. [BACKLOG.md](BACKLOG.md) and [CHANGELOG.md](CHANGELOG.md) hold work items and nothing else; every rule about them lives here. Both open with a line telling the reader to read this file first, and `test/unit/change_process_test.dart` fails if either loses it.

- [1. Where a work item lives](#1-where-a-work-item-lives)
- [2. Prefix codes](#2-prefix-codes)
- [3. Writing a work item](#3-writing-a-work-item)
- [4. Unique IDs](#4-unique-ids)
- [5. Triage](#5-triage)
- [6. Moving a work item](#6-moving-a-work-item)
- [7. Release blocks](#7-release-blocks)
- [8. Committing](#8-committing)
- [9. The route of a work item](#9-the-route-of-a-work-item)

---

## 1. Where a work item lives

A work item is either not done or done. BACKLOG.md holds what is not done. CHANGELOG.md holds what is done.

| Where | What it holds |
| --- | --- |
| BACKLOG.md, 1. Current Release - planned work | The work planned for the release being built, in the order it is to be done, and not yet built |
| BACKLOG.md, 2. Blocked - waiting on something | Work for this release that waits on someone or something outside the project |
| BACKLOG.md, 3. Next Release - planned work | The work planned for the release after, not yet built, which may not have been sequenced yet |
| BACKLOG.md, 4.1 Unconfirmed BUGs | A bug nobody has reproduced. Unverified bugs live here, never in CHANGELOG.md |
| BACKLOG.md, 4.2 FTR - future implementation | Longer term work, not yet scheduled to a release |
| BACKLOG.md, 5. New work items | Items Andrew has just noted, unsequenced and often without an ID, until they are triaged |
| CHANGELOG.md, 1. Implemented | Every release and the work items completed in it |

**When Andrew says to "sequence" the backlog, he means: put it in the best order for Claude to build it** (Andrew, 2026-12-27). What other items depend on goes first, items that touch the same files go together, and an item that is waiting on someone else goes after those that can be started now. It means the order only: nothing is started, and the reply gives the new order.

Current Release and Next Release are sequenced in descending relative importance, which is the intended implementation sequence, until Andrew asks for them to be sequenced as above. Work items in Next Release may not have been sequenced: review and agree the sequence before moving any item to Current Release. Current Release opens with its release plan, under the section's heading, so that Andrew and Claude both see what is intended: a line saying which build it is and what it is for, then numbered steps, as set out below (Andrew, 2026-12-31, ID-1355). It has no headings: `####` headings marked the commits until build 626, and `scripts/work_item.py` ends a section at a heading, so the items under one are missed. A group of items in Next Release that depend on something can open with an introduction, for example `Work items for the **next** release (requires Merlin to be swapped out for STOCK firmware):`. The release plan and such an introduction are the only prose allowed in these sections.

**The release plan** holds what we intend to do, so that nothing is forgotten or missed (Andrew, 2026-12-31, ID-1356):

```text
Release plan for build 638. <What it is for, in a sentence or two.>

1. Andrew: decide, before building starts.
   - A. ID-1345: what starts the early iPhone build? Recommended: our release script. Answer: as recommended
   - Need, PC: on and awake for steps 2 and 3. Answer: agreed
   - Need, router: not needed, so no access over SSH. Answer: agreed
   - Done
2. Claude: build, in this order: ID-1353 (the six pictures), ID-1354 (...).
   - WIP
3. Claude: test ...
   - To do
```

- **Each step starts with whose turn it is,** Claude or Andrew. The build step names the items in the order they are built, and the others say where the work stops for Andrew and what waits for his word.
- **Seven steps are always there, in this order:** decide, build, test, review, commit, release, check. Others are added between them when a release needs them.
- **Decide comes first** (Andrew, 2026-12-31, ID-1357), so that the work isn't stopped by a question that could have been asked at the start. Claude goes through four kinds every time: the scope, and what is left out if it isn't ready; choices with more than one good answer, though a purely technical one Claude settles; wording, and what Andrew wants to see before it is used; and what Claude may do alone if something fails. Each is one lettered line with a recommendation and `Answer: open`, which becomes the answer, or `decide at review`. Its detail goes in the item's plan. **Building doesn't start while an answer is open,** and an answer is not the go to build (CONTEXT.md 1.0.4).
- **The needs follow the decisions, in the same step** (Andrew, 2026-12-31, ID-1358): what has to be on, and what Claude is allowed to touch. Nine lines are always there, in this order, since one that is missing was forgotten: PC, MacBook, test devices, router, tunnels, GitHub, stores, Andrew, Claude allowance. Each says which steps it is for or `not needed`, and ends in `Answer: open` until Andrew agrees. **An approval is for that release only and for what the line says:** reading the router's log doesn't allow a tunnel to be restarted. Claude checks that a machine or a login answers just before the step that needs it, and asks Andrew only when it doesn't.
- **Check comes last:** what only a real release can show, then the items that waited for it are closed and the plan is moved.
- **One status under each step:** `To do`, `WIP`, `Waiting` (for Andrew, a store or GitHub), `Done` or `Dropped`. `Done` is written only when the real result has been read back, as for a work item's `Closed` line.
- **It is changed as it happens,** when a step starts and when it ends, and when an item is added, moved or left out.
- **It holds no times, results or status of single items.** Those are in the items and their plans, and two copies soon disagree.
- **When every step is `Done` or `Dropped`, the plan moves to its release's block in CHANGELOG.md,** whole, below the store notes and above the first item, so that Andrew can see what was planned and decided beside what was built (Andrew, 2026-12-31, ID-1357). One line is added at its end: `Finished 2027-01-02: ` and what didn't go to plan, or `as planned`. That reaches GitHub with the next build's commit, and never the published release notes, which GitHub emails to everyone who watches the repository: `tool/release_notes.dart` leaves a release plan out (ID-1359). The next release's plan then takes its place here.

`test/unit/release_plan_test.dart` fails when the plan is missing or loses this form, has a step done after one that isn't, is being built while a decision or a need is open, lacks a need, or is finished and still in BACKLOG.md, and when one in CHANGELOG.md isn't finished. `scripts/check-records-current.sh` shows the steps and their statuses, the open decisions and needs, and the open items, after a commit, a release step or Andrew's answer.

Each release block in CHANGELOG.md lists its completed work items in chronological implementation sequence, oldest first, so the most recently completed item is at the bottom of its block.

The outcome Andrew wants: anything that has been built is in CHANGELOG.md, and anything that has yet to be built is in BACKLOG.md. An item is in BACKLOG.md only while nothing for it has been built. Two rules make that so, Andrew's of 2026-11-21 (ID-644 was built into build 588 while its item sat in Next Release, so the block that shipped it had no record of it):

1. **Anything built is listed, at once.** As soon as any source code or markdown that relates to a work item is altered, that item moves to CHANGELOG.md, to "1. Implemented - chronological change history", under the current release block, whether or not the item is finished. Source code means everything under `lib/`, `test/`, `tool/`, `scripts/`, `android/`, `ios/` and `.github/`, and the files at the root that build the app (`pubspec.yaml`, `pubspec.lock`). Markdown means every `.md` file except BACKLOG.md and CHANGELOG.md, which hold the work items and are not themselves the work, and except the plan files under `.claude/plans/`. Writing or editing a plan creates no work item and moves none: the item a plan relates to names the plan file in its description, in its `Plan:` line (section 3), and if a plan is written for an item that doesn't name it yet, the name is added there. Run sheets and every other `.md` file count. The move is made with the first edit, in the same turn, not at the commit. `scripts/work_item.py` makes it only with `--go` and Andrew's words saying go, which it reads back from the session's transcript; an item closed with nothing built says `--not-built`, and work found on the way says `--under` and the item whose go it falls under (ID-1307).
2. **A partly implemented item is split, and the remainder is tracked.** The item moves to that block with what was built, and a new item in BACKLOG.md's Current Release (a new ID, with a `Now:` line) tracks the rest. The block's entry links to the new item by ID, in its closing line: `Partly done <date>: <what is built and the evidence>. Remainder: ID-NNN.` The new item's own first line says which item it continues. `test/unit/closing_lines_test.dart` fails a finished release block, from build 614 on, with an item that has neither a `Closed` line nor a `Partly done` line, or whose remainder is not an item in BACKLOG.md (ID-911, 2026-12-19, after eight items of builds 614 to 616 were committed with only a `Now:` line).

A change that relates to no item gets one first (section 4), since every change is a work item.

CHANGELOG.md's structure must not change: GitHub Actions read it. The release workflow reads the heading whose title is "Implemented - chronological change history" and every release block header below it (section 7). Text above the first release block is ignored by it.

## 2. Prefix codes

Work items use these three-letter prefixes.

| Prefix | Meaning |
| :----: | --- |
| ADD | New feature or capability added |
| ARC | Architecture, design or structure notes |
| BLD | Build process or build scripts |
| BUG | Known bug or defect |
| CFG | Configuration change |
| CHG | General change to existing behaviour |
| DEC | Design decision recorded |
| DELETE | Removal of a file, feature, or item |
| DOC | Documentation |
| FIX | Bug fix |
| FTR | Future feature, not yet scheduled to a release (BACKLOG.md only) |
| GUI | User interface change, may also appear under UI |
| INF | Informational note, points elsewhere for detail |
| MOD | Code modification or optimisation |
| NOTE | General note |
| OPS | Operational issue: hosting, an external service, infrastructure (BACKLOG.md only) |
| REL | Release process or release readiness item |
| SEC | Security related change |
| TST | Test added or updated |
| UI | User interface, element or copy level, may also appear under GUI |

## 3. Writing a work item

Work items: less is better. A work item says what is to be done, at a high level, in as few lines as it can: often its first line alone. It is not a running status, and it doesn't grow. Add a line only when it earns its place, and only these:

- `Known:` what is already recorded on the item's subject and what it settles, naming where (an ARCHITECTURE section, a TESTING id, a plan, an item ID), or "nothing recorded" after searching. Written before the `DoD:`, and required with one from ID-854 on, so a DoD isn't written against what the files already say: `test/unit/known_line_test.dart` fails without it (CONTEXT.md section 1, ID-854). A plan's "Not covered" line carries the same. **Before an item asks for a test, or is left waiting for a router, a device or a person, read what we already have on its subject:** ARCHITECTURE.md, ROUTER-DNS.md, TESTING.md, the measurements and run sheets under `.claude/testing/`, and for Merlin its source in WSL. The line names what was read and what that settles, and only what is left is asked for (Andrew, 2026-12-29, ID-1309: ID-1283 asked for a router test already done twice, and three Merlin items waited for a router that the files made unnecessary).
- `DoD:` the definition of done, when the first line doesn't make it plain. For an item that changes what the app does to the router, it names the item's two log lines, the app log's and the router's (CONTEXT.md section 1, ID-617).
- `Plan:` a link to its plan file in `.claude/plans/`, which holds the design, the decisions, the reasoning and a dated log of runs and evidence.
- `Now:` where it stands, in one line, replaced when it changes, never added to. Anything still to do is written here, never only in the plan.

Every line of a work item, the first line and each `Known:`, `DoD:`, `Plan:`, `Now:` and `Closed` line, is at most two sentences: a summary a reader understands, not a record. The detail goes to the plan file, moved there word for word and never deleted. `test/unit/work_item_length_test.dart` reads CHANGELOG.md's newest block and BACKLOG.md's Current Release and fails on a longer line, on a line that is not one of those four, and on bold (Andrew, 2026-11-22, after about 25 items grew into paragraphs).

The `Closed` line is written after the check it names has been run, never before it: ID-967's said the test passed before the test had been run (2026-12-20, ID-968). Each part of the definition of done is set beside its own evidence before the line is written, and a part with none makes the item `Partly done`: on 2026-12-26 the picture redraw was closed with its listings not yet published (ID-1141).

**A work item gets its plan file when it is written, without being asked,** wherever the work holds evidence, a measurement, a decision or a trap that its own lines can't carry: what was seen goes into the plan while it is to hand, and the item's `Plan:` line names it (Andrew, 2026-12-26, ID-1222, after fourteen items were written with what had been learned left to memory).

No bold inside work items. When an item closes, it moves to its release block with one line added: `Closed <date>: <the evidence>.` An item that is only partly built goes to the block the same way, with `Partly done <date>: <what is built and the evidence>. Remainder: ID-NNN.` instead (section 1). Release blocks before build 535 keep their older, longer form.

A work item is written for someone who was not in the session: it says what to do in plain words, and names things rather than pointing at other item numbers. On 2026-12-25 Andrew could not follow items written the night before, and one defined its work as four other numbers (ID-1124). **Its first line is clear and concise, and says what someone gets from it:** plain words, and as few as it needs. A line that needs explaining is rewritten before Andrew sees it (2026-12-29, ID-1296: he couldn't tell what ID-1283 was for).

A BUG or a FIX has a plan with two headings, "Root cause" and "Where else", before it is started; `scripts/work_item.py` refuses it without them. The first says what the cause is and what shows it. The second has a line "Andrew's answer: ..." with what the search he agreed to found, or "Can't apply elsewhere: ..." with why. A plan for more than one item puts both under a heading that starts with the item's ID (CONTEXT.md 1.0.3, ID-1308).

Before a change to a screen or popup is built, the reply or plan carries one mock-up of the whole screen, in every state it has, such as before and after the action. A layout option is offered with its widths at 320, 360 and 412 points, so it is known to fit before it is chosen (ID-1066). On 2026-12-21 the widget key popup was offered a piece and a state at a time, after a line had been placed without saying where, and took seven of Andrew's messages to settle (ID-1002).

A plan for something that will be repeated, such as another language or the other firmware, says what adding the next one takes: the files it adds, and the files it must not have to edit. Build 626 patched translated phrases into a finished English script though more languages were always intended, and build 627 replaced it (ID-1105).

A privacy or security item is not done until its check has been seen to fail. Before a SEC item, or any item that makes or changes a claim about protection, moves out of Current Release, a check that breaks the protected path must exist, and it must have been run and seen to fail with the protection broken and pass with it restored. The check goes in `scripts/check-claims.sh` wherever it can run on the router. A test that only checks command text doesn't count. This rule was added on 2026-09-30, after the watchdog's encrypted lookups (ID-076) turned out never to have worked.

## 4. Unique IDs

Every work item gets an ID, wherever it lives. Two exceptions: an item parked in BACKLOG.md's New work items stays ID-free until it is triaged (there may be IDs there if Andrew or Claude moved items back), and two kinds of line in CHANGELOG.md record what happened rather than work and take no ID: a release result, `REL: vN.N.NN (NNN) passed <date> (run N): ...`, and an old audit line, `CHG: WIP|1.1|BACKLOG ...`, which older blocks have and which is no longer written (a change to Current Release is reported in the reply, not in a file; Andrew, 2026-11-11). Anything else is a work item and gets an ID, however small, including work found and done in the same pass. Unprefixed sub-bullets stay ID-free. `test/unit/changelog_ids_test.dart` fails any other line without one, in Current Release, Next Release and the release blocks from build 553 on; builds 541 to 552 keep some ID-free items from before the test, and v0.8.77 build 447 and every earlier release keep their original ID-free form.

IDs are one number line across both files, so an ID always points to exactly one item no matter which file it lives in. Once given, an ID does not change, even when the item moves section. Closed items keep their number.

Format: `ID-NNN XXX:`, where `XXX` is the item's prefix code, placed at the start of the bullet before the prefix.

Example:

- ID-014 FIX: the watchdog passes a tunnel that handshakes but cannot resolve names...

To assign a new ID, search both CHANGELOG.md and BACKLOG.md for the highest existing `ID-NNN` and use the next number. No separate counter or log to maintain, and nothing already in either file needs to be touched or renumbered.

Search again immediately before each new ID, even within a batch, and write the item into the file before using its number anywhere else.

## 5. Triage

When asked to triage BACKLOG's new work items, work through it in this order:

1. Check for duplicates. For each item in New work items, check whether it duplicates or overlaps with anything in Current Release, Next Release, the rest of BACKLOG.md, or a release block in CHANGELOG.md. Flag any overlap found rather than silently merging or dropping it.
2. Add a unique ID to any item that does not already have one (section 4).
3. Sequence into batches. Group the work items into logical implementation batches, following the same descending-importance rule as section 1. Batches should reflect what makes sense to build and test together, not just priority order.
4. Flag anything unclear. Before moving anything, list any item where the requirement, scope, or expected behaviour needs clarification from Andrew. Wait for answers before proceeding on those specific items; the rest of the triage can continue.
5. Move agreed items to Current Release. Once Andrew confirms the batching, move the agreed work items into BACKLOG.md's Current Release, or Next Release for the one after. Take into account what is already there, resequencing existing items if the combined set changes the intended build order. Remove moved items from New work items.
6. Do not start implementing. Stop after the move and wait for Andrew to separately say to begin implementation.
7. Reference work items in conversation. When discussing work items, include the ID number and a very brief sentence that describes that item at the beginning of conversation.

## 6. Moving a work item

- A new item goes in New work items, or straight into the section that fits when its timing is known. An unreproduced bug goes in 4.1, and moves to 4.2 or to a release section once it is confirmed.
- Longer term work in 4.2 moves to Next Release when it is prioritised, and from Next Release to Current Release once the sequence is agreed with Andrew. An item is only ever planned in BACKLOG.md: the first source or markdown change for it moves it to CHANGELOG.md (section 1).
- An item moved out of Current Release because it will not make the release goes back to the top of Next Release, provided nothing for it has been built. If anything has, that part is in CHANGELOG.md already and the rest is a remainder item (below).
- When an item is completed, or closed as working as intended, it moves out of BACKLOG.md to the bottom of the current release block in CHANGELOG.md, keeping its ID, with its `Closed <date>: <the evidence>.` line (section 3). Work found and fixed in the same pass is written straight into the current release block.
- When an item is only partly implemented, it moves to the bottom of the current release block with its `Partly done` line, keeping its ID, and a new item in Current Release tracks the remainder (section 1). The new item carries the remaining part of the original's definition of done.
- An answer from Andrew, and anything that falls to him to do, is written into its item in the same turn: an approval closes or updates the item, and something only he can do gets an item then, not when he asks (ID-1189, 2026-12-26).
- Whoever edits Current Release between commits says what changed: which lines were removed, moved or reworded, and the bullet count before and after. These edits happen between commits, so git cannot show Andrew.

## 7. Release blocks

CHANGELOG.md's history is one block for each release, newest first. Each block opens with a header that has the date work began, the version, the build number, and a very brief summary in one sentence or less of what that release contains: `<date> vN.N.NN build NNN - <summary>`. Every release committed to GitHub must carry the version as `vN.N.NN` and the build as `build NNN`, a dash and the summary, then a new line and all completed work items in chronological implementation sequence.

- "Very brief" is at most 100 characters and one sentence: the header is also the commit subject, word for word. There is no prose under the header, because the ```` ```play ```` fence is the release note (CONTEXT.md section 1), but for the finished release plan below the fences (section 1). `test/unit/release_header_length_test.dart` reads the newest block once it no longer says `in progress` (Andrew, 2026-11-22: build 588's header was 292 characters, with a paragraph under it). A released header is never edited.
- Every block carries a ```` ```play ```` fence under its header: the store note, at most 500 characters (section 8, step 2). Beside it, a ```` ```play-<code> ```` fence in each other language that has a store listing, such as ```` ```play-es ```` (ID-1097).
- A block still being built carries `in progress` in place of its summary. The newest block is always in progress until its commit.

## 8. Committing

Every commit is a build. Whoever commits first checks that every changed source or markdown file is explained: `git diff --stat` against the current release block, which must list an item for each (section 1; BACKLOG.md, CHANGELOG.md and the plan files excepted). A changed file with no item means an item is missing from the block, or is still in BACKLOG.md with built work: move it to the block, or split it. Then follow these steps, in this order:

1. **Before the commit**, replace `in progress` in the current release block's header with a short summary of what the block contains, one sentence or less. The commit subject is `vN.N.NN build NNN - <that summary>`, word for word. Never commit a header that still reads `in progress`.
2. **Before the commit**, check the current release block has a ```` ```play ```` fence under its header. If it does not, write one: at most 500 characters, a `•` line for each thing a user of this build will notice, plain-language "Behind the scenes" when there is nothing they would see, and the "Full changelog" link as the last line. The note is always worded from the user's point of view, what they will see or what it protects for them rather than what was changed in the code, and its `•` lines run in descending order, the most important change first (Andrew, 2026-11-22, and again 2026-12-22). **Andrew always approves the play block before it is committed** (Andrew, 2026-12-22): show it to him word for word, each line with one sentence beside it on what a user would notice, wait for his yes, and show it again if a word of it changes; this holds when he has already asked for the commit or the release. Each line is clear and concise on its own: one that needs its sentence to be understood is rewritten before he sees it (ID-1296, after a line on 2026-12-28 was "too cryptic"). Never commit a block without one (ID-536). **Each other language's fence is approved the same way, from its back-translation into English**, which is shown beside it word for word (ID-1097). **The README and store pictures are redrawn only when Andrew explicitly says to** (2026-12-20, ID-962, replacing ID-951): don't redraw them, or ask whether to, at a commit or a release. When a change leaves a picture showing a screen the app no longer has, say so in one line of the report and leave it there. When he does say so, only the pictures of screens that changed are redrawn, by name, such as `python scripts/redraw-pictures.py 05.01 06.01`, and the others keep the build they were drawn at in their header (Andrew, 2026-12-30, ID-1350). `--all` draws the whole set, for a new language or a change to every screen. **Pictures that were redrawn are published with the next store build** (Andrew, 2026-12-21, ID-979): neither the tag run nor a promotion sends the store screenshots, so for a release whose `play-store/screenshots/` or `app-store/screenshots/` differ from the previous tag's, the release runs the **Update Google Play listing** and **Update App Store listing** workflows from `main` after the merge, the App Store one before the production promotion, whose version it creates or reuses (BUILDING.md 2.1.10 step 6), and watches both to their result. Each sends only the pictures its store doesn't have already, and says how many it kept and sent; Google Play can't put one in the middle of a set, so those after a changed one go again with it. Build 620 redrew the set on 2026-12-20 and sent none of it until Andrew asked.
   Also before the commit, run `python scripts/ci-job-times.py`, which adds the finished CI jobs' durations to `scripts/ci-data/ci-job-times.csv` (ID-1032) and each step's to `scripts/ci-data/ci-step-times.csv` (ID-1241); decisions about job limits are made from the first, and the watch scripts name a slow step from the second. It also records how every attempt of each job ended, with its machine, in `scripts/ci-data/ci-job-outcomes.csv` (ID-1248): a line that starts `FAILING MORE:` names a job that has begun to fail, and its cause is looked for before the commit goes on. The commit is refused until the cause is written down with `sh scripts/log-failure.sh add "FAILING MORE: <job> (<workflow>) -> <the cause>"`, after the failing began (ID-1344).
3. **Before the commit**, if `pubspec.yaml`, `pubspec.lock` or an Android lockfile changed since the last commit, run `dart run tool/third_party_notices.dart` and commit THIRD-PARTY-NOTICES.md with it. No workflow commits it back to dev any more, as such a commit held the next PR's checks for approval (ID-546); the weekly bot's PRs regenerate their own, and the release run warns when it is stale.
4. **Straight after the commit, and straight after a release (a dev-to-main merge and its tag)**, open the next release block in CHANGELOG.md's history: a new header line above the current one, reading `<today's date> vN.N.NN build NNN - in progress` with the build number one higher, and bump `version:` in `pubspec.yaml` to match, both halves. Do not commit the new block and the bump on their own: they wait for the next commit. That holds when a fix commit follows a pushed PR: the block for the build after it is written after that commit, never in it (broken 2026-11-16, build 582's commit carried build 583's header). Check at the start of any work that the newest block is open and `pubspec.yaml` matches it; if the newest block has been committed, open the next one.
5. **SonarCloud is read on the pull request, and a second build is made only when it finds something** (Andrew, 2026-12-20, ID-957). The release is the merge of `dev` into `main`, and the last commit on `dev` before it is the release, code and all: one commit, one build. The rule of ID-904, that the release commit carries no code, cost every release a second build to avoid one that build 612 needed, and is withdrawn.
   - **The order:** commit, push, open the dev-to-main PR, wait for its checks, read SonarCloud's count of new issues and of duplicated lines on it, and merge at zero of both.
   - **What a pull request is called** (Andrew, 2026-12-30, ID-1339): a release's has its build's title, the commit subject word for word, which `scripts/release-preflight.sh` checks. Any other says what it is, a colon, then what it changes, such as `Weekly Flutter: 3.50.1 → 3.50.2 (patch)`. One not to be merged starts with `Temporary:` and ends with `(not to be merged)`. GitHub gives the merge the same title, so no `--subject` is typed for one.
   - **When it finds something:** the fix is the next build, and that build is the release. A commit that changes Dart gets the local screen first: `flutter analyze --fatal-infos`, which fails on every SonarCloud Dart rule that has a lint (`scripts/sonar-dart-rules.json` names what catches each of the 118 rules in the profile, `test/unit/sonar_rules_test.dart` keeps it true and `scripts/check-sonar-rules.sh` keeps it complete, ID-903), the tests that copy the rest (`test/unit/no_nested_ternary_test.dart`, `test/unit/cognitive_complexity_test.dart`, ID-819) and the full suite. After the push, the PR's count is read before anything merges.
   - **Duplication too:** SonarCloud counts duplicated code as a measure, not an issue, so a count of zero issues says nothing about it. Before a merge, read the PR's `new_duplicated_lines` with `curl -s "https://sonarcloud.io/api/measures/component?component=ExponentiallyDigital_cfg-pia-wg&pullRequest=<n>&metricKeys=new_duplicated_lines"`, and merge at 0; locally, `test/unit/duplicated_code_test.dart` fails on ten meaningful lines in two places in `lib/` (ID-859, after 62 duplicated lines reached `main`, ID-853).
   - **How it is read:** through the SonarQube MCP server when its tools are connected (project `ExponentiallyDigital_cfg-pia-wg`): `list_pull_requests` for the PR's key, `search_sonar_issues_in_projects` with `pullRequest` for its unresolved issues, `get_component_measures` for `new_duplicated_lines`, and `get_project_quality_gate_status` for the gate; the `curl` calls here and in CLAUDE.md are the fallback when it isn't connected. It reads what SonarCloud has analysed, so it cannot scan code that is not pushed, and it never changes an issue's or a hotspot's status, which is Andrew's call (ID-894).
   - **Either way:** nothing merges while SonarCloud shows a new issue. The fix is made without asking whether to amend or add a build: the answer is this step, and the report says what was done afterwards (Andrew, 2026-12-18, build 612's three issues: "you should have done that without asking me"); the block after it follows step 4. Its ```` ```play ```` fence covers the whole release, the earlier block's note included, because `tool/release_notes.dart` sends only the newest block's fence: build 606, a fix for SonarCloud, was written as "Behind the scenes" and would have replaced build 605's note in both stores (ID-821, 2026-12-03).

   A local estimate of Sonar's rules can only screen, not clear. On 2026-11-15 it missed seven issues, and the release needed another build (ID-593); on 2026-11-16 it missed two more, a nested ternary and a closure over the complexity limit, and build 582 was the result (ID-615; `test/unit/no_nested_ternary_test.dart`, ID-618, now catches the ternary). On 2026-11-17 the PR carried builds 583 and 584 and its count was zero (ID-626 wrote this step out in full).

6. **Before the commit**, check every claim about what the app does in the release note and the Play note: each names the function or test behind it, read through, not taken from a work item's wording (CONTEXT.md section 1). On 2026-11-22 a note was about to say a watchdog redeploy was needed, when the app updates its scripts itself at the first connection. The same holds for the report of the work, in the reply and in any document: a number, or an "all" or "every", is counted from the items it names, listed beside it, at the point of writing (ID-865). On 2026-12-12 a report said six lessons were held by checks and listed five, and CONTEXT said every SonarCloud rule was a test while one was still checked by hand. A work item line that says "every" or "all" names what it covers or the test that does, as "every screen fits" did not on 2026-12-23. A translation is called reviewed only when its back-translation has been read row by row against the English (CONTEXT.md section 1, ID-1059). Before Andrew is asked to approve a translation, a second reader compares its safety warnings and email strings with the English: on 2026-12-24 a read-through missed two alert emails that had lost "to it". A change that touches the iPhone app is run on the MacBook first, the iPhone tests and, for a screen or a widget, the Simulator with a signed build (CONTEXT.md section 1, ID-1089): `sh scripts/ios-tests.sh`, with `--simulator` for the second, which records the run, and a commit that changes `ios/` is refused without the record (ID-1106). **A Flutter or package update needs that run too,** a bot's that was merged on GitHub included: the next commit is refused until it is recorded, and so is a release, by `scripts/release-preflight.sh` (ID-1251). When something Andrew reports doesn't match what Claude can see, Claude says what it sees and asks before changing a record: on 2026-12-24 his iPhone was read as the simulator, and his TestFlight time was then removed on a reading of a web page (ID-1103).
7. **When the commit ends the session, and the session had a correction**, offer the review: one line at the end of the reply, as CONTEXT.md section 1.1 says (Andrew, 2026-11-22: "it is important that we regularly do a review so that we improve our working processes"). A Stop hook blocks the end of a turn that follows a correction until the reply mentions a review (`scripts/check-review-offered.sh`, ID-913). The review reads `.claude/testing/failures.log`, and anything in it seen twice becomes a check or a hook (ID-1162).

A change to a workflow, a runner label or an image is tried by dispatch before it becomes a numbered commit, as CONTEXT.md section 1 says of a workflow change (ID-416). For the signed iPhone build that is a trial build (`release.yml` publishing nothing); for the checks, dispatch `quality_and_security.yml`. The run reads GitHub's copy of the ref it is given, so a throwaway branch (`try/<what>`, deleted afterwards) is tried the same way as `dev` and costs no build (used on 2026-12-27, ID-1242). No check on GitHub runs the iPhone tests since ID-1251: they run on the MacBook, and when it isn't available a trial build still compiles the app, without the four tests. Every job carries `timeout-minutes`, so a stall costs minutes: `test/unit/workflow_timeouts_test.dart` fails without it.

## 9. The route of a work item

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart TB
    subgraph IN["Where work items come from"]
        S1["Andrew's notes<br/>and ideas"]
        S2["A test run<br/>findings on<br/>the run sheet"]
        S3["CI failures and scans<br/>CodeQL, SonarCloud"]
        S4["Analyses and audits<br/>syslogs, code reviews"]
    end

    IN --> TRI{"Triage:<br/>what is it, and when?"}
    TRI -->|"not sorted yet"| NEW["BACKLOG 5.<br/>New work items<br/>no ID needed;<br/>triaged again later"]
    TRI -->|"a bug nobody<br/>has reproduced"| UB["BACKLOG 4.1<br/>Unconfirmed BUGs"]
    TRI -->|"longer term"| BL["BACKLOG 4.2<br/>FTR, future work"]
    TRI -->|"the next release"| NEXTR["BACKLOG 3.<br/>Next Release"]
    TRI -->|"this release"| ID
    TRI -->|"found and fixed<br/>in the same pass"| BLOCK

    UB -->|"reproduced"| BL
    BL -->|"prioritised"| NEXTR
    NEXTR -->|"sequence agreed<br/>with Andrew"| ID

    ID["Give it an ID<br/>search both files<br/>just before, and<br/>write the item before<br/>using the number"] --> CUR
    CUR["BACKLOG 1.<br/>Current Release<br/>most important first"]
    CUR --> IMPL["Implement it,<br/>with tests"]
    IMPL --> DONE{"Finished?"}
    DONE -->|"not this release"| NEXTR
    DONE -->|"partly built"| SPLIT["CHANGELOG records<br/>what is built; a new<br/>Current Release item<br/>tracks the rest,<br/>linked from the block"]
    SPLIT --> BLOCK
    SPLIT --> CUR
    DONE -->|"yes, or closed as<br/>working as intended"| BLOCK

    BLOCK["CHANGELOG<br/>bottom of the current<br/>release block<br/>keeping its ID"]
    BLOCK --> COMMIT["Commit<br/>in progress becomes<br/>the block's summary,<br/>and the subject is<br/>vN.N.NN build NNN<br/>- summary"]
    COMMIT --> NEXT["Open the next<br/>block, in progress,<br/>and bump the version<br/>in pubspec.yaml"]
    NEXT -->|"the next item"| CUR
    COMMIT --> MAIN["Merge dev to main;<br/>a release,<br/>when wanted,<br/>runs in GitHub Actions"]

    classDef go fill:#0F3D2E,stroke:#00D4AA,color:#E8E8E8
    classDef bad fill:#3D1A1A,stroke:#E05252,color:#E8E8E8
    classDef work fill:#3D2E0F,stroke:#E0A800,color:#E8E8E8
    classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
    class S1,S2,S3,S4,TRI,NEW,BL,NEXTR,ID,DONE,NEXT,SPLIT step
    class UB bad
    class CUR,IMPL work
    class BLOCK,COMMIT,MAIN go
```

<p align="center"><em>A work item's route from where it was noticed, through BACKLOG to CHANGELOG, to a commit and a release.</em></p>
