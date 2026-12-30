# Plan: GitHub's steps show what they do as they do it, and the two stores' names match (ID-1339)

Where it stands is in its own lines in BACKLOG.md or CHANGELOG.md, not here. Andrew approved the names in parts B and D, and the GitHub setting for merges, on 2026-12-30. The pull request titles were added after that, at his request, and he approved them the same day ("Weekly naming approved.").

## Brought up to date, 2026-12-31

Written before build 637, which went out without this work. Where this section differs from the text below, this section wins. The names Andrew approved are unchanged.

- **The build.** It goes in the first release after ID-1353, ID-1354 and ID-1338. "Build 637" below, in the two tables' headings and under "Order", means that release.
- **The listing runs are quicker, and one is still silent.** Since ID-1350 only changed pictures are sent, and build 637's took 4 minutes each. Google's printed as it went. Every line of Apple's carries the same second, 11:29:19, so part A is still needed.
- **Google's pictures are sent by a script of ours now,** `scripts/play_pictures.py`. It prints each line at once, and needs only the names of part A.
- **One line for each language and device is there already:** "ar-SA APP_IPHONE_67: 7 kept, 1 sent". What is left is the plain device name and the count: "ar-SA, iPhone: 7 kept, 1 sent (1 of 28)", and "(1 of 45)" for Google Play. This replaces "8 pictures sent (1 of 28)" below, since most are kept.
- **A listing run has one more kind, a rehearsal** (`-f rehearse=true`, Google Play only). Its title ends in "rehearse", which joins the three endings that must stay. `release_drive_restart_test.dart` already fails if the workflows and `drive-release.sh` don't agree on them.
- **Six workflows run Python** and get the setting: `app_store_listing.yml`, `pia_key_check.yml`, `play_listing.yml`, `promote.yml`, `quality_and_security.yml` and `release.yml`.
- **The seven required checks and the merge setting** were read again on 2026-12-31 and are as written below.
- **If ID-1338 shares the tests out between jobs,** the new jobs take their names from the rule in "The names, in all the workflows".

## What Andrew asked, 2026-12-30

- During build 636's release, **Publish the listing** showed nothing for its whole 15 minutes, then every line at once. The Google Play one shows each line as it happens.
- "that should happen for every actions script: show whats happening in real time."
- "The names of the two store scripts also need normalising, and possibly the step names too so there is naming parity across the two."

## What is silent, and why (part A)

All eleven workflows were searched on 2026-12-30.

| Where | Why nothing shows |
| --- | --- |
| `scripts/app_store_connect.py`, in `app_store_listing.yml`, `promote.yml` and `release.yml` | It prints each thing as it does it, but Python holds the text back until the script ends when it isn't writing to a screen |
| `scripts/play_promote.py`, in `promote.yml` | The same |
| `scripts/wait-for-checks.sh`, in the job that publishes the Android release | It says nothing until the checks have ended: 16 minutes on build 636 |
| `scripts/wait-for-release.sh`, in the signed iOS build | The same, while it waits for the Android release |
| The wait for Apple's pictures, inside `app_store_connect.py` | It says when it starts and when it ends, and nothing between |

The rest already show their output as it comes, or run a tool that writes for itself and were not timed: Flutter, Gradle, Xcode, Apple's upload tool, CodeQL and the scanners. `play_has_build.py`'s output is an answer for the next step, so it stays as it is.

### The change

1. `PYTHONUNBUFFERED: "1"` once at the top of each workflow that runs Python. A workflow called by another doesn't inherit it, so each file has its own.
2. The two wait scripts say, once a minute, what is still running.
3. The wait for Apple's pictures says, every 30 seconds, how many are still to come.
4. Each App Store picture's line names its language, as Play's do: "ar-SA iPhone: 8 screenshots uploaded". Today it is `APP_IPHONE_67: 01.png uploaded`, fourteen times over, for 224 lines.

### The checks

- A test fails when a workflow runs Python without the setting, and when either wait script waits without a line.
- Seen on a real run: the App Store listing with `check_only` can't show it, since it takes a second. The next release's listing run can.

## The two stores' names (part B)

The files are a pair already: `app_store_listing.yml` and `play_listing.yml`. The names inside them drifted.

