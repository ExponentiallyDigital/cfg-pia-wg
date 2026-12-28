# Plan: languages (ID-024, ID-442 to ID-446)

Written 2026-12-23, replacing the draft of 2026-12-22, after a review of that draft against the code. Nothing here has been built or translated. Status lives in BACKLOG.md and CHANGELOG.md, not in this file.

## Summary

**The outcome wanted:** someone whose first language isn't English can find the app, set it up and trust what it tells them.

**Four steps, in order:**

1. Plain English: shorter sentences and no idioms in the app's own text.
2. Groundwork: all app text moves into language files, one pilot screen first, then in batches. Nothing visibly changes.
3. One language, complete: screens, warnings, home screen widgets and store listing. By speaker numbers that language is **Spanish**.
4. More languages, in groups.

**The languages, in order:** Spanish; then French, Portuguese (Brazil) and German; then Russian, Turkish and Italian; then Simplified Chinese, Traditional Chinese, Japanese, Korean and Thai. That is 12, and section 1 shows how the list was reached. Mandarin has the most speakers of all and still comes late, for the reasons in 1.3.

**Decided by Andrew, 2026-12-26, replacing the order above for what is left:** three batches, each in the order written: German, Arabic, Dutch, Traditional Chinese (ID-1050); Portuguese (Brazil), Turkish, Japanese, Korean (ID-1049); Russian, Italian, Thai, Vietnamese (ID-1052). The last two batches changed on 2026-12-27, by market size: Portuguese (Brazil), Russian, Japanese, Italian; then Korean, Turkish, Thai, Vietnamese ([plan_language-playbook.md](plan_language-playbook.md)).

**What a language is for (Andrew, 2026-12-26):** not only where the unlock sells, but making the app usable by people who read that language. Where ASUS's router pages lack it, as with Arabic, the app opens that market, since day to day they need only the app.

**Decided by Andrew, 2026-12-23:** the four steps above; router emails and the router log stay in English at first; screen names, the app log, README and quick start are translated; a language can ship before a native speaker has read it, with a link for reporting a bad translation; and the decisions in section 8, which add a LANGUAGE option to SETTINGS.

## 1. Which languages

### 1.1 How the list was made

1. Start with every language that has 50 million or more speakers, first and second language together (Ethnologue 2026, as tabulated by Wikipedia; the top ten also read on ethnologue.com, 2026-12-23).
2. Keep those that both ASUS and PIA already support. Someone using this app has both an ASUS router and a PIA account, so a language both companies pay to translate is one where such people are likely to be. That is an inference, but it is closer to this app's users than a population count is.
3. Order by speakers, then move a language only for a stated reason.

The two product lists:

- **ASUS, 24 languages besides English:** the web interface dictionaries in Asus-Merlin's source, `release/src/router/www/*.dict` at tag `3004.388.13`. Stock's source is closed, so that stock offers the same list is inferred.
- **PIA, 17 languages besides English:** the Languages field of PIA's App Store page (read 2026-12-23).

They share 16: Danish, Dutch, French, German, Italian, Japanese, Korean, Norwegian, Polish, Portuguese, Russian, Simplified Chinese, Spanish, Thai, Traditional Chinese and Turkish. Arabic is the only one PIA has that ASUS lacks.

### 1.2 By number of speakers

Millions, first and second language together. English, at 1,493 million, is done. Every language of 100 million or more is listed, then the smaller ones that both companies support.

| Rank by speakers | Language | Total | Native | ASUS | PIA | In this plan |
| ---: | --- | ---: | ---: | :---: | :---: | --- |
| 2 | Mandarin Chinese | 1,183 | 988 | yes | yes | Group 4 |
| 3 | Hindi | 611 | 347 | no | no | Not planned |
| 4 | **Spanish** | 561 | 487 | yes | yes | **First** |
| 5 | Standard Arabic | 335 | 0 | no | yes | Not planned |
| 6 | **French** | 334 | 75 | yes | yes | **Group 2** |
| 7 | Bengali | 274 | 234 | no | no | Not planned |
| 8 | **Portuguese** | 269 | 252 | yes | yes | **Group 2** |
| 9 | Indonesian | 255 | 78 | no | no | Not planned |
| 10 | Urdu | 246 | 78 | no | no | Not planned |
| 11 | Russian | 210 | 133 | yes | yes | Group 3 |
| 12 | **German** | 133 | 76 | yes | yes | **Group 2** |
| 13 | Japanese | 126 | 124 | yes | yes | Group 4 |
| 14 | Nigerian Pidgin | 121 | 5 | no | no | Not planned |
| 15 | Egyptian Arabic | 118 | 83 | no | no | Not planned |
| 21 | Turkish | 94 | 86 | yes | yes | Group 3 |
| 28 | Korean | 82 | 82 | yes | yes | Group 4 |
| 30 | Thai | 71 | 27 | yes | yes | Group 4 |
| 32 | Italian | 66 | 60 | yes | yes | Group 3 |

Polish, Dutch, Danish and Norwegian are in both products and have fewer than 50 million speakers each. They are on demand: added when users ask.

Totals can't be added up across languages, since one person can speak several.

### 1.3 The order, and why it isn't simply the table's

| Group | Languages | Why here |
| --- | --- | --- |
| First | Spanish (`es`) | The most speakers of any language that needs no font work and has no store obstacle. |
| 2 | French (`fr`), Portuguese as written in Brazil (`pt`), German (`de`) | Next by speakers in the Latin alphabet. German also tests long words, which is where buttons break. |
| 3 | Russian (`ru`), Turkish (`tr`), Italian (`it`) | Russian adds a second alphabet and four plural forms; Turkish adds the dotted capital İ. |
| 4 | Simplified Chinese (`zh`), Traditional Chinese (`zh_Hant`), Japanese (`ja`), Korean (`ko`), Thai (`th`) | Each needs characters the app's monospace face lacks (inferred, not checked on a device), so all five share one piece of font and line-height work. |

