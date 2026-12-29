# Plan: every word in one file per language, router emails included

Written 2026-12-23, continuing [plan_languages.md](plan_languages.md). It is build 627, and it goes in before Spanish is released. Status lives in BACKLOG.md and CHANGELOG.md, not in this file. The work item is opened with the first change, and links here.

**Nothing is built until Andrew says go. Nothing is committed until he has seen the results.**

## 1. The outcome wanted

Adding a language means translating text, not writing code. Changing an English sentence can't leave a translation behind unnoticed.

## 2. Why

- The app's screens read their words from one file per language, `lib/l10n/app_<language>.arb`. The router emails don't: `lib/watchdog_email_spanish.dart` takes the finished English script and swaps about 200 phrases for Spanish.
- A second language would need a second list. Every list repeats the English, with pieces of shell code in it, so rewording one English sentence means editing them all.
- SonarCloud failed pull request #117 on that file: 270 duplicated lines, 16.0% of the new code, and no new issues.

Build 626, commit `ccf1eb1`, holds the design being replaced.

## 3. What was agreed (Andrew, 2026-12-23)

1. Email words move into the same language files as the screens. The swap list is deleted.
2. It is build 627, before Spanish is released. The next release is still French only.
3. The four safeguards in section 5.
4. Claude does the testing wherever possible. Andrew speaks only English, and relies on translation forward and back for the Spanish, so he is never asked to judge Spanish.
5. If 627 fails its tests or Andrew's checks, Spanish can be released the quicker way: build 626's design, with a SonarCloud exception for the swap list. That is Andrew's decision at the time.

**Turned down:** renaming the Spanish file to `email_es.dart` with a SonarCloud rule, because it keeps the swap list; and a separate file of words on the router, because it is one more thing to deploy and lose.

## 4. The design

- **The script template has named gaps where its email words are.** They are filled from the watchdog's email language when the script is built. English is filled the same way as any other language.
- **A value known only on the router is passed as a placeholder,** such as `$NEXTAT`, so each language chooses its own word order.
- **A failure is a code plus its details,** such as "login refused, HTTP 403". The router log gives it in English and the email in the watchdog's language, both from the language files. This is the app's own `Msg` idea (`lib/l10n.dart`).
- **How the watchdog checks and rebuilds a tunnel does not change.** Only how it words and reports what happened.
- **One list of languages.** Code that names Spanish by hand follows the list instead: `app_language.dart`, `help_anchors.dart`, `router_watchdog.dart`, `router_script_integrity.dart`, `CfgPiaWgWidget.swift`, `tool/play_listing.dart`, `play_listing.yml`, `app_store_connect.py` and the two screenshot scripts. The store codes for each language are kept in one table.
- **A test for out-of-date translations.** Each translation records which English it was made from, and the test fails when that English has changed since. It matters most for text marked `SAFETY`.
- **The email's kill switch and default connection sentences are marked `SAFETY`** in the language files, as the screens' are.

### 4.1 Traps in the script

Read in `lib/router_watchdog.dart` on 2026-12-23.

- **`cause_for`** picks the likely cause by searching the English failure sentence. It must use the code instead.
- **`curl_words` and `no_answer_why`** are called inside `$(...)`, so they can return only one text and can't set variables for the caller. They have to give both an English and a translated reading some other way.
- **`fault_slots`** passes a finished sentence to another VPN's script, which may use another language. It must pass the code and details, and the receiving script words them. A script that gets a code it doesn't know must still send something readable.
- **The damaged-script check** runs near the top of a file that may be cut short. Its words must sit above that point.
- **`FIRSTFAILFILE`** (`/tmp/watchdog_first_fail_wgcN`) keeps the first failure as an English sentence for a later run. The new script must also read what an old script left there.
- **Counts known only on the router** ("check(s)", device or devices, attempt or attempts) can't use the language files' plurals. Reword as a label and a number where the sentence doesn't work for any count, and show Andrew.
- **Accents:** the code lists Spanish letters only and assumes the subject's status word is plain ASCII. French breaks both. Work out the letters from the text, and encode the status word on both firmwares.

