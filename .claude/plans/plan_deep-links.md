# Plan: links that open the app on a chosen screen (ID-882)

Where it stands is ID-882's `Now:` line in BACKLOG.md, not here. This file holds the design, the decisions, what is not known yet and a dated log. Raised 2026-12-18, while designing the HTML alert email (the mock-up was sent that day): a button in an alert could open WATCHDOG or ROUTER LOG in the app, where today the email can only link to the README.

## What was found on 2026-12-18

Read from the files that day, so the starting point is on record:

- Android has no way in: `android/app/src/main/AndroidManifest.xml` gives `MainActivity` one intent filter, MAIN and LAUNCHER. The `https` entry in `<queries>` lets the app open a browser; it receives nothing.
- iOS has the capability and not the entry: `ios/Runner/Runner.entitlements` holds `com.apple.developer.associated-domains` with `webcredentials:www.exponentiallydigital.com` only, there for saved passwords. `Info.plist` has no URL types. The bundle id is `com.exponentiallydigital.cfgpiawg`; the Team ID is in `app-store/apple-app-site-association` (read on 2026-12-26).
- Dart has nothing to receive a link: `pubspec.yaml` has `url_launcher` and no link package, and `lib/session_controller.dart` names every screen in `AppDestination` (menu, standalone, manageRouter, watchdog, deviceAssignment, network, dns, routerLog, log, settings, about), so a link has a ready list of places to open.
- The Android application id is `com.exponentiallydigital.pia_wireguard_cfga`.

## Design

The address of a link is `https://www.exponentiallydigital.com/app/<screen>`. All fourteen screens have one (Andrew, 2026-12-26):

| Screen | `<screen>` |
| --- | --- |
| Main menu | nothing: `/app/` |
| STANDALONE, MANAGE, WATCHDOG | `standalone`, `manage`, `watchdog` |
| DEVICES, NETWORK, DNS | `devices`, `network`, `dns` |
| DNS SETTINGS, DNS PATHS, DNS STATUS | `dns-settings`, `dns-paths`, `dns-status` |
| ROUTER LOG, APP LOG | `router-log`, `app-log` |
| SETTINGS, ABOUT | `settings`, `about` |

Popups and confirmation boxes have none. The three DNS screens are not in `AppDestination`, so the function that maps a link has to name them beside it, and opening one goes through DNS so that HOME and BACK behave as usual. The fallback page on the website has to answer for every one of these addresses, not only `/app/`. An https address, not a custom scheme such as `cfgpiawg://`, because mail apps strip or refuse custom schemes; this is general knowledge and is to be measured, not assumed (see Not known yet).

- **Android (App Links):** an intent filter on `MainActivity` with `android:autoVerify="true"`, action VIEW, categories DEFAULT and BROWSABLE, scheme https, the host and the path prefix `/app/`. Android then checks `https://www.exponentiallydigital.com/.well-known/assetlinks.json`, which lists the application id and the SHA-256 fingerprint of the signing certificate. With Play App Signing the fingerprint to list is the app signing key's, from Play Console; the upload key's is listed too so a sideloaded release build also verifies.
- **iOS (Universal Links):** add `applinks:www.exponentiallydigital.com` beside the entry already in `Runner.entitlements`, and serve `https://www.exponentiallydigital.com/.well-known/apple-app-site-association` with the Team ID and the bundle id above and the path `/app/*`.
- **The website:** both files at that host, answered directly with no redirect, as JSON; the page at `/app/<screen>` is a short fallback for a device without the app (a link and the store buttons), with no script and no tracking. Andrew publishes these; the app's repository keeps copies of the two JSON files and the fallback page under `docs/` or `blog/` so they are versioned (the folder is Andrew's choice).
- **The app:** a small package that hands Dart the incoming address (`app_links` is the candidate, to be checked before it is chosen: it must not apply the Kotlin Gradle plugin unguarded, which ID-840 is already about, its licence must pass `tool/third_party_notices.dart`, and it must build on Flutter 3.50.3). A pure function maps an address to an `AppDestination` or to nothing, so it is unit-tested without a device; anything not on the list is ignored.
- **The email:** once the app handles the links, the alert's WHAT TO DO steps and a button row open the screen; the plain-text copy carries the same addresses. Until then the email links to the README, and the change to the email is a work item of its own.

