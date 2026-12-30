# BUILDING.md

- [1. Prerequisites](#1-prerequisites)
- [2. Building](#2-building)
  - [2.1. Clean and install dependencies](#21-clean-and-install-dependencies)
    - [2.1.1. Launcher icons](#211-launcher-icons)
    - [2.1.2. Test and run](#212-test-and-run)
    - [2.1.3. App signing \& keystore configuration](#213-app-signing--keystore-configuration)
    - [2.1.4. Local developer set up (One-time)](#214-local-developer-set-up-one-time)
    - [2.1.5. CI/CD environment setup (GitHub Actions)](#215-cicd-environment-setup-github-actions)
    - [2.1.6. Build release APK](#216-build-release-apk)
    - [2.1.7. Local output destinations](#217-local-output-destinations)
    - [2.1.8. Sideload](#218-sideload)
    - [2.1.9. Release: merge, then tag](#219-release-merge-then-tag)
    - [2.1.10. Before the tag, and watching the release](#2110-before-the-tag-and-watching-the-release)
- [3. Package dependencies](#3-package-dependencies)
- [4. Dependency pinning \& reproducible builds](#4-dependency-pinning--reproducible-builds)
  - [4.1. Why this matters](#41-why-this-matters)
    - [4.1.1. The strict mode safeguard](#411-the-strict-mode-safeguard)
    - [4.1.2. When to regenerate lockfiles](#412-when-to-regenerate-lockfiles)
    - [4.1.3. How to regenerate lockfiles](#413-how-to-regenerate-lockfiles)
- [5. Updating GitHub action SHAs](#5-updating-github-action-shas)
  - [5.1. Example transformation](#51-example-transformation)
    - [5.1.1. Why this is a best practice](#511-why-this-is-a-best-practice)
  - [5.2. Reading the output](#52-reading-the-output)
- [6. Build chain \& utility notes](#6-build-chain--utility-notes)
- [7. Alternative: a MacBook, with VS Code](#7-alternative-a-macbook-with-vs-code)

The scripts `build.ps1` / `build.sh` in the `./scripts` folder automate a local build or if you prefer to compile and test the application locally, follow the below steps.

On a Mac, `build.ps1 ipa` builds the iOS app as `build/cfg-pia-wg-v<version>_build<build>.ipa`, signed for App Store Connect by Xcode with the Apple account in Xcode's Settings, Accounts, and `build.ps1 all` builds it after the Android ones. Without `REVENUECAT_IOS_KEY` set, the .ipa has every feature unlocked, so it is for trying on a phone; App Store builds come from `release.yml`.

## 1. Prerequisites

These are for the primary build pathway, Windows with VS Code. Building on a MacBook instead is [7. Alternative: a MacBook, with VS Code](#7-alternative-a-macbook-with-vs-code).

- **Flutter SDK:** the version pinned as `flutter:` under `environment` in `pubspec.yaml`, which every workflow installs; `scripts/build.ps1` and `build.sh` warn when yours differs ([Flutter installation guide](https://flutter.dev/docs/get-started/install))
- **Android SDK / Studio:** [download Android Studio](https://developer.android.com/studio) and configure with Java Development Kit (JDK 25, as the workflows use), also install Android SDK Command-line Tools and check your config with `flutter doctor`
- A connected physical Android device (with USB Debugging enabled) or an active Android Virtual Device (AVD) Emulator.
- In WSL, which `flutter test` uses: `sudo apt install shellcheck`, and [actionlint](https://github.com/rhysd/actionlint/releases). `test/unit/lint_tools_test.dart` runs both on the scripts and the workflows, and skips, saying so, where they aren't installed (ID-1239). `scripts/picture_languages.py` needs `sudo apt install tesseract-ocr` and `tesseract-ocr-<model>` for each language; it names the ones that are missing.
- Optional, to run the security scans before GitHub does: `uv tool install zizmor==1.33.1`, [Scorecard](https://github.com/ossf/scorecard/releases) on your `PATH` (checked against its checksum file). Then `zizmor --offline .github/workflows`, `sh scripts/mobsfscan.sh` in WSL and `scorecard --repo=github.com/ExponentiallyDigital/cfg-pia-wg`, which reads `main` and needs a token in `GITHUB_AUTH_TOKEN`. Snyk is in `scripts/release-preflight.sh`.
- Optional, to redraw the README and store pictures of the screens that changed (`python scripts/redraw-pictures.py 05.01 06.01`, or `--all`; Windows only): numpy and Pillow. PyTorch makes the check for missing characters far quicker, about a minute on an NVIDIA graphics card: `python -m pip install --index-url https://download.pytorch.org/whl/cu132 "torch==2.16.0+cu132"`, a download of about 2.3 GB. Then `python -c "import torch; print(torch.cuda.is_available())"` prints `True`. Without a card, `python -m pip install torch` still helps.
- mobsfscan runs in WSL or Linux only, never the Windows build of it, which silently skips its semgrep rules (ID-1029). Install it once in WSL with `sudo apt install python3-venv`, `python3 -m venv ~/.venvs/mobsfscan` and `~/.venvs/mobsfscan/bin/pip install mobsfscan==1.2.0`, then run `wsl.exe sh scripts/mobsfscan.sh` from the repository's root.

## 2. Building

A shell script `build-optimisation` is included in the ./scripts folder, this can be used to set up the build environment for 8, 16, 32, 64 GB RAM configuations. It could significantly speed up building/debugging runs.

> [!CAUTION]
> Please fully understand what the script does **before** use, as it makes fundamental changes to your build environment!

### 2.1. Clean and install dependencies

Clean the build environment and pull the tracking package constraints defined within the project manifests:

```bash
flutter clean
flutter pub get --enforce-lockfile
```

#### 2.1.1. Launcher icons

The launcher icons are ordinary files in the project, so there is nothing to generate before a build. Android's are under `android/app/src/main/res/` (the `mipmap-*` and `drawable-*` folders), and iOS's are in `ios/Runner/Assets.xcassets/AppIcon.appiconset/`, with light, dark and tinted sets.

When the artwork changes, make the new files with Android Studio's Image Asset Studio and Xcode's asset catalogue and commit them. The source artwork is in `assets/icon/` and `assets/ios_icon/`.

#### 2.1.2. Test and run

The command `fcr` belongs to the `flutter_coverage_report` package. It is a fantastic pure-Dart tool that takes your dense, ugly lcov.info file and parses it into a sleek, interactive HTML webpage right in your browser. Install via

```bash
dart pub global activate flutter_coverage_report
```

Execute tests and run a hot-reloaded debug instance directly onto your attached mobile/emulated device:

```bash
flutter analyze
flutter test --coverage
fcr coverage/lcov.info --open ## creates & opens ./coverage/coverage-report.html
flutter run -d <device_id>    ## get your device ID via "flutter devices"
```

On Windows, the tests that run the router scripts, and the project's own scripts and hooks, start their shell in WSL if a Linux is installed there, and in Git Bash if not. The difference is time, not results: the whole suite took 218 seconds with Git Bash and 34 seconds through WSL, measured 2026-10-13, because Git Bash starts processes slowly and those tests start thousands of them. Nothing needs setting up beyond WSL itself; any Ubuntu has the tools the router scripts use, and the project's own need `git`, `jq` and `python3` there too. A few tests run the Claude Code hooks in Git Bash whatever WSL has, since that is where the hooks really run, so `git`, `jq` and `sh` are also needed on the Windows PATH itself: Git for Windows gives `git` and `sh` and `winget install jqlang.jq` gives `jq`. A machine without them fails `test/unit/required_tools_test.dart` and names what to install, rather than skipping those tests and reporting a pass, so a green local run is the run CI does (ID-709). To run them in Git Bash anyway, for example to rule WSL out when a script test behaves differently:

```bash
CFG_TEST_SHELL=gitbash flutter test
```

**The safety files' branch floors.** `scripts/branch_floors.py` fails when the guard or watchdog files drop below their branch coverage: `lib/fail_closed_guard.dart` 97%, `lib/router_watchdog.dart` 93% and `lib/merlin_guard.dart` 80%. `sh scripts/full-test.sh --coverage` and the pull request's checks run it.

**Line and branch coverage.** `flutter test --coverage` and `fcr`, above, give line coverage, which is what SonarCloud scores and the Coverage badge shows. Branch coverage, how many of each `if`, `?:`, `??` and `?.` were taken both ways, is a report of its own, and a file can have every line run and half its branches untried. It needs `genhtml` from lcov 2.0 or newer, so on Windows run it in WSL (`sudo apt-get install lcov` once), from the repository root:

```bash
scripts/coverage-html.sh             ## runs the tests with branch data, writes coverage/html/index.html
scripts/coverage-html.sh --no-test   ## the same report from the coverage/lcov.info already there
```

It prints the line and branch totals and the report's path. The script is these three steps, for when you want them by hand:

```bash
flutter test --coverage --branch-coverage
sed '/^SF:/ s#\\#/#g' coverage/lcov.info > coverage/lcov.fixed.info   ## Windows writes backslashes in the paths, which Linux cannot open
genhtml --branch-coverage --ignore-errors inconsistent,corrupt coverage/lcov.fixed.info -o coverage/html
```

`--ignore-errors inconsistent,corrupt` is needed because Dart records some branches on lines that have no line record (an `if` straight after an `await`, for one), which `genhtml` refuses without it: `(inconsistent) ... location has branchcov but no linecov data`. About 500 lines in 50 files are like that, measured 2026-11-25, and they show no line data in the report while their branches still count. The figures that day were 90.4% of branches (3709 of 4104) against 96.4% of lines by `genhtml`'s count, whose line total differs a little from the 97.24% in README, since it leaves those lines out. Many untaken branches are not worth a test (a platform check, a null guard that cannot be reached), so there is no target for the whole tree, and branches are read to find the files where a condition is only ever tried one way. The weakest on that day were `standalone_config_screen.dart`, `router_log_screen.dart`, `slot_params_editor.dart` and `slot_modal.dart`, at 76% to 80%. In CI the quality job runs the same report after the tests, uploads it as the `coverage-report` artifact for 14 days and writes the totals to the run's summary, and it cannot fail the job. SonarCloud is given the line records only, with the branch records taken out, so its figures are what they were (ID-718, ID-719).

You may need to install the Android emulator for `flutter run` to execute

```bash
sudo apt install google-android-emulator-installer
emulator -list-avds       ## show emulated devices
emulator -avd Pixel_7_Pro ## replace Pixel_7_Pro with your device name
flutter devices           ## check it is installed
```

A debug build made without the store key has everything unlocked, so it can't show the purchase. `sh scripts/emulator-app.sh` builds the debug app with the key in `secrets/revenuecat_android_key` and installs it on the running emulator, and does nothing without the key (ID-1127). ABOUT then reads "licensed" or "unlicenced" where a keyless build reads "homegrown". Installing restarts the app, so it is logged out of the router afterwards.

#### 2.1.3. App signing & keystore configuration

To ensure that both local release builds and GitHub Actions CI builds produce matching digital signatures, this project uses a unified keystore strategy. This allows Android devices to accept over-the-top APK installations (sideloading updates) without requiring a manual uninstall first.

> [!CAUTION]
> Android strictly enforces that every APK update must be signed by the exact same certificate as the installed version. Mixing a debug-signed local APK with a release-signed CI APK (or vice versa) results in an `INSTALL_FAILED_UPDATE_INCOMPATIBLE` rejection.

#### 2.1.4. Local developer set up (One-time)

1. **Generate the keystore:** execute the following command to generate a 2048-bit RSA key pair valid for 10,000 days:

   ```bash
   keytool -genkey -v -keystore release.jks -alias pia-wireguard \
       -keyalg RSA -keysize 2048 -validity 10000
   ```

2. Secure the keystore file: move release.jks completely OUTSIDE of the repository folder (e.g., place it securely in your user home directory: ~/.android/). Never commit a .jks file to source control.

3. Configure local environment credentials: create a local configuration file named android/key.properties (this file is already safely ignored by .gitignore) and provide the exact absolute path and passwords:

   ```ini
   storeFile=/Users/YOUR_USERNAME/.android/release.jks
   storePassword=YOUR_STORE_PASSWORD
   keyAlias=pia-wireguard
   keyPassword=YOUR_KEY_PASSWORD
   ```

#### 2.1.5. CI/CD environment setup (GitHub Actions)

The `release.yml` workflow is designed to dynamically assemble this footprint before compilation so developers and automation stay perfectly in sync:

1. **Base64 encode the keystore**: to inject the binary keystore into GitHub without committing it, encode it to a clean text blob and copy it to your clipboard:
   - **macOS**: `base64 -i release.jks | pbcopy`
   - **Linux**: `base64 -w 0 release.jks`
   - **Windows (PowerShell)**: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("release.jks")) | Set-Clipboard`

2. Add repository secrets: in your GitHub Repository, navigate to Settings > Secrets and variables > Actions and create four secrets using the values you created above:
   - KEYSTORE_BASE64 (The string blob copied from the base64 command)
   - KEYSTORE_PASSWORD
   - KEY_ALIAS
   - KEY_PASSWORD

The pipeline will decode the base64 asset and provision a temporary `key.properties` dynamically before it builds, and deletes both straight afterwards.

The signing and store secrets belong in two **environments** (Settings > Environments), not in the repository, so that only a run from a branch or tag you trust can read them (ID-919):

- `store-upload`, open to `main`, `dev` and `v*` tags. `release.yml`, `play_listing.yml`, `app_store_listing.yml` and every promotion but a production one use it.
  - **No other branch may use the signing keys or the store logins,** a temporary `try/` branch included: on 26 December 2026 three workflows started from one were refused (ID-1219). Try the change from `dev` instead if you can.
  - **To allow another branch for a trial:** repository **Settings** > **Environments** > **store-upload** > **Deployment branches and tags** > **Add deployment branch or tag rule**, and type the branch's exact name. Only Andrew does this. While the rule is there, any code on that branch can use the keys and logins, so remove the rule as soon as the trial ends, and list both in the release report.
  - **To see what is allowed now:** `gh api repos/ExponentiallyDigital/cfg-pia-wg/environments/store-upload/deployment-branch-policies --jq '.branch_policies[].name'`, which should print `dev`, `main` and `v*`.
- `store-production`, open to `main` only, with you as the required reviewer. A production promotion uses it, so that run stops until you approve it. Leave "Prevent self-review" off, or you can't approve your own.

GitHub can't show a secret again once it's saved, so to move one you add it to the environment from your own copy, and then delete the repository's. The same secret in both places is protected in neither. `store-upload` needs `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`, `APP_REVIEW_PHONE`, `PLAY_CONSOLE_JSON_KEY`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID` and `APP_STORE_CONNECT_API_KEY`; `store-production` needs the last four.

The rules under Settings > Rules > Rulesets are the other half: `main` changes by pull request with the checks passed, neither `main` nor `dev` can be force-pushed or deleted, and a `v*` tag can be made only by an admin and never moved. `scripts/check-repo-gates.sh` reads all of it every Monday and fails if any of it has gone.

`main` requires seven checks: Quality & static analysis, OSV dependency scan / osv-scan, Build debug APK, Build release bundle, MobSF security scan, CodeQL (actions) and CodeQL (java-kotlin). An eighth, "iOS simulator build", was taken out on 2026-12-27 when the job itself went (ID-1251), and it stays out. A required check that no workflow runs any more holds every pull request for ever, so a job is taken out of this list with the change that removes it.

The scheduled workflows need two more things:

- `pia_key_check.yml` emails when PIA's server list key changes, through Gmail's SMTP. It needs three repository secrets: `SMTP_USERNAME` (the sending Google account, also the From address), `SMTP_PASSWORD` (an app password for that account) and `MAIL_TO`.
- `weekly_updates.yml` opens pull requests into `dev`, so it needs **Allow GitHub Actions to create and approve pull requests** ticked under Settings > Actions > General > Workflow permissions.

#### 2.1.6. Build release APK

Once your local `android/key.properties` or GitHub Repository Secrets are mapped out (see header comments in `android\app\build.gradle.kts`), create a stand-alone production compilation targeted for distribution:

```bash
flutter build apk --release
```

#### 2.1.7. Local output destinations

- Standard Flutter pipeline archive: build/app/outputs/flutter-apk/app-release.apk
- Gradle pipeline build output: build/app/outputs/apk/release/cfg-pia-wg-release.apk

#### 2.1.8. Sideload

To push the compiled app to your phone via Android Debug Bridge (ADB):

```bash
adb install build/app/outputs/flutter-apk/app-release.apk
```

#### 2.1.9. Release: merge, then tag

A release is a version tag pushed to GitHub. The tag starts `release.yml`, which runs the quality and security checks and, beside them, builds and signs the Android bundle and the iOS archive. Each release job then waits for every check to pass before it uploads anything: the app bundle to the Play internal track, the build to TestFlight, and the GitHub release. A failed check ends the job at that wait, with nothing published.

1. Merge `dev` into `main` through a pull request. **GitHub names the merge after the pull request** (ID-1339): the repository's setting for a merge commit is "Pull request title", with nothing under it (`merge_commit_title` is `PR_TITLE` and `merge_commit_message` is `BLANK`). Until build 638 it was "Merge message" with the title below (`MERGE_MESSAGE` and `PR_TITLE`), so each release was called "Merge pull request #128 from..." on the Actions page. To read it: `gh api repos/ExponentiallyDigital/cfg-pia-wg --jq '.merge_commit_title, .merge_commit_message'`.
2. Read the version in `pubspec.yaml` on `main`, for example `version: 0.8.80+450`. The tag is `v` followed by the part before the `+`: `v0.8.80`. The part after it is the build number, which Play calls the version code.
3. Tag the merge commit and push the tag:

```bash
git checkout main
git pull
grep '^version:' pubspec.yaml
git tag v0.8.80
git push origin v0.8.80
```

`origin` has two push URLs, GitHub and the backup drive `G:`, so a plain `git push origin` sends to both. A failed push names the URL that failed in its output: read it before saying why.

The GitHub release notes are every CHANGELOG block newer than the previous tag, so a tag that names the wrong version publishes the wrong notes. The release's first job, **Tag matches pubspec.yaml**, fails within seconds when the tag is not `v` followed by the version in `pubspec.yaml`, before anything is built or uploaded (ID-062). Its error names the right tag. To recover, delete the wrong tag locally and on the remotes, then tag the same commit correctly:

```bash
git tag -d v0.8.78
git push origin :refs/tags/v0.8.78
```

GitHub refuses the second command while the rule on `v*` tags is on, which is the point of the rule: switch it off in Settings > Rules > Rulesets, delete the tag, and switch it on again.

Play accepts each version code once. Once a build's upload has succeeded, a second tag for the same build fails at the upload, so fix that release's tag and notes on GitHub rather than running the release again.

#### 2.1.10. Before the tag, and watching the release

**A release Andrew asks for, in order** (ID-982). The scripts do the steps that follow and print each one; what is left to do by hand is when one stops.

1. `git fetch origin`, `dev` brought up to date, the full `flutter test` and the whole-project `flutter analyze --fatal-infos` passing.
2. CHANGE-PROCESS.md section 8 steps 1 to 4: the header's summary, the `play` fence, the commit, then the next block and the version bump, uncommitted.
3. `git push origin dev`, and the dev-to-main pull request.
4. `sh scripts/watch-pr.sh <pull request number>`, run by Claude with the Monitor tool so that each line is read as it comes (ID-1252): the pull request's checks, read job by job and step by step. A step that has failed in a job still running cancels the run and re-runs its failed jobs once (step 4 below); a download error, a 429 or an unresolved host is re-run once; a job no runner took is re-run up to four times, as `rerun_unacquired.yml` does; anything else stops it with the log. It ends `every check passed` only when SonarCloud, CodeQL and the rest have passed too. A step that runs well past its recorded times is named with a `SLOW STEP` line, once, and left running: more than half as long again as its longest recent time, and at least two minutes more (`scripts/ci-data/ci-step-times.csv`, ID-1241).

   For a release's pull request it also starts the **early iPhone build** (ID-1345), a run of `release.yml` on `dev` with `iphone_only`, titled "Early iPhone build - v0.8.268". It builds and signs the iPhone app beside the checks and keeps it, and sends nothing to Apple. The release of the same code then sends that build from a Linux machine, and asks for a Mac only when there is none to send or Apple doesn't take it. When SonarCloud finds something, the fix is the next build and the early one is never used. If it can't be started the script says so, and the release builds the app itself.
5. The router claim check on the test router, run during testing and again before each release (ID-1168): `/bin/sh /jffs/cfg-pia-wg/check-claims.sh quick`, every line `PASS`. It needs Andrew's yes for router work, or he runs it.
6. `sh scripts/release-preflight.sh <pull request number>`, after the checks, since SonarCloud has nothing to read before them (ID-988): every line `ok` (a `note` about pictures is a fact, not a failure), or the cause named and fixed first. It checks that the `gh` login can approve production, that no release run is going, that `pubspec.yaml` and the newest block agree, the play note's length, SonarCloud's two counts, and whether the store screenshots or listing text changed. When code in `lib/`, `scripts/`, `android/` or `ios/` changed since the last tag, it also runs Snyk's code scan on a copy of that commit, and fails on anything not in `scripts/snyk-known.txt`; the same code is scanned once, and a `skip` line means the scan did not run, usually because the Snyk tool is signed out (`snyk auth`) or the month's scans are used up. Merge with a merge commit when it passes.
7. `sh scripts/drive-release.sh <build>`, which can be started again with the same command at any point: it watches what is still going and doesn't repeat what has passed (ID-1294). It tags, watches the release run job by job, publishes both listings when a picture or the listing text changed, promotes to alpha, beta and production on both stores, approves production once with the login, and reads each store's answer back from the production run's log. It names a slow step as step 4 does, and cancels nothing. When it is done, or stops, it sends Andrew one email from GitHub (`release_report.yml`, ID-1340) with each step's time, the total and what was retried; if the email fails, the release is still done. It stops, naming the cause and the log's last lines, on anything its policy does not re-run once: a download error, a 429, a job no runner took, an unresolved host, and Apple's 401 on a promotion.

   **When Andrew wants to try the test builds before production, run it one stage at a time** (ID-1211): `sh scripts/drive-release.sh <build> auto <stage>`, the stage being `tag`, `listings`, `alpha`, `beta` and then `production`. Each one ends by naming the next, and stops if the one before it hasn't happened. Without a stage it runs them all.
8. Count the failures: `python scripts/failure_count.py`, for the review. It counts the whole log by kind and day, and lists Andrew's corrections with where each was captured (ID-1221).
9. List what is waiting at Apple, before saying what is: `gh workflow run app_store_listing.yml --ref main -f waiting_only=true`, and read its last step. It counts app versions, beta builds and the purchase's wording, and changes nothing there; a line that starts with `?` is one Apple's API doesn't settle, so read that one on its page (ID-1256: two were reported where four were waiting).
10. Report the release, and offer the review if Andrew corrected something (CONTEXT.md section 1.1). The report has:
   - **each store's state in its own words, and where it was read:** the run's log, the console's page or the public page (ID-1217). A log or Apple's API alone is not a store's state: on 2026-12-26 the API called the purchase's Chinese wording a draft while App Store Connect showed it "Waiting for Review". When the promotion warned about a purchase language, its state is read from the purchase's page and given here;
   - **every setting changed outside the repository since the last release** (ID-1212): what it was, what it became, and whether it went back, or "none". That covers the store consoles, RevenueCat, GitHub's settings and caches, and the router. On 2026-12-26 the list would have held the `store-upload` branch rule added and removed, RevenueCat's "Sandbox testing access" put back to Anybody, the Play Console's trader status and AI asset declarations, 0.8.261 taken out of App Review, and ten GitHub caches deleted.

A tag can't be made again for the same version, and a signed release build can fail where every check on the pull request passed: v0.8.214's Android build ran out of memory in R8 on 2026-11-17 (ID-622), and the release became v0.8.215. So:

1. **Before the tag, when the signing keys or store secrets, the release workflow, or the machine or Xcode it builds on changed**, run a trial build on `dev`, with Andrew's yes: `release.yml` builds and signs both apps and publishes nothing. An ordinary release needs none, a Flutter, Gradle or package update included, because the pull request builds a release bundle (ID-623, ID-953). Run the full `flutter test` first, since a trial build costs 10 minutes or more and CI runs the same tests. Push `dev` first, since the run reads GitHub's copy:

   ```bash
   gh workflow run release.yml --ref dev -f dry_run=true -f tag_name=v0.8.215
   ```

   `tag_name` is `v` and the version in `pubspec.yaml` on `dev`; without it the first job fails within seconds. The trial build makes the signed Android bundle and the signed iOS build, and skips the Play upload, the GitHub release and, unless `testflight` is set, the TestFlight upload. Tag only when its Android job passes. CONTEXT.md section 1 holds the rule (ID-416). The pull request's bundle is signed with a throwaway key, so a trial build is the only one before the tag that uses the real ones.
2. **Run one release-workflow run at a time.** Each iOS job creates certificates in the Apple account and revokes its development ones at the end. Since ID-625 GitHub queues the iOS jobs, one at a time, but it keeps only one waiting: a third job replaces the second, and a tag's iOS job could be the one dropped. So before a tag, a trial build or a re-run, `gh run list --workflow release.yml --limit 5` should still show nothing `in_progress`, except an "Early iPhone build" of the version being released, which the tag's run waits for and uses (ID-1345).
3. **After the tag, watch the run yourself, about every 20 seconds, and act on each result as it arrives:** `gh run view <id> --json status,conclusion,jobs`. Work out how long a job has left from its step's `started_at` and what the step does, never from when the job began.
4. **A step that has failed while its job goes on running** is acted on at once, not waited out. A pull request's checks publish nothing, so `gh run cancel <id>` and then `gh run rerun <id> --failed` is safe: on 2026-12-21 the iOS simulator job's test step failed at its 20-minute limit and the runner then spent 20 more minutes in clean-up steps, 13 of them after the failure had been seen (ID-909). A release run is not cancelled (step 5). **A check that failed on a download error**, an HTTP 429 from Maven Central for example, is re-run with `gh run rerun <id> --failed`. `gh` refuses while the run is in progress, so wait for it to complete. The same goes for an iOS job that GitHub cancels with "The job was not acquired by Runner of type hosted" after waiting 20 minutes for a macOS runner (2026-11-18, a capacity shortage): nothing ran, so re-run the failed job.
5. **Don't cancel the run to hurry it.** Since ID-624 the iOS job stops waiting for the GitHub release as soon as the Android job has failed or been cancelled, so a failed release no longer holds a macOS runner for 30 minutes. A force-cancel still skips the clean-up steps that revoke the certificates the run made.
6. **Publish changed listings before promoting** (ID-979, ID-1064). A tag run and a promotion send builds only, never the store screenshots or listing text. When one of the files in `LISTING_PATHS` (`scripts/release-lib.sh`) differs from the previous tag, run both listing workflows on `main` after the merge and watch them to the end: `gh workflow run app_store_listing.yml --ref main` first, since the production promotion in step 7 uses the editable version it creates or reuses, and `gh workflow run play_listing.yml --ref main`. `-f check_only=true` sends nothing and is safe to run first, and `-f rehearse=true` on `play_listing.yml` does everything but publish: Google Play checks the edit, and it is deleted. Each run sends only the pictures its store doesn't have already, and prints how many it kept and sent for each set (ID-1350). The App Store run ends only when Apple has finished with every picture (ID-1267): one that fails, or is still unfinished after 8 minutes, is sent again up to twice and named, and the run fails if any is unfinished after 25 minutes, since Apple would refuse the version.

   **If the Play Console holds the changes back** (first seen on 2026-12-26, after many releases without it, so Google most likely changed it): Publishing overview shows "Issues found with your changes". That day it was "Incomplete app-level trader status declaration": **View issue**, **Complete declaration**, confirm the trader status (it was already set to **Yes, my trader status applies to this app**, from the developer account) and **Save**, which sent the changes to review. Andrew makes that declaration. Saving a listing by hand also asked for an **AI asset declaration**, answered **Don't label assets** on his say.
7. **Promote, with a dry run first when Andrew wants one.** The order is internal to alpha, alpha to beta, beta to production, and `promote.yml` refuses production from any track but beta (ID-1211). A dry run is a promotion that shows what would move and moves nothing; the term means only that (ID-953):

   ```bash
   gh workflow run promote.yml -f build=585 -f source_track=beta -f target_track='** PRODUCTION **' -f stores=both -f dry_run=true
   ```

   Read what each store says it would do, then run it again with `dry_run=false`. That run stops at **Waiting**, because production has its own environment (ID-919). When Andrew asked for the release, his asking is the approval and Claude gives it with his `gh` login (ID-963); by hand it is Review deployments > store-production > Approve and deploy on the run's page:

   ```bash
   env=$(env -u GITHUB_TOKEN -u GH_TOKEN gh api repos/ExponentiallyDigital/cfg-pia-wg/actions/runs/<id>/pending_deployments --jq '.[0].environment.id')
   env -u GITHUB_TOKEN -u GH_TOKEN gh api -X POST repos/ExponentiallyDigital/cfg-pia-wg/actions/runs/<id>/pending_deployments -F "environment_ids[]=$env" -f state=approved -f comment="Release asked for by Andrew"
   ```

   Both calls take `GITHUB_TOKEN` and `GH_TOKEN` away, so `gh` uses the login's own token, as build 619's approval did on 2026-12-19. Andrew's `GITHUB_TOKEN` is a token for the pin updates that has worked for months and was never meant to review deployments: that call only appeared with the production environment (ID-919), and with the variable set it is refused with a 403 ("Resource not accessible by personal access token", seen 2026-12-21). This step was first written without the prefix, although 619's approval had run with both variables emptied (ID-981).

   Google Play goes to production. The App Store version is created, the build attached and the version sent to App Review, and it releases when Apple approves.

   **How long the stores' reviews take** is in [scripts/ci-data/store-review-times.csv](scripts/ci-data/store-review-times.csv), a row for each release and store (ID-1312). `python scripts/store_review_times.py` prints the average, minimum and maximum, and its `add` puts in a new time. A release that follows while the last one still waits on App Review can't make its App Store version, so read the last one's status first.

   **To let a new release past one that is still waiting,** and only when Andrew says so: App Store Connect > the app > App Review > the submission's date > Cancel Submission > Confirm. The version then reads "Developer Rejected", which the next promotion takes over and gives the new number. No script does this. The new release's store note has to carry the withdrawn one's lines too, since iPhone users never got them. Done on 26 December 2026 and for 0.8.267 on 31 December 2026.

**Adding a country to the App Store takes two lists.** The app's own availability does not carry to the unlock purchase: tick the country under Pricing and Availability for the app, and under In-App Purchases > Router features > Availability for the purchase. France was ticked for the app alone on 23 December 2026, and until 25 December the unlock could not be bought there (ID-1133).

**A new language of the unlock purchase is submitted on its own.** It doesn't go to App Review with the app version, so open the purchase, choose Add for Review and Submit for Review (ID-1139). Chinese stayed behind 0.8.261 on 26 December 2026. The production promotion reads every language after sending the version. It **fails** on one that was refused: correct it, submit it, and run the promotion again with stores set to App Store only. It only **warns** about one that Apple's API calls a draft, because the API says that of a language waiting for review too (ID-1209): read its state on the purchase's page, submit it if it was never sent, and put what the page says in the release report. App Store Connect offers no button to add a language while another is "Waiting for Review" or "In Review". Cancel Submission on that submission's own page brings the button back within a minute, and everything in it has to be sent again (seen 27 December 2026).

---

## 3. Package dependencies

Direct dependencies only; see `pubspec.lock` for the resolved transitive graph and `THIRD-PARTY-NOTICES.md` for licences.

| Package                  | Purpose                                                                                   |
| ------------------------ | ----------------------------------------------------------------------------------------- |
| `dartssh2`               | SSH connection to the router - every slot and watchdog operation runs over it             |
| `flutter_secure_storage` | Secure storage (Android's Keystore, the iPhone's Keychain) for the optional home screen widget's key and router login name |
| `home_widget`            | Writes what the home screen widget shows, and redraws it                                  |
| `http`                   | HTTP REST connection pipelines to PIA APIs                                                |
| `package_info_plus`      | Querying app package metadata dynamically from `pubspec.yaml` for version reporting       |
| `path_provider`          | Platform directories for saving a generated config                                        |
| `pinenacl`               | Ed25519 keypair for the optional home screen widget's restricted SSH key                  |
| `purchases_flutter`      | In-app purchase through RevenueCat, read only by `lib/entitlement.dart`                   |
| `share_plus`             | Share/save config file via Android share sheet                                            |
| `file_picker`            | The phone's own save window, for downloading a log                                        |
| `url_launcher`           | Opens external links - help, GitHub issues, donations, the Play Store listing             |
| `workmanager`            | The home screen widget's background refresh, every 15 minutes and from its refresh button |
| `x25519`                 | Ephemeral WireGuard keypair generation                                                    |

## 4. Dependency pinning & reproducible builds

Project and build-toolchain dependencies are strictly pinned to mitigate supply-chain vulnerabilities and ensure fully reproducible, deterministic builds across all local environments and CI/CD pipelines.

In `android\app\build.gradle.kts` we utilise Gradle's dependency locking feature enforced in **Strict Mode** (`LockMode.STRICT`). This guarantees that dynamic versions or changing dependencies cannot secretly pull in untested, unreviewed, or malicious updates. The build environment remains identical for every developer, every time.

### 4.1. Why this matters

- **Supply-chain security**: prevents "dependency confusion" or compromised upstream updates from automatically making their way into our builds.
- **Consistency**: eliminates the infamous "it works on my machine" dilemma by freezing the entire dependency graph—including transitive dependencies.
- **Auditability**: changes to dependencies appear clearly in pull request diffs, allowing reviewers to catch unintended upgrades.

#### 4.1.1. The strict mode safeguard

If a dependency version is changed or a new package is added _without_ updating the lockfiles, the local build and CI/CD pipeline will intentionally crash with an error resembling:

> `> Resolved dependency 'androidx.core:core-ktx:1.12.0' which is not configured in the lockfile.`

This is expected and correct behavior designed to block untracked dependency updates from making it into production.

#### 4.1.2. When to regenerate lockfiles

You must regenerate the Gradle lockfiles whenever you:

1. Add a new package or dependency to build.gradle.
2. **Add a Flutter plugin with native Android code** - `flutter pub add` alone is not enough. The plugin drags its own Android dependencies into the Gradle graph, and the build fails until they are locked. Adding `in_app_review` pulled in the Play review library and three Play Services artifacts.
3. Update the version of an existing package. eg via `flutter pub upgrade | flutter pub upgrade --major-versions`.
4. Modify or upgrade build plugins.

#### 4.1.3. How to regenerate lockfiles

From the project root folder, execute the appropriate command for your operating system to update the three lockfiles:

CMD/PS1

```DOS
.\android\gradlew -p android :dependencies :app:dependencies --write-locks
```

Linux

```bash
./android/gradlew -p android :dependencies :app:dependencies --write-locks
```

> [!NOTE]
> After running this command, make sure to commit the updated lockfiles (\*.lockfile) to Git along with your build.gradle changes. If the lockfiles are missing or out of sync, the CI/CD pipeline will fail the build.

## 5. Updating GitHub action SHAs

The `scripts\pin-actions-latest.sh/ps1` scripts automate the process of hardening GitHub Actions by pinning them to secure commit SHAs, then check every pin. `build.ps1` and `build.sh` run them only when you add `-updatepins`, as in `build.ps1 debug -updatepins`, and then stop the build if a pin does not match its tag. Without it a build leaves the workflow files alone and checks no pin.

For each action in `.github/workflows/*.yml` the script finds the highest semver tag that was released at least seven days ago, through the GitHub API, resolves it to a full commit SHA, and rewrites the line in place. Both are cached for 24 hours in the untracked `.github/pin-cache.json`, and a cached SHA is only reused for the tag it was resolved from. When the API cannot answer (offline, rate limited, or a bad token) the tag and SHA come from `git ls-remote`, which needs no token. Last of all, every pin is checked against the tag named in its comment, again with `git ls-remote`, independently of the API and the cache.

A new version waits seven days before it is taken, by these scripts and by Dependabot (`cooldown` in `.github/dependabot.yml`), so that a bad one has time to be noticed and withdrawn. Dependabot's security updates don't wait. The age is GitHub's own date for the release, not the commit's, and a version whose age can't be read isn't taken. The script's line for an action names a newer version that is still waiting.

The token comes from `GITHUB_TOKEN`. Options: `-n` / `-DryRun` writes nothing, `-f` / `-ForceRefresh` bypasses the tag cache, `-v` / `-Verbose` shows every API request and git lookup, `-d` / `-WorkflowDir` and `-t` / `-Token` override the defaults. Set `NO_COLOR` to turn off colours.

### 5.1. Example transformation

Before:

```bash
     uses: google/osv-scanner-action/.github/workflows/osv-scanner-reusable.yml@v1.0.3
```

After:

```bash
     uses: google/osv-scanner-action/.github/workflows/osv-scanner-reusable.yml@9a498708959aeaef5ef730655706c5a1df1edbc2 # v2.3.8
```

#### 5.1.1. Why this is a best practice

Pinning workflows to a specific commit SHA, rather than a mutable version tag like v1 or latest, is a critical security practice recommended by GitHub for several reasons:

- Defends against supply chain attacks: Git tags are mutable. If a malicious actor compromises a third-party dependency repository, they can move an existing version tag (like v1.0.3) to point to malicious code. Commit SHAs are cryptographically immutable and cannot be spoofed.

- Ensures build reproducibility: pinning guarantees that the exact same code runs during every workflow execution, preventing unexpected breaking changes or hidden updates from disrupting your CI/CD pipeline.

- Maintains readability via automation: while SHAs are great for security, they are terrible for human readability. The script solves this by automatically appending a comment with the human-readable version tag (e.g., # v2.3.8), giving you the best of both worlds: strict security and clear version tracking.

### 5.2. Reading the output

A run prints a header, one line per action (an action used on several lines shows once, as `xN`), then what was written, the check and a summary:

```text
Pin GitHub Actions: 3 workflow files, 27 uses: lines, 14 actions
  token    set (API quota 5000 of 5000 left, resets 09:17)
  cache    .github/pin-cache.json, 14 entries, 24h TTL
  mode     write
  git      tags listed for 14 of 14 actions in 3.8s

  actions/checkout x5                  v7.0.1    ok         tag cache 45m, sha cache
  actions/setup-java x4                v6.0.1    FIXED      dd06d9cba3e5 -> de7274f081f3 (old SHA: v6.0.0)
  google/osv-scanner-action            v2.6.0    FIXED      6e4298ebc4db -> a345acffa64b (old SHA: v2.5.1)
  ...

  written  quality_and_security.yml (7 lines), release.yml (3 lines)
  verify   27 of 27 pins match their tag (git ls-remote)
  result   10 FIXED, 0 UPDATED, 0 PINNED, 17 ok, 0 SKIPPED, 0 UNRESOLVED; 0 API calls; 6.4s
```

| Status | Meaning |
| --- | --- |
| `ok` | Already pinned to the latest tag's commit. The detail says where the tag and SHA came from: `cache`, `API`, `git`, or `stale cache` when nothing else could answer. |
| `UPDATED` | A newer release was pinned. |
| `FIXED` | Same version, but the pinned SHA was not that tag's commit; the detail names the tag the old SHA really was. |
| `PINNED` | A tag or branch reference (`@v4`) was replaced by a SHA. |
| `SKIPPED` | The newest tag is older than the pinned one, so the line is left alone rather than downgraded. |
| `UNRESOLVED` | The tag or SHA could not be looked up; the line is left as it is. |

Exit codes: `0` when every pin matches its tag, `1` when one does not (the check lists each mismatch) or the workflow directory is missing. If GitHub cannot be reached at all, the check reports the pins it could not verify as a warning and exits `0`, so a build without network access still completes.

## 6. Build chain & utility notes

- Keeping the build environment up to date is mostly automatic. Every Monday `weekly_updates.yml` opens up to three pull requests into `dev`, each checked with analyze, the tests and a debug build in the same run, and opened as a draft when any of them fails:
  - **Flutter**, when a newer stable is out: it moves the pin in `pubspec.yaml`. Before merging, run `flutter upgrade` locally so your Flutter matches.
  - **Packages**: `flutter pub upgrade` within the constraints, with the Gradle lockfiles and `THIRD-PARTY-NOTICES.md` regenerated to match, and Xcode's two `Package.resolved` files moved to what `purchases_flutter` asks for (`tool/ios_package_pins.dart`, ID-1298, which runs on any machine). Its description lists the major versions left behind. The iPhone tests are still run on the MacBook before the commit that takes it (`sh scripts/ios-tests.sh`).
  - **Gradle, the Android Gradle plugin and Kotlin**, each to its latest release, with the Gradle wrapper's checksum, the lockfiles and `THIRD-PARTY-NOTICES.md` to match (`tool/android_tools.dart`, ID-576). Its description says where each stands against the pinned Flutter's own known limits, read from Flutter's `gradle_utils.dart`: the project has run past them since ID-479, so the gate is the PR's own checks. A debug build doesn't shrink or sign, so run the release dry run before the next release.
  - By hand, for a major version:

    ```cmd
    flutter pub upgrade --major-versions
    .\android\gradlew -p android :dependencies :app:dependencies --write-locks
    dart run tool/ios_package_pins.dart
    dart run tool/third_party_notices.dart
    ```

  - Moving Gradle itself: `.\android\gradlew -p android wrapper --gradle-version <version> --distribution-type all --gradle-distribution-sha256-sum <sum>`, with the sum from the `.sha256` file beside the distribution on services.gradle.org. The wrapper refuses a download that doesn't match it.

- To run **OSV-Scanner** locally (scans dependencies against Google's OSV vulnerability database):

  ```bash
  ## 1. Download the latest Linux binary (run from repo root, e.g. under WSL)
  sudo curl -L https://github.com/google/osv-scanner/releases/latest/download/osv-scanner_linux_amd64 \
    -o /usr/local/bin/osv-scanner
  sudo chmod +x /usr/local/bin/osv-scanner

  ## 2. Basic scan (recursively scans all supported lockfiles in the project)
  osv-scanner .

  ## 3. Scan only the Dart/Flutter lockfile
  osv-scanner --lockfile=pubspec.lock

  ## 4. Scan Android Gradle dependencies (expect many!)
  osv-scanner --lockfile=android/app/gradle.lockfile
  ```

## 7. Alternative: a MacBook, with VS Code

The primary build pathway is Windows with VS Code, as in sections 1 and 2. A MacBook is the alternative, and the only way to build the iOS app locally; it builds the Android app too. Each step below is done once, in order, on an Apple silicon MacBook. Commands go in Terminal: press Command-Space, type `Terminal` and press Return.

1. **Xcode.** Open the App Store app, search for Xcode, and click Get. When it has installed, finish its setup in Terminal. `sudo` asks for your Mac's login password; nothing shows as you type it.

   ```bash
   sudo xcodebuild -license accept
   xcodebuild -runFirstLaunch
   xcodebuild -downloadPlatform iOS
   ```

   This also installs `git`.

2. **Your Apple account in Xcode.** Open Xcode, then Xcode, Settings..., Accounts, click `+`, choose Apple Account, and sign in. The project signs automatically with the team in `ios/Runner.xcodeproj` (RL4UB6WKMV). On someone else's team, choose yours under Signing & Capabilities for both the Runner and CfgPiaWgWidget targets.

3. **Homebrew, then VS Code, Android Studio and PowerShell.** `build.ps1` needs PowerShell; `build.sh` doesn't. Homebrew's own installer is the first line:

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   brew install --cask visual-studio-code android-studio powershell
   ```

   The installer ends by printing two lines that put `brew` on your path. Run them before the second command.

4. **The repository.**

   ```bash
   mkdir -p ~/GitHubRepos && cd ~/GitHubRepos
   git clone https://github.com/ExponentiallyDigital/cfg-pia-wg.git
   cd cfg-pia-wg
   git switch dev
   ```

5. **Flutter, at the version `pubspec.yaml` pins.** Read from the file, so it is always the one CI builds with:

   ```bash
   FLUTTER_PIN=$(sed -nE 's/^[[:space:]]+flutter:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+)[[:space:]]*$/\1/p' pubspec.yaml | head -n 1)
   git clone https://github.com/flutter/flutter.git -b "$FLUTTER_PIN" ~/development/flutter
   echo 'export PATH="$HOME/development/flutter/bin:$PATH"' >> ~/.zprofile
   source ~/.zprofile
   flutter --version
   ```

   When the pin moves, `git -C ~/development/flutter fetch --tags` then `git -C ~/development/flutter checkout <new version>`.

6. **Android Studio.** Open it once and choose the Standard setup, which downloads the Android SDK. Then More Actions, SDK Manager, the SDK Tools tab: tick Android SDK Command-line Tools (latest), and click Apply. Back in Terminal, accept the licences, answering `y` to each:

   ```bash
   flutter doctor --android-licenses
   ```

7. **VS Code.** Open it, then the Extensions view (Command-Shift-X), and install **Flutter** (it brings Dart with it) and **SonarQube for IDE**, which `.vscode/settings.json` connects to this project's SonarCloud. Open the Command Palette (Command-Shift-P) and run `Shell Command: Install 'code' command in PATH`. Then, from the repository folder, `code .` opens the project.

8. **Check.** `flutter doctor` should tick Flutter, Android toolchain, Xcode, Android Studio and VS Code. Chrome isn't needed; this project builds no web app.

9. **The Android signing key.** Copy `android/key.properties` and the keystore it names from the machine that has them (see [2.1.4](#214-local-developer-set-up-one-time)). Both are git-ignored, so a clone doesn't bring them. Debug builds don't need them; `build.ps1` and `build.sh` stop a release build early without them.

10. **Build.** `all` builds the Android release, then the iOS `.ipa`:

    ```bash
    flutter pub get --enforce-lockfile
    flutter test
    pwsh scripts/build.ps1 all
    ```

11. **Running on an iPhone from VS Code.** Connect the iPhone by cable and tap Trust on it. The first time, turn on Developer Mode: on the iPhone, Settings, Privacy & Security, Developer Mode, and let it restart. In VS Code, click the device name at the right of the status bar, choose the iPhone, and press F5.

> [!CAUTION]
> A debug build replaces whatever build of the app is on that iPhone, TestFlight's included. Choose the device by name: `flutter run` with no `-d` can pick an iPhone on the same Wi-Fi instead of the one you meant.

12. **Buying Router features over and over, in the simulator (ID-543).** TestFlight lets each Apple Account buy it once, with no way to undo it. Xcode's local store, `ios/StoreKit/cfg-pia-wg.storekit`, sells it as often as you like, charges nothing, and never touches the App Store. Only the **cfg-pia-wg StoreKit** scheme uses it; the Runner scheme, which CI archives, never does.

    Once only:

    - **The RevenueCat iOS key.** It's the public key starting `appl_`, in RevenueCat under Project Settings, API keys. Put it in `secrets/revenuecat_ios_key`, which git ignores, or set `REVENUECAT_IOS_KEY`.
    - **The local store's certificate, for RevenueCat.** RevenueCat's server checks every purchase, and a local one is signed by Xcode, not Apple. In Xcode, File, Open..., choose `ios/StoreKit/cfg-pia-wg.storekit`; then Editor, Save Public Certificate, and save it anywhere outside the repository. In RevenueCat, Project Settings, Apps, the App Store app, open **StoreKit testing framework** and upload that file. It should say "Certificate added". Without it, the purchase seems to go through but nothing unlocks.

    **Since the app's first real sale this no longer unlocks anything by itself** (found 2026-12-26): RevenueCat accepts a purchase from Xcode's local store only for app user IDs on its allowlist (Project Settings, General, Sandbox testing access). Restricting that setting also stops App Review's, TestFlight's and Google Play licence testers' purchases from unlocking, so set it back to **Anybody** straight after a test, and never leave it restricted while a build is in review ([RevenueCat's page](https://www.revenuecat.com/docs/projects/sandbox-access)).

    Each time:

    ```bash
    scripts/xcode-storekit.sh
    ```

    It writes the key into Xcode's build settings and opens the project. At the top of the Xcode window, click the scheme name and choose **cfg-pia-wg StoreKit**, then choose a simulator beside it, and press Command-R. SETTINGS, MAX ACTIVE VPNS opens the purchase screen.

    To buy again: with the app running from Xcode, Debug, StoreKit, Manage Transactions..., select the purchase and delete it. Then delete the app from the simulator (press and hold its icon, Remove App) and press Command-R again. A new install is a new customer to RevenueCat, which remembers the old one's purchase.

    Any `flutter run` or `flutter build` rewrites Xcode's build settings without the key, so run `scripts/xcode-storekit.sh` again before the next Command-R.

A build started from VS Code rather than by `build.ps1` or `build.sh`, such as `flutter run`, prints Java's four `restricted method` warning lines. They're harmless: Gradle's launcher, on Android Studio's Java, loads a native library the way newer Java warns about. The two scripts add `--enable-native-access=ALL-UNNAMED` to `GRADLE_OPTS`, which switches them off.
