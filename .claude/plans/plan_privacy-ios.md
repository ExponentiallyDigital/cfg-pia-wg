# The privacy policy on iPhone and iPad

Andrew asked on 2026-12-28 for a review of `play-store/privacy.html`, to find where it assumes the reader has Android. iOS was added after the first release. The whole page was read against the code that day, and the live page matched the file, apart from what Cloudflare changes. Nothing in the page has been changed: the wording below waits for Andrew.

## What is wrong, and the proposed wording

| # | Section | What it says now | What is true | Rests on |
| --- | --- | --- | --- | --- |
| 1 | 1.4, widget | The widget's three items are in "Android's Keystore-backed secure storage" | On iPhone and iPad they are in the Keychain, readable only while the device is unlocked, and kept for that device alone | `kWidgetKeyIosOptions`, `lib/widget_key.dart` |
| 2 | 1.4, last paragraph | On iPhone and iPad everything on the list "may be included" in a backup | The widget's three items are never restored to another device. The rest is in the backup | the same, and SECURITY.md section 8 |
| 3 | 3 | The app runs in "Android's application security sandbox", and keys come from Android's `SecureRandom` | iOS has its own sandbox. Keys come from Dart's `Random.secure()` on both, so the name is wrong for Android too | `generateWgKeypair`, `lib/pia_service.dart` |
| 4 | 1.1, password field | Every field asks the keyboard not to learn | Android only; iOS has no such request | SECURITY.md section 8 |
| 5 | 1.2 | The sharing library keeps a copy of a shared configuration | Android only: a search of share_plus 13.3.1's iOS source found no copy being made | `lib/share_cache.dart`, the package's source |
| 6 | 1.4, language | "Clearing the app's data" removes the language files | iPhone and iPad have no such button; uninstalling does it | platform behaviour |

Two more faults, on both platforms:

| # | Section | What it says now | What is true | Rests on |
| --- | --- | --- | --- | --- |
| 7 | 1.4 | Doesn't mention the last status the widget showed | With the widget set up, the app keeps the region names, the names of devices on the router, and watchdog notes it last showed. REMOVE leaves them: nothing in `lib/` deletes them | `buildWidgetData`, `lib/widget_bridge.dart` |
| 8 | 1.4, language | Each language file is "a two-letter code" | Traditional Chinese is `zh_Hant` | `kAppLanguages`, `lib/app_language.dart` |

SECURITY.md section 6 has the same fault in "Purchase state is not a credential": it names Google Play and the Google account only. Its section 8 also says "a two-letter code".

### Proposed wording

1. "...three further things are kept in secure storage, which is Keystore-backed on Android and the Keychain on iPhone and iPad, where it can be read only while the device is unlocked: an SSH key..."
2. "On Android, nothing on this list is backed up to Google Drive or copied by Android's transfer to a new phone. On iPhone and iPad, the widget's key, login name and device name are kept for that device alone, so a backup never restores them to another one. Everything else on this list is part of the device's own backup, to iCloud or a computer, as other apps' settings are. The app sends none of it to us or to any company."
3. "The App runs inside the security sandbox that Android or iOS gives each app. The WireGuard keypair made in each session uses the operating system's cryptographically secure random number generator."
4. "Every text field in the app turns off autocorrect and suggestions. On Android it also asks the keyboard not to learn from what you type, and whether a keyboard honours that is up to the keyboard. iPhone and iPad have no such request."
5. "When you share one, it is written to a temporary file, which the app deletes when the share sheet closes. On Android the sharing library also keeps a copy for the app you share it to, which the app deletes when you leave the configuration screen, when the app exits, and when it next starts."
6. "FORGET ROUTER IP leaves them; uninstalling the app removes them, and so does clearing its data on Android."
7. "The app also keeps the last status the widget showed: the regions your tunnels use, the names of devices on your router, and any watchdog note."
8. "Each is a short language code and says nothing about you."

The effective date changes with the text.

## To find out first

- Whether deleting the app from an iPhone also deletes the widget's three Keychain items. iOS is known to leave Keychain items behind, but it has not been tried with this app. If they stay, the policy says so and tells the reader to use REMOVE first. The Simulator on the MacBook can show it.

## For Andrew to decide

- Whether REMOVE should also delete the widget's last status. Recommended: yes, since the reader expects REMOVE to leave nothing of the widget's behind. It is a small app change; without it, wording 7 also says that the status stays until the app is uninstalled.

## After approval

The file is changed, SECURITY.md's two sentences with it, and Andrew uploads the page. It is then read back from the website.

## README section 10 (ID-1273)

### Where else

- Andrew's answer: yes, search SECURITY.md, the privacy page, the store listings and the other README sections, and fix what is found in this build (2026-12-29).

The cause is text written when the app was Android only. Every mention of the Keystore in the project's documents, listings, app strings and code was read on 2026-12-29. Section 5.13, SECURITY.md and the privacy page name both already, and `both_platforms_named_test.dart` holds the last two to it. The store listings don't mention it. ARCHITECTURE.md's introduction, BUILDING.md's table of packages and three comments in `lib/widget_key.dart` named Android only, and are put right. The test now reads section 10 of README too.

The privacy page was corrected in build 635, but README section 10, Privacy, was not. In all twelve READMEs the bullet about the home screen widget says the key and the router's login name are in Keystore-backed secure storage, which is Android only. None says that deleting the app from an iPhone leaves them behind, which was seen on a Simulator on 2026-12-28 (ID-1269). Section 5.13 already names both, so it isn't changed.

Andrew approved this wording on 2026-12-29, and its eleven translations in advance:

> **Only if you add the home screen widget:** the widget's own restricted SSH key, and your router's login name, both in secure storage: Keystore-backed on Android, the Keychain on iPhone and iPad. **REMOVE** deletes both, along with the key on the router. On an iPhone or iPad, deleting the app leaves them in the Keychain, so use REMOVE first.

- It replaces the first two sentences of the bullet. The rest of the bullet, from "A short log of what the widget's background refresh did", stays as it is.
- The bullet is the only one in section 10 of each README that names the Keystore.
- Each translation takes the name of the REMOVE button from the app's own strings, and its word for the Keychain from its section 5.13.
- The translations are still read back against the English before the commit, since the approval was given before they were written. Anything that can't be said the same way in a language is shown to Andrew.