- **Mandarin is late despite its 1,183 million.** Most of those speakers are in mainland China. Apple removed VPN services from its App Store there in 2017 (Reuters, 2017-07-30), and PIA's own blog says Google Play is banned there (2017). Whether this app, which configures a router and isn't itself a VPN, could be listed is not known. Simplified Chinese would mostly serve speakers elsewhere, and Traditional Chinese Taiwan and Hong Kong.
- **Russian is after German despite more speakers.** Apple removed 25 VPN apps in Russia in 2024 (Reuters, 2024-07-04), and Google's help pages refer to billing changes for users in Russia and Belarus, so the unlock may not be sellable there. PIA took its servers out of Russia in 2016 and said Russians could still sign up (PIA blog, 2017). Russian is also spoken well outside Russia.
- **Hindi is third in the world and not planned,** because neither company offers it. Indonesian, Bengali and Urdu the same.
- **Arabic and Urdu** also read right to left, which touches the layout of every screen. That is a project of its own.
- **One Spanish, not two.** Neutral Spanish, avoiding words that differ between Spain and Latin America, serves both. ID-445 folds into ID-444. The store listing is published under each store's two Spanish codes with the same text (section 5).
- **One Portuguese:** Brazilian, also shown to users in Portugal until someone asks for better.

### 1.4 What would change the order

Not today's installs: there are too few to say anything about languages (Andrew, 2026-12-23). The order rests on speaker numbers and the two companies' lists. What could change it later is what happens once the Spanish and group 2 listings are out: visits and installs in those languages, and requests from users.

## 2. Step 1: plain English

The English is the source of every translation, so an unclear sentence becomes 12 unclear sentences. It also helps, at once, everyone who reads English as a second language.

- One idea in a sentence. Active voice. No idioms: "dead tunnel", "phones home" and the like become what they mean.
- One word for one thing, always the same. The word list becomes the glossary (section 6).
- Error messages say what happened, then what to do.
- Warnings about protection keep their exact meaning. Each is compared with the function it describes before and after.
- Not touched: router log lines, commands, NVRAM names, and the English screen names, which the documentation and pictures use (MANAGE, WATCHDOG, DEVICES). They are translated in every other language (3.8).

Andrew sees the changes as a before and after list, by screen, and approves it before it is built. README and HELP text that quotes a changed message changes in the same build. Pictures that go stale are named in one line and left.

## 3. Step 2: groundwork

### 3.1 The mechanism

- **Flutter's own localisation:** `flutter_localizations` and `intl`, with one ARB file for each language in `lib/l10n/`, `app_en.arb` being the template. It gives typed names, plurals and named placeholders. Third-party packages add a dependency for no gain here, and a hand-made map has neither types nor plurals.
- **Settings in `l10n.yaml`:** `nullable-getter: false`, so no screen needs a null check, and `required-resource-attributes: true`, so a string with no description fails to generate. Both are in `flutter gen-l10n --help` for Flutter 3.50.3.
- **Generated code goes into the source tree**, by default beside the ARB files; the older hidden package is gone (same help text). Put it in `lib/l10n/generated/` with the licence header set by `header`. The pilot settles whether it is committed. My recommendation is not to, provided CI's `flutter pub get` regenerates it before analyze, test and build. Either way it is left out of coverage, SonarCloud, `scripts/count-lines.py`, and the complexity, literal and duplication tests.

### 3.2 One message, two readings

**The problem.** `AppErrors._present` in `lib/widgets/error_presenter.dart` writes the text it shows to the app log, and services write one line to both the app log and the router log (`_logBoth` in `lib/device_assignment_service.dart`). The screen and the app log are to be in the user's language, the router log in English, and whoever supports the user needs the English of any line.

**The answer.** A message is a small object holding a function from the language to the text:

```dart
class Msg {
  const Msg(this.text);
  final String Function(AppLocalizations l) text;
  String get english => text(lookupAppLocalizations(const Locale('en')));
}
```

- The dialog and the APP LOG screen show `text(current)`; the router log gets `english`. One source, so they can't drift apart.
- An app log line is written once, in the language of the moment, and stays as it was written (3.8).
- Services throw an exception carrying a `Msg`, and its `toString()` is the English. Everything that logs an exception or matches on its text keeps working.
- `lookupAppLocalizations` is generated, and needs no `BuildContext`.
- `plainError` in `lib/plain_error.dart` recognises Dart's own network errors by their English text, which Dart never translates. Its matching stays; what it returns becomes a `Msg`.

### 3.3 The background refresh

The widget's refresh runs in "a fresh background isolate, which has none of the app's state" (`lib/widget_refresh.dart`, `callbackDispatcher`). It has to find the language for itself. The app saves the language it last displayed, and the refresh reads that, falling back to English. After a language change the widget keeps its old text until the next refresh or the next time the app opens, since its text is stored when it is pushed.

### 3.4 Choosing the language

Andrew's decision, 2026-12-23: SETTINGS gets a LANGUAGE option (section 4.2). It works beside what the phone offers:

- **A language picked in SETTINGS wins.** It is saved on the phone, applies at once and needs no unlock and no router.
- **"Phone's language" is the default.** The app then follows what the phone gives it, which includes a language set for this app in the phone's own settings, so the two never fight.
- The badge text on the widgets is sent by the app rather than read from the phone's own files, so it follows the choice too. The names in the phone's widget list and iOS's permission prompt follow the phone, as nothing in the app can change them.

- **Android 13 and later** list the app under Settings > System > Languages & Input > App Languages, once the app declares its languages, by `generateLocaleConfig` or a `locale_config` file (developer.android.com, per-app language preferences).
- **iOS 13 and later** offer the same in the app's page in Settings (Apple, WWDC19 session 403). It shows by itself when the user has more than one language set on the phone; `UIPrefersShowingLanguageSettings` in `Info.plist` shows it always (Apple, WWDC24 session 10185).
- Everyone else gets the phone's language, or English when the app doesn't have it.

The manifest already lists `locale` in `configChanges`, so a change should redraw rather than restart; the pilot tests that.

### 3.5 Things in the code that will break if missed

Each is fixed in the batch that reaches it, in English, before any translation.

- **Colours keyed by a label.** `kSlotActionColours` (`lib/app_colors.dart`) finds a button's colour from its English text, so a translated DELETE would lose its red. Key it by an action name.
- **A label used as a test.** `about_screen.dart` compares the script status with `kScriptLoginPrompt` to decide what a bug report says.
- **Errors sorted by their words.** TEST EMAIL in `watchdog_dialog.dart` (`_testEmail`) picks the errors that matter by looking for "email" and "smtp" in the English text. Each error carries its field instead.
- **Plurals made with an `s`:** `device_assignment.dart:300`, `dns_options_screen.dart:245` and `:324`, `settings_screen.dart:723`, `session_controller.dart:72`, `router_dns.dart:560` and `:1161`, and `widget_bridge.dart`. The app log lines among the other matches are changed too.
- **Sentences built from parts:** `_vpnWasDeleted` in `widget_bridge.dart`, and the ones that capitalise a first letter in `device_assignment.dart:321`, `router_dns.dart:233` and `pia_service.dart:172`. Other languages order the parts differently, so each becomes one whole string per case.
- **Times and ages:** `tunnel_status.dart:116-120` ("42 s ago"), `plain_error.dart:55`, and the clock in `widget_bridge.dart`.
- **Capitals.** Translators write capitals into the string. `toUpperCase()` on shown text, as in `dns_options_screen.dart:316`, goes, because Turkish and German capitals don't follow it.

