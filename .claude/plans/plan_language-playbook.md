# Plan: adding a language, the process (ID-1049, ID-1052, ID-1258)

Written 2026-12-27, after Spanish, French, Simplified Chinese, German, Dutch, Traditional Chinese and Arabic. The app has eight languages with English, and at most eight more are planned: Portuguese (Brazil), Russian, Japanese and Italian (ID-1049), then Korean, Turkish, Thai and Vietnamese (ID-1052).

**This is the process to follow.** [plan_languages.md](plan_languages.md) has the reasons, the decisions and how each language so far was built; read its section "Adding the next language" beside this. The app's approved names are in [plan_store-wording.md](plan_store-wording.md). Where the two disagree about the process, this file wins.

## What Andrew does

Two sittings for a batch of four, both on a page he can open in the Claude app.

1. **Before any translating:** for each language, the key terms with their literal English, how the reader is addressed, the app's store name (30 characters, with its capitals) and the word for ABOUT's ReadMe link. The names and that word were asked for late last time, so they cost a store correction and a redraw. All eight languages can be confirmed in this one sitting, so the second batch waits for nothing.
2. **When everything is checked:** the approval pack below, with the store note in every language. A language that needs a new layout, as Arabic did, shows its layout first.

He also asks for the commit and the release, as always. The unlock's name and description are already with Apple for all eight (ID-1224).

## The steps for a batch

Work on all four in one copy of the project, with the first language one step ahead of the others: what it shows up in the tools, the English or the labels is put right before the other three meet it. Note how long each step took and how many corrections each check and reader found, so the second batch drops what finds nothing.

1. **Collect the words that aren't ours to choose.** ASUS's own names from the router's `/www/<XX>.dict` (read only, with Andrew's yes), then the first sitting. Both go in `lib/l10n/glossary.md`, and a labels file for each language gives every translator the exact term, button and screen names.
2. **Correct the English first,** and don't change it while the batch is being translated. Translating German found slips in the English README, and each correction then had to be made in every language.
3. **Translate** the app's strings (1,631 on 2026-12-27) in ten parts, then the emails, native strings, guides, listings, captions and store note.
4. **Run every check a machine can do, before anybody reads.** Same keys, placeholders, plurals, line breaks and leading spaces; the guides' headings, links, anchors and picture blocks; label names that are no string of the app; the same number of paragraphs in each listing as the English; store limits; and `watchdog_email_languages_test.dart`, for the 7,940-byte limit on the part of the script that reports damage.
5. **Read back blind, once.** A reader who hasn't seen the English writes down what the translation says, then opens the English and compares, safety sentences first. The brief is below.
   **Then a second reader, for the language itself,** who is not the translator or the blind reader and reads only the translation, as a customer would: grammar, words that don't fit the button they name, two words for one thing, and whether someone could set up the router from the quick start. Reading back into English can't show these, since bad grammar comes back as good English. On 2026-12-26 such a reading found broken sentences in French and Chinese, and a safety sentence missing from a store listing, after both languages had been approved (ID-1150, ID-1156).
6. **Correct, then read again only what changed.** One round of rereading: a sentence still wrong after it means the English is unclear, so the English is made simpler and translated afresh. A fault that comes from the English is corrected in every language the app has. Corrections are pairs of old and new text, applied by a script that refuses an old text it doesn't find exactly once. Never build a guide again from its parts afterwards.
7. **Draw every screen** at 320, 360 and 412 wide, to find cut text and missing characters before Andrew looks.
8. **The approval pack,** the second sitting.
9. **Bring it in, then draw the pictures once,** when Andrew says to, with every wording fix already in. Run the picture check, `sh scripts/full-test.sh --coverage` and `sh scripts/ios-tests.sh --simulator`.
10. **Release, then look.** Run both listing workflows from `main`, then read every public page in its own language: name, description, pictures and note. Look at the new README on GitHub.

## The approval pack