| | App Store now | Google Play now | Proposed |
| --- | --- | --- | --- |
| Workflow | Update App Store listing | Update Play listing | Update App Store listing / Update Google Play listing |
| Run title | App Store listing - publish | Play listing - publish | App Store listing - publish / Google Play listing - publish |
| Job | Update the App Store listings | Update the store listings | Update the App Store listings / Update the Google Play listings |
| Step: packages | Install the API client's packages | Install google-auth | Install the store's API packages |
| Step: check | Check the listing files | Check the listing text, then Check the screenshots | Check the listing text and screenshots |
| Step: check only | none | Check only - nothing sent | Check only - nothing sent, in both |
| Step: publish | Publish the listing | Publish the store listing | Publish the listing |

`promote.yml`:

| | App Store now | Google Play now | Proposed |
| --- | --- | --- | --- |
| Job | Promote on the App Store | Promote Google Play Track | Promote on the App Store / Promote on Google Play |
| Step: script | Checkout the App Store Connect script | Checkout the promote script | Checkout the App Store script / Checkout the Google Play script |
| Step: promote | Promote on the App Store | Promote track on Google Play | Promote on the App Store / Promote on Google Play |

`release.yml`: "Upload release to Google Play Store" becomes "Upload to Google Play", and "Upload to App Store Connect for TestFlight" becomes "Upload to TestFlight".

Two steps have no Google Play twin and keep their names: "TestFlight testers" and "What is waiting at Apple". "Set up Flutter" is Play's alone, since a Dart tool checks its text.

### What a rename touches

- **The timing records.** `scripts/ci-data/ci-job-times.csv`, `ci-job-outcomes.csv` and `ci-step-times.csv` are kept by these names. Renamed only in the workflow, a step would start with no history, and the watcher couldn't say that it is slow. The old names in the three files are changed in the same commit.
- **Tests and documents that quote a name:** `test/release_scripts_harness.dart`, `release_drive_stops_test.dart`, `ci_config_test.dart`, CHANGE-PROCESS.md and `play-store/README.md`.
- **Two names must not change,** since scripts look for them: the job "Publish the Android release" (`wait-for-release.sh`) and "Quality & security checks" (`wait-for-checks.sh`).

### Not proposed: renaming files

`play_listing.yml` could be `google_play_listing.yml`, and `app_store_connect.py` has no Google twin of the same shape: Google's work is in `play_promote.py`, `play_has_build.py`, `tool/play_listing.dart` and the workflow itself. GitHub keeps a workflow's past runs under its file name, so a renamed one starts with an empty list, and about twenty files name these two, the release script and a hook among them. The gain is small, as nobody sees the file names in the Actions list.

## What the four further looks found, asked for by Andrew on 2026-12-30

The work is named only by its part, A to D, listed under "The parts" below. Each look started from what the one before it found. The evidence is the two listing runs of build 636 (52551592006 and 52554604862), the production promotion of build 635 (52287965289), the last 40 run titles, and `scripts/ci-data/ci-step-times.csv`.

### What a run says while it goes (part A)

- **Showing 224 lines live isn't enough: they don't say how far it is.** One line for each language and device, with a count, does: "ar-SA, iPhone: 8 pictures sent (1 of 28)". There are 14 App Store listings with two devices each. Google Play's has 15 listings with three, and gets the same: "(1 of 45)".
- **Plain device names.** `APP_IPHONE_67` is "iPhone", `APP_IPAD_PRO_3GEN_129` is "iPad", `sevenInchScreenshots` is "7-inch tablet".
- **A single picture is named only when something is wrong with it,** which the App Store script does already.
- **How long each part took,** at its end: "14 languages' text: 41 s", "224 pictures sent: 8 min", "Apple finished with them: 6 min". Nobody knows today how the 15 minutes divide.

### What a run leaves behind (part C)

- **A summary on the run's own page.** Both promotions write one and neither listing does. It would hold one row for each language: text, pictures, and how long.
- **The same closing sentence for both stores.** Today Google Play says "Promoted 635 (v0.8.265), version code 635 from beta to production" and the App Store "Sent 0.8.265 (635) to App Review". Proposed: "Google Play: build 636 (0.8.266) promoted from beta to production" and "App Store: build 636 (0.8.266) sent to App Review". `drive-release.sh` reads those lines to confirm a release, so it and its tests change in the same commit.
- **Failures say what was already changed.** Google Play's does: "The listing was not changed". The App Store has no such undo, so its message should say how far it got. What it says today was not read.