### 3.6 Text outside Dart

| Where | Text |
| --- | --- |
| `android/.../res/layout/widget_tunnels_4x2.xml` | "Protected", "Not checked", "Check the router now" |
| `android/.../widget/TunnelsWidgetProvider.kt` | "1 tunnel down", "N tunnels down" |
| `android/.../res/values/strings.xml` | the two widget descriptions |
| `ios/CfgPiaWgWidget/CfgPiaWgWidget.swift` | the same badges, and the widgets' names and descriptions |
| `ios/Runner/Info.plist` | `NSLocalNetworkUsageDescription`, which iOS shows when asking permission |

The badges and the "Check the router now" label are sent from Dart with the rest of the widget's data, so they follow the LANGUAGE option. The widget names and descriptions go to `strings.xml` and a String Catalog, and the permission text to `InfoPlist.xcstrings`. State values such as `unchecked`, `protected` and `down` are data that Dart writes and the widgets read, and never change.

### 3.7 What stays in English

- **The router log and every script.** The app's and the watchdog's own lines there stay in English. So do the firmware's: Merlin's source writes them as fixed English text (`logmessage`, read in `rc/wan.c` at tag `3004.388.13`), whatever language the web page is set to; that stock does the same is inferred. The ROUTER LOG screen's own heading, buttons and messages are translated.
- **Router emails, in the first version.** Their text is inside the watchdog script. `watchdogFingerprint` (`lib/router_watchdog.dart`) hashes that script, and `needsUpdateFrom` (`lib/router_script_integrity.dart`) replaces one from the same build whose hash differs. If each phone used its own language, two phones would rewrite each other's script at every connection. ID-1051 solves it by keeping the email language on the router (section 4.3). The script's size is not an issue, since it is uploaded in chunks.
- **The body of a bug report**, the licence, and names: cfg-pia-wg, PIA, WireGuard, ASUS, Merlin, AiMesh, VPN Fusion, VPN Director, DNS, VPN, SSH, NVRAM, `wgcN`, region IDs and file names.

### 3.8 Screen names and the app log

Andrew's decision, 2026-12-23: both are translated.

**Screen names.** Each destination's name is one string, used by the main menu, the drawer and the heading of the screen it opens, so the three always agree.

- About 60 messages name a screen, such as "check ROUTER LOG then". They take the name as a placeholder, never typed in, so a message always uses the name the user sees.
- HELP uses the same names, since README is translated too (3.9). README's pictures still show the English screens, so its first mention of each screen gives both names.
- A name must fit the menu, the drawer and the heading at large text sizes. The glossary settles the names first, since everything else refers to them.

**The app log.** Its lines, times and the background refresh lines are in the user's language. About 250 calls write to it, which adds to ID-442.

- What a router or a server answered is shown as it was received, untranslated, inside a translated line.
- Colours and icons come from the kind of line, not its words, as now.
- **COPY copies what is on the screen,** in whatever language it is in, and translates nothing (Andrew, 2026-12-23). A line stays in the language it was written in, so a log can hold two languages after a change of setting. Claude can translate one that a user sends.

### 3.9 README, HELP and quick start

Andrew's decision, 2026-12-23: README is translated into each language, so HELP opens in the user's own.

- HELP opens README.md at an anchor, and the quick start offer opens QUICKSTART.md (`lib/help_anchors.dart`). Each language gets its own copy, `README.es.md` and `QUICKSTART.es.md`, with **the same anchors**, so only the file name in the address changes. A language with no copy opens the English one.
- README is 22,867 words and QUICKSTART 1,007 (2026-12-23), so this is a large part of the work. README's passages on the kill switch, privacy and what the app does to the router go through the safety checks in section 6.
- **The figures that change with every build stay in the English README alone:** the testing line in section 2 and the badges. The translated copy links to them, or each build would edit every language.
- Each copy links to the others at its top. CHANGELOG, SECURITY and the other documents stay in English.

## 4. Step 3: Spanish, complete

1. The glossary's Spanish column, first.
2. All strings, a screen at a time, each with its description in view.
3. The checks in section 6.
4. The home screen widgets and native text.
5. The ABOUT link and the LANGUAGE option below.
6. The store listings (section 5).

A test run on the emulator, in Spanish, covers every screen before release. Andrew logs it in to the router.

### 4.1 A link in ABOUT

Shown only when the app isn't in English. It opens a prefilled GitHub issue naming the language and the build, as CREATE GITHUB ISSUE does. A GitHub account is needed, as it is for that button.

In English, the row is as it is today:

```text
               ABOUT
cfg-pia-wg: v0.8.260 build 630
Watchdog script: ...
...
      [ COPY BUILD INFO ]  [ CREATE GITHUB ISSUE ]

                 ─────────

   ReadMe | Change log | Security policy |
     Privacy policy | Open source licenses

                 ─────────
   (licence text)

   [      HELP      ]  [      HOME      ]
```

In any other language, one link is added at the end of the row, in the same teal 12 as the others (shown here in English):

```text
   ReadMe | Change log | Security policy |
     Privacy policy | Open source licenses |
          Report a translation problem
```

No other state changes. The layout above is a sketch of the existing screen, not a new design.

### 4.2 LANGUAGE in SETTINGS

Andrew's choices, 2026-12-23: the last row, below UNINSTALL; teal, not red; a world icon.

- The row is the screen's own kind (`_Action`, a `NotedButton`): name, icon and outline all in the house teal `#00D4AA`, note under it.
- The icon is `Icons.language`, a globe with grid lines, which phones commonly use for this. `Icons.public`, the globe with the continents, is already NETWORK's.
- Outside English the name keeps the English word beside it, so someone who picked the wrong language can find the way back.
- It arrives in the same build as Spanish. With one language there is nothing to choose.