Andrew liked the last one ([Four languages to approve](https://claude.ai/artifact/6Et28JrcpDhxQiAarRcXqb), 2026-12-27). He does most of his work from the Claude app, so the pack is made for a phone. Keep:

- one private page with a tab for each language, readable at phone width
- the English beside what the translation says, with a search
- real screens drawn from the app, never sketches
- warnings and alert emails first, then listings, guides and every string

Change:

- **One screen of decisions at the top.** The last pack was over 80 separate documents, with corrections apart from the text they corrected.
- **Only the final wording,** with corrections already in it. The old and new pairs are the working record, not something to approve.
- **Differences first.** Arabic had 406 warnings and email strings, many reading back in the same words. Those that read differently are open, and the identical ones are folded under a count, never left out.
- **One store note, not four.** Four versions were written for different mixes of languages, and one was used.
- **Answers on the page:** Approve, or a comment, for each section, saved so that Claude reads them back. A page can store these (`db`, read 2026-12-27); it saved twelve answers tapped in the Claude app on 2026-12-28. An answer is approval only when Andrew says in the chat that he has finished.

## What went wrong before, and where it is held now

| What happened | Now |
| --- | --- |
| French pictures were drawn before the wording was final, and 24 were wrong | step 9 |
| Chinese email strings were too long after they had been approved | step 4 |
| A guide sentence read as turning the guard off | step 5 |
| Dutch "the app's guard" read as a block for when the app fails | each term is read inside its sentences, step 5 |
| Eleven strings were shortened that weren't in the limited part of the script | read the part from the script itself, not from the source |
| Boxes in place of Chinese characters | the picture check, and the fallback fonts |
| Arabic called finished with its emails still reading from the left | the emails are drawn with the screens |
| The Play listing run hit its time limit with eleven listings | before a batch, check every step that grows with languages |
| A listing run put the old app name back in ten languages | the name is read from `app-store/<code>/listing.md` (ID-1244) |
| The unlock's wording held up a release | sent ahead for all twelve (ID-1224) |

## What to expect from the eight that are left

Expected from what the first languages did or from the language itself. None of it is measured in the app yet.

| Language | Look at first |
| --- | --- |
| Portuguese (Brazil) | nothing new; the easiest, so it goes first and tries out the tools |
| Turkish | i and İ are different letters, so any code that changes case must not do it to translated text |
| Japanese, Korean | fonts, as for Chinese; no capitals, so a button's name in a sentence goes in quote marks; Korean particles change with the word before them, which a placeholder hides |
| Russian | four plural forms; Cyrillic makes the script's email part longer, which `compactLetters` shortens for Arabic; whether the unlock can be sold there |
| Italian | nothing new |
| Thai | a font; no spaces between words, so line breaks; marks above and below the letters need height |
| Vietnamese | stacked accents need height; whether PIA and ASUS offer it |

The check for text cropped by a fixed-height box (ID-1255) comes before Thai and Vietnamese. Before each batch, also check the listing runs' 45-minute limits and how long the full test takes, since it runs every language side by side at four widths.

## The tools, in the order they are used

Built on 2026-12-27 for the first batch (ID-1258), and all with tests. FOLDER is a git-ignored working folder, such as `.claude/testing/languages/2026-12-27_batch-634`; CODE is the language's.

1. `python scripts/language_units.py extract FOLDER` splits every text into numbered pieces (2,444 on 2026-12-27) and freezes the English.
2. `FOLDER/CODE/labels.md` holds the exact terms, and `FOLDER/CODE/language.json` the language's name, the approved store name, the store codes and its APP LOG lines.
3. `python scripts/language_run.py translate FOLDER CODE`, then `back`, `compare`, `fluency` and `settle`: each runs a low-cost model with no tools, as Andrew asked, and refuses an answer that breaks a check. A wrong suggestion is turned down in `fix/leave.txt`.
4. `python scripts/language_units.py check FOLDER CODE`: faults stop the build; a LOOK AT line is read by a person.
5. `python scripts/language_units.py build FOLDER CODE`, then `python scripts/add_language.py FOLDER CODE`, which enters the language in every shared file, all or nothing.
6. `dart run tool/translations.dart reviewed CODE all FILE`, with the back-translation that was read.
7. `python scripts/approval_pack.py FOLDER OUT CODE...`, its other contents in `FOLDER/pack.json`. Create the page as an artifact, then declare `db`.

Still by hand: the fonts for a script the picture tools don't know (`readme_screenshots_test.dart`, `play-screenshots.py`, `widget-pictures.py`), the lists in `watchdog_dialog_test.dart` and `play_listing_test.dart`, and the store note.

For one guide rewritten in English (the quick start, 2026-12-28, ID-1291): extract, copy the pieces that have not changed into `CODE/tr`, run the steps with `--only` on the new ones, and write the file with `build_guide`, never `build`, which rewrites every file the language has. A diagram's words are pieces too. Don't put the old guide in `labels.md`: the `compare` and `fluency` readers then ask for its old steps back, and their corrections had to be thrown away.

The short English the store listings are translated from is `play-store/base_en.md` and `app-store/base_en.md`.

## What the first batch taught

- **A low-cost reader is wrong often enough to be checked, in both directions.** It let a Russian sentence through that said devices would be deleted where the English says their reservations, and it suggested wrong plural forms for sentences that were right. Whoever runs the batch reads the warnings and emails (57 pieces) in each language.
- **The approved store name has to be enforced.** The translator's own name went into all four listings, and only an old test noticed. It is now a fault (`storeName`).
- **A guide one line out of step reads as well translated.** An Italian stretch was, until headings, bold and lengths were compared with the English.
- **Russian and Arabic word a count by its last digits.** `one{1 ...}` shows 1 for 21, and code that recognises the app's own sentences must try every form: the problem report missed names in both (ID-1261).
- **Japanese needed its letters written once in the emails, as Arabic did,** and Russian and Japanese both needed their damage messages shortened to fit 7,940 bytes. A Korean, Thai or Turkish email is measured before it is read back.
- **A term chosen for a label can be clumsy in a sentence.** The Japanese for a tunnel that is down carries a bracket, which was taken out of the listings.
- **Every screen fitted at the first drawing but one,** a Russian label at 320 wide.

## Decided by Andrew, 2026-12-27

- **The README is not shortened.** It is the reference manual that HELP opens, and its thoroughness is worth its upkeep. It is translated whole. (On that day it was 24,066 words and the quick start 1,133, against about 15,500 in the app, so plan the guides as about 60% of a language's words.)
- **The languages left are chosen by total addressable market:** how common VPNs, PIA and ASUS routers are among that language's readers. That ASUS's pages lack a language was the reason for Arabic, a strategic move, and is not a reason for the rest.
- **Installs by language aren't compared before the second batch.** There are too few to say anything (also 2026-12-23), and the translations are there to bring them.

### What was found on the size of each market (web search, 2026-12-27)

No free figure was found for ASUS's share of routers in any of these countries, and none for PIA's customers that could be read at its source. So the order below is a judgement, not a calculation.

- VPN app downloads in 2025, over population (Cybernews, republished by Digital Information World, read): Italy 6.60%, 3.7 million; Japan 4.08%, 4.5 million; Russia 10.78%. For comparison, Germany 17.93% and 14 million. Brazil, Turkey, South Korea, Thailand and Vietnam are not on that page.
- Home router sales in 2024 (a market research page, from a search summary): Japan 487 million US dollars, South Korea 353 million.
- Russia: Apple has taken no App Store payments there since 1 April 2026, so the unlock can't be bought on an iPhone except from a balance already in the account (Apple's support page 126891, search result of 2026-12-28). Google paused Play's billing in Russia in March 2022 (Play Console Help 11950272), and nothing was found saying it resumed. Free apps can still be installed on Android. Andrew asked for the release, listing included, and was told both.
- Turkey: a Turkish rights group lists PIA among the blocked VPN services (search summary; the page itself could not be opened).

**Decided by Andrew, 2026-12-27:** Portuguese (Brazil), Russian, Japanese, Italian (ID-1049); then Korean, Turkish, Thai, Vietnamese (ID-1052). Claude proposed Russian last because of the payments. Andrew keeps it high: people there are likely to reach the stores through a VPN. Its exact place, second, was Claude's reading of "high in the list".

To check before Russian is released: whether the unlock can be bought there. A store charges by the account's country rather than by where the phone seems to be (from general knowledge, not checked), so a VPN may not be enough on an iPhone.

## The blind reader's brief

Kept here because the original is in the git-ignored folder. The message gives the language, its code, the folder and the part's number N.

> **Step 1, blind.** Read only the translated part. Write every paragraph, bullet and heading in order, translated literally into English, saying what it actually says without smoothing or guessing. Don't open the English before this is written.
>
> **Step 2, compare.** Read the English and compare clause by clause, safety statements first: what is protected, when a device can reach the internet outside its tunnel, what is not covered, what is stored, what changes on the router. Never confuse a tunnel that has failed with one somebody switched off. Check a doubtful button or screen name against the app's strings, and terms against the labels file.
>
> Report only real faults: text that says more, less or something else; lost or added content, numbers or conditions; text a native reader would misread or stumble over. Something equally true of the English is not a fault. A correction must not weaken or widen a safety statement.
>
> Write each correction as the exact old text and its replacement, and check that the old text occurs once. Change no other file.

## Log

- 2026-12-27: written, at Andrew's request.
- 2026-12-27: the tools were built and the first batch made with them, up to the approval page. Whether answers tapped in the Claude app are saved is seen when Andrew uses it.
- 2026-12-28: answers tapped on the page are saved: twelve were read back. Andrew tapped them in the Claude app. Andrew approved the whole pack in the chat, with the four new languages' tabs left untapped, so the chat message is what counts. Tesseract needs the pack for each new language installed first (`tesseract-ocr-por` and so on), or the pictures cannot be read back.