### The names, in all the workflows (parts B and D; the build in a listing title is part C)

- **One rule:** a verb, the thing, then the store in full, "App Store" or "Google Play". Never "Play" alone, "the store" or "Track".
- **Titles in the Actions list that say too little:** "Delete dead caches" and "OpenSSF Scorecard" sometimes show a commit's message, and "Re-run a job that never got a runner" never says which run. Each gets a title of its own.
- **The listing runs don't say which build they are for.** `drive-release.sh` could pass it: "App Store listing - build 636 - publish".
- **Installing packages is hidden inside the two promotion steps.** As a step of its own, named as in the listings, it is timed apart: the App Store promotion has taken from 6 to 69 seconds, and nothing shows which part varies.
- **The same step has several names:** "Analyze" and "Flutter analyze", "Test" and "Flutter tests with coverage", "Debug build" and "Build debug APK". One name each.

### Not being done, and in no part

- **Folding the log into groups:** a closed group hides the very lines this is for.
- **A percentage or a time left:** the count says it, and Apple's own part can't be predicted.
- **Changing the inputs' names,** `check_only` and `dry_run`: "dry run" means a promotion and nothing else here (ID-953), and scripts pass both.
- **Questions as step names,** such as "Has PIA's key changed?": they are clear, and only in the weekly checks.
- **Renaming files,** as above.

### Found on the way

- **A rename has cost us history before.** The timing file holds "Update the en-AU App Store listing" and "Update the App Store listings" as two different jobs, and the same for Google Play. The change to the timing files joins them.
- **Both listing steps are getting slower.** The App Store's took 215 seconds in the oldest run on record under its present name and 889 in the newest; Google Play's 205 and 1,033. Their jobs stop at 45 minutes, so there is room, but the times in part A would show why.

## Part D in full: the Actions page, and the other workflows' steps

Added on 2026-12-30, when Andrew asked for the names on GitHub's Actions page to be covered, and for all four parts to go in build 637. Read from the eleven workflow files and the last 200 runs.

### Titles in the Actions list

The rule: what it is, then what it is for. GitHub's own words, `schedule`, `workflow_dispatch` and `pull_request`, become "scheduled", "by hand" and "pull request 128".