The screen in English, following the phone (the rows above it are unchanged, and shown by name only):

```text
               SETTINGS
  REBOOT ROUTER                          red
  HOME SCREEN WIDGET KEY
  SECURE STARTUP
  RESTORE PURCHASE
  FORGET ROUTER IP
  REMOVE CACHED PIA SERVERS
  REMOVE CACHED PIA CERT
  MAX ACTIVE VPNS                        red
  UNINSTALL FEATURES DEPLOYED TO ROUTER  red
 ┌──────────────────────────────────────────┐
 │ (globe) LANGUAGE                         │  teal
 │ Phone's language (English). Router log   │
 │ and router emails are always in English. │
 └──────────────────────────────────────────┘
   [      HELP      ]  [      HOME      ]
```

The same row after Español is picked:

```text
 ┌──────────────────────────────────────────┐
 │ (globe) IDIOMA (LANGUAGE)                │  teal
 │ Español. <the second sentence, in        │
 │ Spanish>                                 │
 └──────────────────────────────────────────┘
```

While another action is running it is greyed, as the other rows are. Tapping it opens:

```text
 ┌──────────────────────────────────────────┐
 │ Language                                 │
 │                                          │
 │  (•) Phone's language (English)          │
 │  ( ) English                             │
 │  ( ) Español                             │
 │                                          │
 │       [ HELP ]          [ CANCEL ]       │
 └──────────────────────────────────────────┘
```

Each language is written in its own language, in alphabetical order, and the list scrolls when it is long. A tap applies it and closes the box; there is no SAVE. The app log says what was chosen; the router isn't touched, so its log isn't written. If the choice can't be saved, the usual error box says so and the language stays as it was.

Once ID-1051 is built, the row's second sentence becomes "The router log is always in English. The email language is set in WATCHDOG."

### 4.3 The email language, in WATCHDOG (ID-1051)

How the emails get their words was redesigned in build 627, so that a new language needs no code: [plan_email-words.md](plan_email-words.md).

Andrew's decision, 2026-12-23: the setting is in the WATCHDOG form, and it defaults to the device's current language, on iOS and Android alike.

**Which language the form shows**

- **A new watchdog:** the device's language, or English when the app doesn't have it. This is the device's language, not the one picked in SETTINGS > LANGUAGE.
- **A watchdog with a saved email language:** that one, whatever the device's is.
- **A watchdog from before this setting:** English, because that is what it sends. Showing the device's language there would say something untrue, and a save made for another reason would change the emails unnoticed.

**How it works**

- It is saved for each VPN as `wgcN_wd_email_lang`, beside `wgcN_wd_email_subject` and the rest, holding `en` or `es`. Empty or unknown means English.
- SAVE & DEPLOY writes it and the script together. TEST EMAIL uses the language on the form.
- The script holds the text of its own language only.
- **The script check takes the language into account.** `checkRouterScripts` compares every slot with one expected fingerprint today. It will read each slot's saved language and expect that language's script, so every phone expects the same one.
- **The subject line is translated too** (Andrew, 2026-12-23). It is the user's own words, then the result, then the VPN: `cfg-pia-wg alert: FAILED - wgc5:pia-nz`.
  - The result (SUCCESS, FAILED, RECOVERED, TEST email) is shown in the email's language. The script decides what to do by comparing `$STATUS` with those English words, and logs them, so they stay as they are inside it and a separate word goes in the subject.
  - The user's own words are never changed. Only the default, "cfg-pia-wg alert", is written in the email's language, and it follows the language while it is still the default.
  - Accented letters in a subject must be encoded, which the app doesn't do today. The app encodes the result word when it builds the script, so the router has nothing to work out. Stock sends through `mailsend-go` and Merlin through `sendmail`, so a test email with an accented subject is checked from each.
  - Someone who changes the email language and has a mail rule looking for "FAILED" must change the rule. The form's HELP says so.
- **The body's** accented letters already go out as numeric entities (`email_html_test.dart`).
- The change is in the app log and the router log. DELETE and UNINSTALL remove the new key, and it is named in CONTEXT.md 4.9 and explained in ARCHITECTURE.md.
- The emails' safety sentences go through the checks in section 6.

**The form.** One drop-down after Subject, of the same kind as the form's DNS server picker. It is there only while email alerts are on, as the other email fields are. A new watchdog, on a phone set to Spanish (labels shown here in English):

```text
 WATCHDOG · wgc5:pia-nz
 pia-nz
 [ status card ]
 Region
 Check interval (minutes)
 Primary ping IP
 Secondary ping IP
 DNS
 The watchdog's own encrypted DNS
 PIA username
 PIA password
 Enable email alerts                    (on)
 ┌ From ──────────────────────────────────┐
 └────────────────────────────────────────┘
 ┌ To ────────────────────────────────────┐
 └────────────────────────────────────────┘
 ┌ Subject ───────────────────────────────┐
 └────────────────────────────────────────┘
 ┌ Email language ────────────────────────┐
 │ Español                              v │   new
 └────────────────────────────────────────┘
 ┌ SMTP server (host:port) ───────────────┐
 └────────────────────────────────────────┘
 SMTP username
 SMTP password
 [              TEST EMAIL              ]

 [            SAVE & DEPLOY             ]
 [      HELP      ]   [     CANCEL      ]
```

The other states:

- **Email alerts off:** every field from From to TEST EMAIL is hidden, the new one too.
- **An existing watchdog with no saved language:** the same form, showing English.
- **Opened:** the app's languages, each in its own name, the current one marked.
- **Saving:** the form is covered by the "Applying" panel, as now.

**Before a language is translated, Andrew confirms each key term of the glossary,** with its literal English beside it (ID-1066).

French terms, from 2026-12-24: the English "slot" is Andrew's shorthand for a profile, so French says "profil" (not "emplacement"). Andrew confirmed all the other terms offered that day. In SETTINGS > LANGUAGE the languages are listed alphabetically by their own names, with "Phone's language" always first. DNS STATUS (ID-1115), when the forwarder is running and there is no file to read, says "Forwarder active with no local config file".

### Key terms for German, Arabic, Dutch and Traditional Chinese

Confirmed by Andrew, 2026-12-27. German addresses the user as "Sie", Dutch as "u", Traditional Chinese as "您". Each column moves into `lib/l10n/glossary.md` when its language is added.

