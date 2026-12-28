# Plan: the smaller pipeline items (ID-920, ID-921, ID-923, ID-924, ID-941, ID-942)

Where each item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. These are findings F-23 to F-28 of the security review of December 2026, all Low. They are one plan because most of them touch the same two workflows, and a release dry run costs 10 minutes or more.

## Why

None of these is a way in by itself. Each is something an attacker who already has a foothold in a build would pick up on the way past: a signing key left on disk, a right granted earlier than it's needed, a string nobody checked. SECURITY.md is different. It is the page somebody reads to decide whether to trust the app, so it has to be true.

## ID-920: the signing files are removed (F-23)

The "Decode keystore" step writes `android/release.jks` and `android/key.properties`, with the passwords, and nothing removes them. GitHub throws the machine away afterwards, so what this shortens is the time that later steps in the same job can read them.

1. Add a step straight after the bundle (and the optional APK) is built: `rm -f android/release.jks android/key.properties`, with `if: always()`.
2. Add `persist-credentials: false` to the release job's checkout. The job has `contents: write` for its GitHub release, so find every step that relied on the kept token and give it `GH_TOKEN` by name. `fetch-depth: 0` stays.
3. The step prints whether each file is gone, read with `ls`, not assumed.

Test: a unit test on the workflow's text for the order of the steps, plus a dry run that passes and one made to fail in the build step.

## ID-921: attestation moves to the publishing side (F-24)

"Attest AAB" runs before "Wait for the quality and security checks", in a job that holds `attestations: write` and `id-token: write` throughout. A build whose checks fail is therefore attested as though it were good.

Moving the step below the wait fixes the order. It leaves the two rights with the job that runs the build. The better shape is a separate job:

1. The build job uploads the bundle as an artifact, with its SHA-256 as a job output.
2. A `publish` job needs the build and the checks, downloads the bundle, compares the SHA-256, attests it and uploads it to Play. It holds the two rights and runs no Flutter.

Do it after ID-919, since `publish` is also the job that should name the `store-upload` environment. Then the build job doesn't see the Play key at all.

Test: a run with a check made to fail leaves no attestation. After a release, `gh attestation verify` passes on the bundle that was uploaded.

## ID-923: versions are checked for shape (F-25)

`tool/flutter_pin.dart` (`stableVersion`), `tool/android_tools.dart` (Gradle) and `tool/helper_pins.dart` (`jq`, `mailsend-go`) print versions read from the internet, and the workflow puts them into `run:` steps. The Android Gradle plugin and Kotlin already go through a pattern.

1. One shared function, `checkedVersion(name, value)`, accepts `^\d+(\.\d+){1,3}$` and throws otherwise, naming the tool. The refused value isn't printed raw into the log.
2. Each tool calls it at the point where it reads the version, before anything is written to `GITHUB_OUTPUT`.
3. In the workflow, pass each version through `env:` and quote it, never `${{ }}` inside a script. This is the half that still holds if a pattern is ever loosened.

Test: each of the four with `1.2.3; echo x`, with `$(id)` and with a line break is refused. Check the pattern against the tags those projects have really used before settling on it, so a genuine release isn't turned away.

## ID-924: SECURITY.md says what is done (F-26)

| Section | What it says | What was read on 2026-12-19 |
| --- | --- | --- |
| 3 | Fixes are merged directly into `main` | They go to `dev`, then by pull request to `main` |
| 3 | Releases produce `.apk` and `.sha1` files | The GitHub release carries the component list and the licences; the app ships through the stores |
| 4 | Every push and pull request to `main` must pass the checks | The checks run, and nothing enforces it until ID-919 |
| 7 | Attestations exist for the release APK, the debug APK and the bundle | Only the bundle is attested |

Rewrite those three sections in the project's own voice; they read like a brochure. Andrew's rule on claims applies: each sentence names, here, the workflow step or setting behind it. Widen `known_line_test`'s idea only if the same thing drifts again.

## ID-941: only the run's own certificate is revoked (F-27)

`revoke-new-certificates` in `scripts/app_store_connect.py` compares the list of certificates before and after, and revokes every new Development one. If someone opens Xcode on a Mac while the job runs and it makes a certificate, that one goes too. It also reads 200 certificates at most.

1. On the runner, list the fingerprints of the signing identities in the job's own keychain, after the archive.
2. From Apple's list, fingerprint each new certificate's content and revoke only those that are in the keychain list.
3. A new Development certificate that isn't in the keychain is reported as a warning and left alone, as a Distribution one already is.
4. Follow `links.next` until the list ends.

Test: a recorded answer with two new certificates, one in the keychain list, and a second page. Not known yet: whether a certificate made by cloud signing leaves its identity in the runner's keychain. Read that in a dry run before relying on it; if it doesn't, the rule has to match on something else.

## ID-942: `.gitignore` covers the key types (F-28)

Add `*.p8`, `*.p12`, `*.pem`, `*.cer`, `*.mobileprovision`, `AuthKey_*` and `.env`. `*.pem` can catch a public certificate that a test needs, so check `git ls-files -ci --exclude-standard` afterwards: it has to print nothing. The test asks `git check-ignore` about one made-up name of each.

## Not covered

- Pinning the release job's runner image. Known: the actions are already pinned by commit hash, and ID-906 covers trying a runner change.

## Log

- 2026-12-19: plan written. Nothing built.