| Workflow | Title now | Title proposed |
| --- | --- | --- |
| Build and release, from a tag | Release v0.8.266 - Merge pull request #128 from ExponentiallyDigital/dev v0.8.266 build 636 - a warning before... | Release v0.8.266 build 636 - a warning before... |
| Build and release, a trial build | Release try/build-632 - v0.8.262 (trial build) | Trial build - try/build-632 |
| Update App Store listing | App Store listing - publish | App Store listing - build 636 - publish |
| Update Play listing, becoming Update Google Play listing | Play listing - publish | Google Play listing - build 636 - publish |
| Promote release | Promote build 636 - alpha to beta | No change |
| Quality & security | Quality & security - pull_request - 128/merge | Quality & security - pull request 128 |
| Quality & security, weekly | Quality & security - schedule - main | Quality & security - scheduled - main |
| Weekly updates | Weekly updates - schedule | Weekly updates - scheduled |
| PIA server list key check | PIA server list key check - schedule | PIA server list key check - scheduled |
| Target API reminder | Target API reminder - workflow_dispatch | Target API reminder - by hand |
| Delete dead caches | Weekly packages: 4 updated, 1 held back (the pull request's own title) | Delete dead caches - pull request 127 closed |
| OpenSSF Scorecard | Merge pull request #128 from ExponentiallyDigital/dev | OpenSSF Scorecard - main changed |
| Re-run a job that never got a runner, becoming Check for a job that got no machine | Re-run a job that never got a runner | Check for a job that got no machine - Build and release, attempt 2 |

- **The re-run workflow's name says something that mostly didn't happen.** It starts after each run of the two big workflows, and 94 of its 123 runs were skipped because there was nothing to look at. The new name says what it does each time.
- **The release title needs one GitHub setting changed.** GitHub writes "Merge pull request #128 from..." as the merge's message, and a workflow can't cut a message up. The repository's setting for a merge commit's title goes from "Merge message" to "Pull request title", with nothing under it (`merge_commit_title` is `MERGE_MESSAGE` and `merge_commit_message` is `PR_TITLE` today). The build number stays in the title, which is what ID-142 asked for. The change is written in BUILDING.md with what it was before.
- **"Dependabot Updates" is GitHub's own** and can't be changed.
- **A listing run started by hand** without a build number leaves that part out.

### Pull requests and the merges they make

Andrew, 2026-12-30: "we need to then be consistent with how merge requests are named - add that to the plan file". Once the setting above is changed, a pull request's title is the merge's title, and for a release it is the title on the Actions page too. So the title is what counts. Read from the last 60 pull requests and from what writes each title.

| Pull request | Title now | Title from build 637 |
| --- | --- | --- |
| A release, `dev` to `main` | v0.8.266 build 636 - a warning before... | No change: the build's commit subject, word for word |
| Weekly packages | Weekly packages: 4 updated, 1 held back | No change |
| Weekly Flutter | Flutter 3.50.1 → 3.50.2 (patch) | Weekly Flutter: 3.50.1 → 3.50.2 (patch) |
| Weekly Android tools | Android build tools: Gradle 9.9.3 | Weekly Android build tools: Gradle 9.9.3 |
| Weekly router helpers | Router helpers: mailsend-go v1.0.16 | Weekly router helpers: mailsend-go v1.0.16 |
| GitHub actions, by Dependabot | chore(actions): bump the github-actions group with 5 updates | Weekly GitHub actions: bump the github-actions group with 5 updates |
| One not to be merged | Temporary: read SonarCloud's answer... (not to be merged) | No change: "Temporary:" first, "(not to be merged)" last |

- **The rule:** a release has its build's title. Anything else says what it is, a colon, then what it changes.
- **Dependabot writes its own words after the colon,** so only the part before it is ours (`commit-message`, `prefix` in `.github/dependabot.yml`). That it adds the colon itself after a prefix ending in a letter is from memory of its documentation, and is read there before it is built.
- **The merge is named by GitHub, never typed:** no `--subject` on a merge, or the two could differ.
- **What holds it:** `tool/bot_pr.dart` and its tests have the weekly titles, `release-preflight.sh` fails when a release pull request's title isn't the newest build's header in CHANGELOG.md, and a test compares `dependabot.yml`'s prefix. The rule is written in CHANGE-PROCESS.md section 8, step 5.
- **Older merges keep their names,** since changing them would rewrite the history.

### Step names in the other workflows

| Now | Where | Proposed |
| --- | --- | --- |
| Analyze | Weekly updates, 4 jobs | Flutter analyze |
| Test | Weekly updates, 4 jobs | Flutter tests |
| Debug build | Weekly updates, 3 jobs, and Target API reminder | Build debug APK |
| Upload the recorded .ipa to App Store Connect for TestFlight | Build and release | Upload the recorded build to TestFlight |

"Flutter tests with coverage" in Quality & security keeps its name, since it does more.

### Names that must stay as they are

- **Seven job names are the checks GitHub requires before a merge to `main`:** Quality & static analysis, OSV dependency scan / osv-scan, Build debug APK, Build release bundle, MobSF security scan, CodeQL (actions) and CodeQL (java-kotlin). A renamed one would block every pull request.
- **"Promote release"**, which `drive-release.sh` looks for until GitHub gives a new run its title.
- **A listing's title ends in "publish", "check only" or "list what is waiting"**, since `drive-release.sh` reads those words to see whether a listing has been published.
- The two in "What a rename touches" above.

A test holds all of these, so that a later rename fails on this PC and not in a release.

## The parts

| Part | What | Worth it? |
| --- | --- | --- |
| A | Live output, the two silent waits, counts, plain device names, time for each part | Yes, this is what was asked for |
| B | The stores' names, the packages step, and the timing files | Yes, with A |
| C | Summaries, the closing sentences, how far a failure got, the build in the listing's title | Yes. It touches `drive-release.sh`, which confirms a release |
| D | Titles and step names in the other workflows | Yes (Andrew, 2026-12-30) |

## Order

All four parts are in build 637 (Andrew, 2026-12-30: "I want all of it in build 637, not 2 builds"). They are built in the order A, B, D, C, so that `drive-release.sh` is changed last, against names that are settled.

The risk of one build is that the release which first uses the new `drive-release.sh` is 637's own. Its tests run it against recorded answers from GitHub, with the new titles and closing sentences, and it can be stopped and restarted at any point.

None of the parts changes what is sent to a store, so they are tested by the unit tests, a run of each listing workflow with `check_only`, and a promotion with `dry_run`.