| English | German | Arabic | Dutch | Chinese (Traditional) |
| --- | --- | --- | --- | --- |
| tunnel | Tunnel | نفق | tunnel | 通道 |
| slot | Profil | ملف تعريف | profiel | 設定檔 |
| watchdog | Watchdog | المراقب | watchdog | 看門狗 |
| kill switch | Kill-Switch | مفتاح القطع | kill switch | 斷網開關 |
| stock firmware | Werksfirmware | برنامج المصنع الثابت | fabrieksfirmware | 原廠韌體 |
| fail-closed guard | Ausfallsperre | حماية الحظر عند التعطل | blokkering bij uitval | 故障阻斷防護 |
| pinned or assigned device | zugewiesenes Gerät | جهاز معيّن | toegewezen apparaat | 指定的裝置 |
| default connection | Standardverbindung | الاتصال الافتراضي | standaardverbinding | 預設連線 |
| internet connection (no VPN) | Internetverbindung | اتصال الإنترنت | internetverbinding | 網際網路連線 |
| lookup (DNS) | DNS-Abfrage | استعلام DNS | DNS-verzoek | DNS 查詢 |
| resolver | DNS-Resolver | محلّل DNS | DNS-resolver | DNS 解析器 |
| handshake | Handshake | مصافحة | handshake | 交握 |
| router log | Router-Protokoll | سجل الراوتر | routerlogboek | 路由器記錄 |
| app log | App-Protokoll | سجل التطبيق | app-logboek | 應用程式記錄 |
| widget | Widget | أداة | widget | 小工具 |
| unlock (purchase) | Freischaltung | فتح الميزات | ontgrendeling | 解鎖 |
| firmware | Firmware | البرنامج الثابت | firmware | 韌體 |
| web interface | Weboberfläche des Routers | واجهة الويب للراوتر | webinterface van de router | 路由器網頁管理介面 |
| forwarder (stubby) | DNS-Weiterleitung | مُعيد توجيه DNS | DNS-doorstuurder | DNS 轉送器 |
| server (PIA region) | Server | خادم | server | 伺服器 |
| email alert | E-Mail-Benachrichtigung | تنبيه بالبريد الإلكتروني | e-mailmelding | 電子郵件通知 |
| SECURE STARTUP | SICHERER START | بدء التشغيل الآمن | VEILIG OPSTARTEN | 啟動防護 |

### Adding the next language (as French was added, 2026-12-24)

**The process to follow is [plan_language-playbook.md](plan_language-playbook.md) (2026-12-27).** What is below is the detail and the reasons behind it.

**Simplified Chinese was built on 2026-12-26 (ID-1124), ahead of the order above.** It added what the list below names, plus a Chinese fallback font for the drawn pictures and captions, iOS folders named `zh-Hans`, and a letter converter in the router script that no longer grows with the alphabet.

**Draw the pictures last.** The next language's screenshots are drawn only after its back-translation has been read and every wording fix is in. For French they were drawn first, and 24 published pictures show wording that changed afterwards (ID-1130).

**Fit the emails before asking for approval.** Draft the router email strings first and run `flutter test test/unit/watchdog_email_languages_test.dart` with them: the part of the script that reports a damaged script has to end within 7,940 bytes. For Chinese this was measured after the approval, and six approved strings changed (ID-1141).

**Read the guides back as their own step.** The README and quick start are translated back blind and read against the English, safety sentences first, before they are committed; `tool/translations.dart reviewed` covers the app's strings only. For Chinese they were nearly committed unread, and one sentence read as turning the guard off (ID-1141).

**Take the router's own words from the router.** A guide or message that names a page or setting of the ASUS web interface uses the name the reader sees there. The router keeps every language's names in `/www/<XX>.dict`, one per line in the same order, so the line number of the English name in `/www/EN.dict` finds the translated one (read with `sh scripts/router.sh run`). For Dutch, several guessed names were wrong until this was done, such as Filter netwerkservices for the Network Services Filter (2026-12-27). There is no Arabic file.

**Read the guides in parts, in two steps.** Each reader gets one part, writes the English reading to a file before opening the original, then compares the two clause by clause, safety sentences first, and lists each correction as old and new text. The corrections go into the finished guide with a script that refuses any old text it doesn't find exactly once; don't build the guide again from its parts afterwards, as that would lose them (2026-12-27, German and Dutch).

**Read each confirmed term inside its sentences, not only on its own.** In Dutch "the app's guard" first became "de blokkering bij uitval van de app", which a blind reader took as a block for when the app fails; it is now "de door de app geregelde blokkering bij uitval", the block on failure that the app arranges (2026-12-27).

**The next language is built in a copy of the project until its pictures are drawn.** `picture_builds_test.dart` fails without `images/<code>/` and the App Store listing script stops without its screenshots, so a language enters the project, its pictures drawn, only when Andrew says to draw them. German and Dutch are kept in `.claude/testing/languages/2026-12-27_batch-633` (git-ignored), with the review pages.

**To bring German or Dutch in, once Andrew has approved it and said to draw the pictures:**

1. From the project's root, `git apply --check --whitespace=nowarn` and then `git apply --whitespace=nowarn` with `patches/1-german.patch`, then `patches/2-dutch.patch`. Both applied cleanly to the project as it stood on 2026-12-27, and gave the reviewed files exactly. Dutch is made to go on top of German; Dutch alone needs its patch made again.
   Traditional Chinese and Arabic go on top of Dutch: `patches/3-traditional-chinese.patch`, then `patches/4-arabic.patch`. If Arabic goes in without Traditional Chinese, use `patches/3-arabic-alone.patch` instead. `mk_patches.sh` made them and tried all three routes on a copy of the project on 2026-12-27, and each gave the reviewed files.
2. If a patch no longer applies, merge that hunk by hand. Never copy a shared file (README.md, a test, `project.pbxproj`) from the kept copies over the project's, as that would undo later work, and never build README.de.md or README.nl.md again from its parts.
3. The patches leave out CHANGELOG.md and BACKLOG.md. The store notes are `de/play_notes.md` for German alone, `nl/play_notes.md` for German and Dutch, and `notes/all_four.md` for all four, and go under the open block's header once Andrew has approved the words.
4. Run `flutter gen-l10n`, put the current testing figures in the new README, draw the pictures (`python scripts/redraw-pictures.py`), then run `sh scripts/full-test.sh --coverage` and `sh scripts/ios-tests.sh --simulator`.

