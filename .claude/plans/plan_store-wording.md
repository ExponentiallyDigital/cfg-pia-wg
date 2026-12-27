# Plan: store search wording (ID-1033)

Where it stands is ID-1033's `Now:` line in BACKLOG.md, not here. Not analysed yet.

## To do

1. Read each store's current title, subtitle, keywords and short description, in all four languages (`app-store/`, `play-store/`).
2. Read what each console reports of search terms and visits, which needs Andrew's signed-in browser.
3. Offer new wording with what each change is for. Store wording never changes without Andrew's approval.

## The app's name in each language (approved by Andrew, 27 December 2026)

Each is the whole name, at most 30 characters in both stores. "cfg-pia-wg" and "VPN" are not translated.

| Language | Name | In English | Characters |
| --- | --- | --- | --- |
| English | cfg-pia-wg: router VPN manager | | 30 |
| German | cfg-pia-wg: Router-VPN-Manager | router VPN manager | 30 |
| Dutch | cfg-pia-wg: router-VPN-manager | router VPN manager | 30 |
| French (France, Canada) | cfg-pia-wg: gérer routeur VPN | manage VPN router | 29 |
| Spanish (Spain, Latin America) | cfg-pia-wg: gestor VPN router | VPN router manager | 29 |
| Chinese (Simplified, Traditional, Hong Kong) | cfg-pia-wg: 路由器 VPN 管理器 | router VPN manager | 23 |
| Arabic | إدارة VPN للراوتر: cfg-pia-wg | VPN management for the router | 29 |

Why these: the name must read as a tool for managing, not as a VPN app, so "VPN pour routeur" and "VPN para router" were turned down. Two second readers, both AI, checked them; the Dutch "manager" was chosen after they had read it as "beheer". "gestion VPN routeur" is one character too long.

Each name is in its language's `app-store/<folder>/listing.md`, and both stores' tools send it from there: `tool/play_listing.dart` and `scripts/app_store_connect.py`. A new language needs its own `## Name` line in that file, and nothing else.

Set by hand in the Play Console on 27 December 2026, between 05:20 and 05:30 UTC, for the ten translated listings, which showed "cfg-pia-wg" before. All ten were sent to Google's review together with the AI asset declaration answered "Don't label assets", and English was not touched.

### The Arabic name's order: Arabic first (approved by Andrew, 27 December 2026)

For ID-1169, ID-1244, ID-1245 and ID-1246. The name is "إدارة VPN للراوتر: cfg-pia-wg": the Arabic is typed first, then a colon and a space, then "cfg-pia-wg", which is never reversed itself.

How it was settled, in order:

1. The first approved name had the brand first, as in the other languages: "cfg-pia-wg: إدارة VPN للراوتر". It went to Google's review with the other nine at 05:30 UTC.
2. Andrew asked whether Arabic should be turned round, with the Arabic words first, and then for a second opinion: he wants it correct, to honour the language.
3. Two AI readers were asked. One judged the wording and recommended Arabic first. The other looked at how other apps write theirs and found the brand first in all four that had Arabic.
4. Andrew asked Google Gemini, which said to type the brand first, because an Arabic phone lays the name out right to left.
5. Andrew suggested setting the emulator to Arabic and looking. That decided it: Gemini was right about an app's own page and wrong about search results, where people first meet the name.
6. Andrew approved Arabic first for both stores. Claude saved it in the Play Console with the space after the colon and did not send it. The App Store gets the name with the next release.
7. Andrew moved the space to before the colon ("إدارة VPN للراوتر :cfg-pia-wg") and submitted that the same day; the console showed it in review. Laid out right to left, that puts the colon against "cfg-pia-wg" and the gap after the Arabic, by the same text rules; with the space after the colon, the colon is against the Arabic word. He had moved it because the English console shows the colon beside the wrong end of the Arabic word.
8. Andrew put both spacings to Gemini without saying which was whose. It chose the space after the colon, citing Microsoft's Arabic style guide (its citation, not checked here), and found the phrase natural Arabic for a management tool. It called a space before the colon a mistake an attentive native reader would notice.
9. Andrew said yes to the space after the colon. It was typed into the Play Console and read back from the field, and Google's review was restarted with it on 27 December 2026; the console then listed it as the only change in review.

**To remember for the next right-to-left name:**

- Judge the name by the order it is typed in, never by how an English page shows it. The Play Console lays it out left to right, so the words look out of order and the colon looks misplaced when both are right.
- The colon goes straight after the word before it, then one space, as in English.
- Put the language's own words first when the name mixes them with Latin ones, since search results go by the first letter.
- To check a stored name, read the text of the field or the list rather than a picture of it.

What was found:

- **Measured with python-bidi, the standard text-direction rules:** on a right-to-left page both orders read correctly. Where the direction is taken from the first letter, brand first scrambles the Arabic to "for the router VPN management" and Arabic first is correct. On a left-to-right page both are scrambled, because "VPN" splits the phrase.
- **Android's default is the first letter, even on an Arabic phone:** `TEXT_DIRECTION_RESOLVED_DEFAULT` is `TEXT_DIRECTION_FIRST_STRONG` in AOSP's `View.java`, and `TextView.getTextDirectionHeuristic` uses the layout's direction only for text with no directional letter (read on 27 December 2026, `main`). Google Gemini, asked by Andrew that day, advised brand first on the ground that an Arabic phone lays the name out right to left; that default says otherwise.
- **Measured in the Play Store app set to Arabic** (emulator, Android 17, Play Store 55.1.15, 27 December 2026, each word's place read by OCR from one screen of each kind). An app's own page lays the name out right to left whatever it starts with: "NordVPN - خدمة vpn سريعة وآمنة" had NordVPN on the right, which is correct. Search results go by the first letter: the same name had NordVPN on the left and its Arabic scrambled, "Learna AI: تعليم الانجليزية" had its brand on the left, and "تعلم اللغة الإنجليزية - Mondly", Arabic first, read correctly. So Arabic first is right on both screens, and brand first only on the app's own page.
- **Arabic first is used too:** Mondly's name above, seen in that search.
- **Not measured:** what the App Store does.
- **How it was measured:** the Play Store was opened at NordVPN's page and at searches for NordVPN and for English lessons. Each screen was captured, and Tesseract gave the left and right edge of each word in the names. The search for NordVPN put it at 81 to 283 pixels and its last Arabic words at 550 to 762, so an Arabic reader met the end of the phrase first; Mondly's ran from 1143 down to 582, in order.
- **To repeat it:** `adb shell cmd locale set-app-locales com.android.vending --locales ar` changes the Play Store alone, which asks to restart; `--locales ''` puts it back, as was done.
- **Wording:** an AI reader found the phrase grammatical and natural, and راوتر the word to keep. Its account of the display was the wrong way round and is not used.
- **What others do:** four VPN apps (NordVPN, ExpressVPN, Proton VPN, Surfshark) have Arabic words in a store name, all brand first, a sample too small to show a convention. The five router apps sampled (ASUS Router, TP-Link Tether, Mi Wi-Fi, Linksys, NETGEAR Nighthawk) leave the name in Latin letters.
- A native speaker has not read it.

Seen live on 27 December 2026: in search results on the emulator, with the Play Store set to Arabic, our name reads right to left in the right order, with the colon against the Arabic word (OCR of the screen). The live page was read as text only.