Rules the design holds to:

- A link only navigates. Nothing a link says may start, stop, rebuild or change anything on the router, because a forwarded email can be tapped by anyone.
- A link carries no router address, no name, no key and no password.
- The app asks for the router's password where the screen already does; only Andrew logs the emulator in (CONTEXT section 1, ID-856).

## Not known yet

- Whether Gmail's own browser hands a verified link to the app. Andrew reads alerts in Gmail, so this decides whether the feature is worth shipping; it is measured on Android and iPhone with a real alert, and Apple Mail and the system browser are measured beside it.
- How a link interacts with SETTINGS' secure startup, if the app asks to unlock first.
- Whether a link that arrives while the app is already open on another screen should change screen, or ask.
- The signing fingerprints, and whether `www.exponentiallydigital.com` can serve the two files with the right content type and no redirect. The address in the email footer is `exponentiallydigital.com`, without `www`, so the one that redirects to the other is to be read, not assumed.
- Whether the iOS profile needs regenerating for one more associated domain; the capability is already on.

## Testing

- Pure function: every screen name maps, anything else and an empty path map to nothing.
- Android, with no email: `adb shell am start -a android.intent.action.VIEW -d "https://www.exponentiallydigital.com/app/watchdog"` opens WATCHDOG, and `adb shell pm get-app-links com.exponentiallydigital.pia_wireguard_cfga` shows the host as verified.
- iOS needs a real device on TestFlight, which Andrew runs from the Mac.
- Then a real alert read in Gmail on each phone and in Apple Mail.

## Log

- 2026-12-18: raised, with the findings above. Nothing built.

## Read on 2026-12-26

- `exponentiallydigital.com` redirects to `www.exponentiallydigital.com`, so the `www` address in the design is the right one.
- `/.well-known/apple-app-site-association` answers 200, with no content type. `/.well-known/assetlinks.json` and `/app/watchdog` answer 404. A request with `curl`'s own name is refused with 406, so the site filters some clients; that Apple's and Google's checkers get through is not known.
- Since this plan was written the emails are in four languages, and each language's WHAT TO DO would carry the links.

Needed from Andrew: the signing fingerprint from Play Console, and the two files and the fallback page published.

**The fingerprint.** Play Console, the app, then App integrity (under Test and release), App signing: copy the SHA-256 certificate fingerprint of the app signing key and of the upload key. The menu has not been checked in his console.

Read on 2026-12-26: the page is under Protected with Play, App signing, and it gives each fingerprint as a copy button, with a ready-made Digital Asset Links snippet. The upload key's matches the certificate that signed the released build 631. Both website files are written, in `.claude/testing/notes/2026-12-26_website/.well-known/`, for Andrew to upload; the fallback page at `/app/` is built with the item.

**The files**, both written by the build of this item, at `https://www.exponentiallydigital.com/.well-known/`: `assetlinks.json` (new), and `apple-app-site-association` (the copy in `app-store/`, with an `applinks` section added).

**Uploaded by Andrew and checked on 2026-12-26:** both are served at `https://www.exponentiallydigital.com/.well-known/` with status 200 and no redirect, and match the files written. `assetlinks.json` is `application/json`; the Apple file has no content type. Google's Digital Asset Links checker lists the package with both fingerprints, and Apple's cache (`app-site-association.cdn-apple.com`) already holds the new file. Still to do on the site: the fallback page at `/app/`.

**A test build cannot verify a link.** `assetlinks.json` lists the Play app signing key and the upload key only, so a debug install on the emulator is not verified. Before a release, `adb shell am start` with the package named shows that each link opens its screen; verification itself and the email test need a released build, and iPhone a TestFlight one.