## 5. The four safeguards

This reaches existing customers, not only Spanish users: the app replaces an older script the first time it connects after an update, so their English emails are built the new way too.

1. **English gets the same checks as Spanish.** Emails and router log are compared before and after, in both languages.
2. **An update during an outage is safe.** A test starts with the files an old script leaves in `/tmp`, then runs the new one.
3. **Punctuation can't break the script.** Apostrophes, quote marks, `$`, backticks and backslashes in a translation all pass through one function, with a test that runs the result in a shell.
4. **There is a way back,** as section 3, point 5.

## 6. The order of work

1. Save the emails and router log that build 626 makes, on the simulated router, in both languages: a rebuild, a deploy, a recovery, each failure, each kind of fault, and a pinned device on the default connection. Save the built Merlin scripts as well.
2. Move the words into the language files, English first, then the existing Spanish.
3. Change the script: gaps, failure codes and the traps in 4.1. Delete `lib/watchdog_email_spanish.dart`.
4. The one list of languages, and the test for out-of-date translations.
5. Make `test/unit/duplicated_code_test.dart` count as SonarCloud does, ignoring the text inside quotes, so that it would have failed on build 626.
6. Compare with step 1. Any difference is a fault to fix, or a wording change to show Andrew.
7. The documents that describe the old design: ARCHITECTURE.md, CONTEXT.md, and plan_languages.md section 4.3.
8. The whole of `flutter analyze --fatal-infos` and `flutter test`, and the iPhone tests on the MacBook, since the widget's code changes.

## 7. Checking the words

- The existing Spanish is kept wherever it can be.
- Every sentence that changes, and every email sentence about protection whether it changes or not, is translated back to English by an agent that is given only the Spanish. Claude then compares it with the original, row by row.
- Andrew sees changes in English only: the old sentence, the new sentence, and what the Spanish says when translated back.
- This finds changes of meaning. It is weaker on stiff or unnatural Spanish, which only a Spanish speaker could confirm; the app's "Report a translation problem" link is there for that.

## 8. On the real router

It runs stock firmware. The VPN used is `wgc1:pia-nz`, and a deploy may briefly interrupt it.

**Claude:** note the watchdog's settings first; deploy, then send a test email and a fault email, in English and in Spanish; read the router log; put the settings back and read them back.

**Andrew:**

1. Approves any English wording that changes.
2. Logs the emulator in to the router once the build is ready. Installing the build logs it out.
3. Confirms that six emails arrived and look right: nothing missing, and no odd symbols in place of accented letters. No Spanish needed.

SSH on the router needs Andrew's permission for this work: to send the two fault emails, read the log and check the settings.

**Not covered:** Merlin. The simulated router the tests use is a stock one, so Merlin's script is built, compared and checked for valid syntax, but not run on a real router. On 2026-12-29 it was run on the PC with Merlin's own shell and sendmail, and its Spanish emails read correctly (ID-1077).

## 9. Done when

- No file in `lib/` holds email words outside the language files, and `lib/watchdog_email_spanish.dart` is gone.
- Emails and router log match build 626's in both languages, apart from wording Andrew approved.
- Each safeguard's test has been seen to fail when the thing it protects is broken.
- A made-up language, used only in tests, produces a complete email with no code added for it.
- The six emails are confirmed, and the router's settings are read back as they were.
- SonarCloud passes pull request #117 with no new issues and no duplicated new lines. Only its own scan can show this. If it still reports duplication, that goes to Andrew before any exception is made.

Then the commit, and the release Andrew has already asked for: merge, tag, and promotion to every store and track. The release note he approved is unchanged.

## 10. The real router, 2026-12-24

Stock firmware, `wgc1:pia-nz`, a debug build of 627. The app updated both watchdog scripts and the guard by itself at login. A test, a deploy and a fault email were sent in English and then in Spanish, and the router log has a sent line for each of the six. The deploys left the tunnel running. The 55 lines read before (settings, schedules, scripts, routing rule count) were identical afterwards, and the log shows no error.