**Traditional Chinese has its own code beside `zh`.** `resolveLanguage` compares only the language code, so without this a phone set to Traditional Chinese would get the Simplified words. Added on 2026-12-27: the code `zh_Hant` in `kAppLanguages`, `app_zh_Hant.arb`, `languageLocale` that turns a code into a `Locale`, and a phone locale with script Hant, or with region TW, HK or MO and no script, choosing it. The files are named with the code as it is (`README.zh_Hant.md`, `play-store/zh_Hant/`, a `play-zh_Hant` fence), and `tool/release_notes.dart` and `scripts/release-lib.sh` had to learn a code with a script in it. The stores' codes are zh-TW and zh-HK (Google Play) and zh-Hant (App Store).

**All four are in the project (2026-12-27).** Andrew approved the words of each, the Arabic layout and the all-four store note, for build 633. The patches and the bring-in steps above are how it was done, and are not needed again.

**Arabic, how it was built:**

- Flutter turns rows, lists, the drawer and the arrows round from the language alone. What named left or right was changed to start and end, letter spacing is taken off (`spacedLetters`), because a gap breaks a joined Arabic word, and text that comes from the router stays left to right (`RouterText`).
- An address, a web link or a path inside an Arabic sentence would show its parts out of order, so `leftToRight` in `lib/l10n.dart` wraps each in the characters that keep it together. A copy made across several lines drops them (`withoutDirectionMarks`). The picture test fails on any screen that draws one without them, and that check found four places that reading the code had missed (2026-12-27).
- The alert emails are turned round in one place, `_asRead` in `lib/watchdog_email_html.dart`, for the app's test email and the router's script alike. The other languages' emails are untouched.
- The Android widget needed `android:supportsRtl` in the manifest. The iPhone's follows the phone.
- The Arabic README names no direction of its own. GitHub is thought to work that out for itself; this is inferred and not checked, so look at the page once it is on GitHub.
- The mock-ups are the real screens, drawn by the picture test at 412 and 360 points wide (`MOCK_WIDTH`), and the four alert emails drawn by Chrome (`ar/mail_mock.py`). Andrew looked at them on 2026-12-27 and found two faults, both corrected: the watchdog log's picture showed `$1` for its dates (ID-1233), and the ReadMe link on ABOUT was still in English.
- A language in another alphabet can put the watchdog script's fault email past the 7,940th byte. Arabic's was 10,949 bytes; `compactLetters` writes a run of letters once, and the router's own awk gave every Arabic mail string back byte for byte (read-only, 2026-12-27, one run). It leaves the other languages' scripts as they were. Japanese kana are shortened the same way since ID-1049, and the router printed every Russian and Japanese mail string byte for byte too (155 each, read-only, 2026-12-27, one run).
- Traditional Chinese went over the same limit, at 8,419 bytes, because its fault messages had not been tightened as the Simplified ones were. Which strings are in that part is read from the script itself, not from the source: the first attempt shortened eleven strings that weren't in it.

New files: `lib/l10n/app_<code>.arb` and `source_<code>.json`, the glossary's column, `android/.../values-<code>/strings.xml`, `ios/Runner/<code>.lproj/InfoPlist.strings`, `ios/CfgPiaWgWidget/<code>.lproj/Localizable.strings`, `play-store/<code>/` and `app-store/<code>/` (description and short fields), `README.<code>.md`, `QUICKSTART.<code>.md`, and a `play-<code>` fence in each release block. Lines to add: `kAppLanguages` in `lib/app_language.dart`, `lib/l10n/languages.json`, `locales_config.xml`, both `Info.plist` files, `project.pbxproj`, the captions in `scripts/play-screenshots.py`, the APP LOG lines in `test/release/readme_screenshots_test.dart`, and the language links at the top of the other READMEs and quick starts. `scripts/widget-pictures.py` repaints the widget picture from the English one with the new words. Nothing else should need editing: the pictures, emails, release notes and tests follow `languages.json` and `kAppLanguages`.

## 5. Store listings

People who don't read English find the app through its listing or not at all.

- **A shorter English base text comes first.** Play's description is at its limit now: 4,001 characters in the file, line ending included, against 4,000. Spanish usually runs longer than English. The base is written once, about 3,000 characters, approved by Andrew, and every language is translated from it. The published English listing needn't change.
- **Codes.**

| Language | Google Play | App Store |
| --- | --- | --- |
| Spanish | `es-419`, `es-ES` | `es-MX`, `es-ES` |
| French | `fr-FR`, `fr-CA` | `fr-FR`, `fr-CA` |
| Portuguese (Brazil) | `pt-BR` | `pt-BR` |
| German | `de-DE` | `de-DE` |

Both lists were read on 2026-12-23 (Play Console Help, "Translate and localize your app"; Apple, "Managing metadata in your app by using locale shortcodes"). Groups 3 and 4 are in both stores too.

- **Limits.** Play: title 30, short description 80, full description 4,000. App Store: name and subtitle 30, promotional text 170, keywords 100, description 4,000. Apple's keywords are said to be counted in bytes rather than characters (a third-party guide, September 2026), so accented words cost more: check in App Store Connect.
- **Screenshots stay English.** Apple uses the primary language's when a language has none of its own.
- **The release note.** Play's comes from CHANGELOG's play block, `whatsnew-en-AU` only. Apple copies the last version's note into each new one ([plan_app-store-whats-new.md](done/plan_app-store-whats-new.md)), so an untouched Spanish listing would show an old note for ever. The release writes the English note into every App Store language. Translated notes can come later.
- **The tools** that publish listings, `tool/play_listing.dart`, `scripts/app_store_connect.py` and their two workflows, handle `en-AU` alone now. They learn to take a list, with check-only covering every language.
- **The unlock's name and description** are held in each store's product settings, not in the listing or the app, and appear on the purchase sheet. They need each language too.
- **Google's own automatic translation stays off.** Play Console offers to translate an app's strings with Gemini (Play Console Help, "Translate and localize your app"). That would put unchecked wording on the safety warnings. Andrew looks at the setting before Spanish ships.
- Andrew approves each listing's English base, and is shown a back-translation of each language.

### 5.1 The purchase's wording, sent ahead (ID-1224, Andrew, 2026-12-26)

The App Store's unlock purchase has its own name and description in each language, and App Review approves them apart from the app. They go in for all twelve planned languages at once, ahead of each batch: German, Arabic, Dutch, Traditional Chinese, Portuguese (Brazil), Turkish, Japanese, Korean, Russian, Italian, Thai and Vietnamese.

Why: Chinese was left unsent at build 631 (ID-1139), and at build 632 it was with App Review while Apple's API still called it a draft, which failed the promotion (ID-1209).

Steps: check App Store Connect offers each of the twelve; write the two lines in each and read each back into English for Andrew's approval, taking "router" and "unlock" from the glossary and ASUS's dictionary; add them to the purchase; Add for Review, Submit for Review; read the states on the website. Chinese was sent this way without a new app build (inferred from the submission list).

**Approved by Andrew, 2026-12-27,** with leave to add them and submit them to App Review once Apple allows it. The opening is to read as "one-time purchase", not "buy once" or "single payment". On 2026-12-27 App Store Connect showed no button to add a language while Chinese was "Waiting for Review", so that comes first.

| Language | Name | Description |
| --- | --- | --- |
| German | Router-Funktionen | Einmaliger Kauf: Router-Änderungen freischalten. |
| Arabic | ميزات الراوتر | شراء لمرة واحدة: يتيح تعديل إعدادات الراوتر. |
| Dutch | Routerfuncties | Eenmalige aankoop: uw router aanpassen. |
| Chinese (Traditional) | 路由器功能 | 一次性購買：解鎖對路由器的寫入功能。 |
| Portuguese (Brazil) | Funções do roteador | Compra única: altere as configurações do roteador. |
| Turkish | Yönlendirici özellikleri | Tek seferlik satın alma: yönlendirici ayarları. |
| Japanese | ルーター機能 | 1回限りの購入で、ルーターの設定を変更できます。 |
| Korean | 라우터 기능 | 일회성 구매: 라우터 설정을 변경할 수 있습니다. |
| Russian | Функции роутера | Разовая покупка: изменение настроек роутера. |
| Italian | Funzioni del router | Acquisto una tantum: consente modifiche al router. |
| Thai | ฟีเจอร์เราเตอร์ | การซื้อครั้งเดียว: เปลี่ยนการตั้งค่าเราเตอร์ได้ |
| Vietnamese | Tính năng bộ định tuyến | Giao dịch mua một lần: đổi cài đặt bộ định tuyến. |

**Submitted 27 December 2026, 04:12 UTC:** the Chinese was withdrawn after a day with App Review, still "In Review"; the twelve were added, read back against this table by script, all the same, and sent with it as one submission. All thirteen then read "Waiting for Review" on the purchase's page.

To check first: what a phone set to one of these languages shows while the app itself is still in English. Google Play has no such check, so its purchase translations go with each batch.

## 6. Making sure the translation is right

**The risk that matters:** a mistranslated warning leaves someone believing a device is protected when it isn't.

- **A glossary**, `lib/l10n/glossary.md`: one row a term, one column a language, and the names that are never translated. Tunnel, slot, watchdog, kill switch, pinned device, default connection and so on. ASUS's own dictionary for the language is the first place to look, so the app and the router's web page use the same words. The form of address is set there too: informal `tú` in Spanish, `vous` in French, `Sie` in German, `você` in Portuguese.
- **A description for every string:** the screen, the kind of control, what the placeholders hold, and `SAFETY` where the text says whether something is protected, offline, deleted or exposed.
- **Two passes by different models.** Sonnet translates. Opus then reads the English, the description and the translation, and lists changes of meaning, glossary breaks and stiff wording; each is fixed or answered.
- **Every `SAFETY` string is translated back** to English by a pass that hasn't seen the original, and the two are compared. Andrew sees that list for each language. Nothing ships half in English (Andrew, 2026-12-23): where the meaning is in doubt, the English sentence is made simpler and translated again until the two match, and the language waits until every one does.
- **After release,** the ABOUT link collects corrections. A native speaker who offers to read it is taken up, and what they change goes into the glossary.

**Who runs what.** A setting forces every subagent onto Haiku (`CLAUDE_CODE_SUBAGENT_MODEL_FORCE`), so the Opus pass runs in the main session after `/model opus`, or through the advisor.

## 7. Tests

| Test | Fails when |
| --- | --- |
| Keys | a shipped language lacks a string, or has one that English doesn't |
| Placeholders and plurals | a translation's placeholders differ from the English, `other` is missing, or a language's own plural forms are missing (Russian needs one, few, many and other) |
| No English in the code | text shown on screen is written in `lib/` rather than read from the ARB file. It starts with a list of files not yet converted, which only shrinks. Router log calls, router commands and the licence are exempt |
| Logs | with the app in Spanish, an app log line is in English, or a line sent to the router log isn't |
| README and quick start | a translated copy lacks an anchor HELP uses, has a different set of sections from the English, or repeats a build's testing figures |
| Screen names | the menu, drawer and heading differ, or a message has a screen's name typed into it |
| Scripts ignore the phone's language | the watchdog's or guard's fingerprint changes with the language of the phone or the app |
| Email language (ID-1051) | two phones in different languages rewrite a slot's script; a new watchdog doesn't start on the device's language; one with no saved language stops sending English; or a subject's accented letters aren't encoded |
| Background refresh | it uses a language other than the saved one |
| LANGUAGE option | a pick doesn't change the screen at once, isn't kept after a restart, or loses to the phone's language; or "Phone's language" doesn't follow the phone |
| Screen readers | a label read aloud, such as a tooltip or an icon's description, is still English |
| Fit | any screen or dialog overflows, at phone and tablet width and at large text, in a made-up language 40% longer than English, and in each real one |
| Native text | an Android or iOS file lacks a language the app ships, or the declared languages differ from the ARB files |
| Glossary | a never-translate name has been translated |
| Listings | any language is over a store's limit |

- The made-up language is for tests alone and is not in the shipped list.
- The fit test needs a real monospace font. Flutter's test font draws every character as a full block, wider than the app's face, and would fail screens that fit.
- 35 test files find widgets by their English text. The harness pins English, so they keep passing; none needs rewriting.
- A string counts as covered only through the screens that use it, so the 80% minimum is measured without the generated code.

## 8. Andrew's decisions, 2026-12-23

1. **Spanish first, and the group order in 1.3.** Yes. French, first in the backlog until now, moves to group 2.
2. **How far to go.** Spanish and group 2 are committed; groups 3 and 4 are decided from how those four do (ID-1052).
3. **Doubtful safety strings shipping in English.** No. Every string in a language is translated, and the language waits until every safety string is confirmed (section 6).
4. **The ABOUT link** in 4.1. Yes.
5. **A LANGUAGE option in SETTINGS**, last, teal, with a world icon (4.2). Added by Andrew.
6. **The email language is set in WATCHDOG**, defaulting to the device's language on iOS and Android (4.3).
7. **Screen names and the app log are translated**; the router log isn't (3.7 and 3.8). COPY copies the app log as it is.
8. **README and quick start are translated** into each language, so HELP is too (3.9).

## 9. The work, in order

Spanish is one build and one release (Andrew, 2026-12-23, in place of the ten builds first planned here). The order is BACKLOG.md's: Spanish and its emails in Current Release, then French, Portuguese and German in Next Release.

### 9.1 The app in Spanish: one build

| Step | Item | What |
| --- | --- | --- |
| 1 | ID-1040 | Plain English, from the approved list |
| 2 | ID-442 | All the app's text moves into the English file, in the order below |
| 3 | ID-1046 | Home screen widgets, native text, declared languages, background refresh |
| 4 | ID-1047 | The LANGUAGE option in SETTINGS |
| 5 | ID-444 | Spanish in the app, its checks, and the ABOUT link |
| 6 | ID-1055 | README and quick start in Spanish, opened by HELP |
| 7 | ID-1048 | The listing tools and workflows take several languages |
| 8 | ID-446 | The shorter English base text, and the Spanish listings in both stores |

ID-442 goes one screen at a time:

1. The mechanism, `Msg`, the tests in section 7, and STANDALONE as the pilot. It needs no router, so it can be checked without a login.
2. Shared parts: menu, drawer, common fields, error dialogs, paywall, quick start offer, router login.
3. MANAGE and WATCHDOG, with their services.
4. DEVICES, with its services.
5. DNS and NETWORK.
6. SETTINGS, ABOUT, APP LOG, and the frame of ROUTER LOG.

How one large build is kept safe:

- The full tests run after each screen, and the next screen waits until they pass.
- The changed files are copied to a folder outside the repository after each screen. That is the same PC, so it guards against a bad edit, not a lost disk.
- The English app works throughout, so an urgent fix can be released between screens. Spanish is declared to the phone, and so offered to users, only in step 5.
- Some of section 11 can only be seen in CI, and one build would leave that to the end. After the pilot I recommend trying it on a throwaway branch (CHANGE-PROCESS.md section 8), if Andrew agrees at the time.

What needs Andrew: approving the plain English list; reading the safety warnings translated back from Spanish; logging the emulator in to the router; approving the shorter store text and the play block; checking that Google's automatic translation is off, and adding the Spanish name and description for the unlock in both stores; and `/model opus` for the review pass.

A rough size: about 1,500 user-facing strings, give or take 30%, from a line-based count on 2026-12-22. The "no English in the code" test gives the real figure at the pilot.

### 9.2 After Spanish: one build for each line

| Order | Item | What |
| --- | --- | --- |
| 1 | ID-1051 | Router emails in the language chosen in WATCHDOG (4.3), Spanish first. A build of its own, because it changes the script that keeps the VPNs up |
| 2 | ID-462 | The iOS app is sold in France, once the encryption declaration is accepted. It comes before French because a French App Store listing does little in France until then. It isn't language work, and its two `Info.plist` keys can go in the French build |
| 3 | ID-443 | French: app, emails, README and both listings |
| 4 | ID-1049 | Portuguese (Brazil): app, emails, README and both listings |
| 5 | ID-1050 | German: app, emails, README and both listings |

If the declaration is still waiting when Spanish is out, French goes ahead without it.

ID-462 in full, as it stood in the backlog: Split from ID-430 on 2026-10-20, Andrew's decision: France is left out of the first App Store release so the declaration can't delay it. Selling in France needs the declaration uploaded in App Store Connect (`app-store/export_compliance.md`), then `ITSAppUsesNonExemptEncryption` YES and Apple's `ITSEncryptionExportComplianceCode` in `Info.plist`.

### 9.3 Later

- ID-1052: decide on groups 3 and 4, from how the first four languages do.

### 9.4 What happened to the earlier items

- ID-024, which languages and when: closed 2026-12-23.
- ID-445, Latin American Spanish: closed 2026-12-23 into ID-444.
- ID-443 and ID-444: "a French speaker has read it", and the same for Spanish, became the checks in section 6.
- ID-446: both stores rather than Play alone, translated by Claude from the shorter base text.
- ID-1041 to ID-1045, a screen or two each, were folded into ID-442 on the day they were written.

### 9.5 Slips in the English README (ID-1231)

Found on 2026-12-27 by the German translation, which has each of them right. The line numbers are README.md's on that day.

- 4.2: "browsers like as Firefox" (322), "chose your own adventure", and the quotation around "land mine" that never closes (302).
- 5.3: "DNS STATUS in SETTINGS shows the detail" (512). DNS STATUS is under DNS.
- 5.3.1: "so you can see the what happened" (568).
- 5.4.1: the link reads 4.1 and goes to section 4 (711).
- 5.9: `pia-cfg-wg` for `cfg-pia-wg`, "suppport" (1009), and a comma missing before "your "Don't ask again" choice".
- 5.10: `unlicenced` (1026).
- 5.14: "helps me fixing".
- Contents: 5.4.8 is missing.

## 10. What it costs afterwards

- A new or changed string needs its English, its description and every shipped language in the same build. The tests fail until they are there.
- A changed `SAFETY` string repeats the back-translation in every language.
- A README change that a user would act on is made in every language in the same build. This is likely the largest running cost, as README changes often.
- The glossary grows with the app.
- The play block stays English, and Andrew's approval of it is unchanged.

## 11. Not known yet

- Whether the monospace face on iOS and Android covers Cyrillic and Turkish as expected; groups 3 and 4 start with a look on a device.
- What Play shows as the release note to a Spanish user when only `en-AU` has one.
- Whether generated code is there in time in every CI job, SonarCloud's included (the pilot).
- Whether a language change on Android redraws the app without dropping the router session (the pilot).
- How long Spanish runs against English here. The fit test measures it.

- 2026-12-27: Andrew approved build 633's summary, for its header and commit subject, and the extra store note line on narrow phones. The summary is "the app in German, Dutch, Traditional Chinese and Arabic, and no text cut off on narrow phones". He said not to commit yet.
