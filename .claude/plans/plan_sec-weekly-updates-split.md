# Plan: the weekly updates run new code without a write token (ID-922)

Where the item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. This is finding F-03 of the security review of December 2026. ID-923 (checking the shape of a version before it is used) touches the same workflow and is planned in [plan_sec-pipeline-lows.md](plan_sec-pipeline-lows.md); build the two together.

## Why

`weekly_updates.yml` fetches the newest Flutter, packages, Android tools and router helpers, builds and tests with them, and opens a pull request. It's the one place where code that nobody has looked at runs automatically. It runs it with the keys to the repository in its hand:

- every job has `contents: write` and `pull-requests: write`;
- the token is in every step's environment as `GH_TOKEN`, and the checkout keeps a copy.

One bad package could push to a branch. The token can't start a release by itself, because GitHub starts no workflow for a push made with it, and it can't edit workflow files. The change would wait for the next release Andrew makes.

There's a quieter route, inferred and not tried. These jobs save the Flutter SDK in GitHub's cache under `main`, and a tag run can restore what `main` saved. The release job asks for the same cache. An SDK altered in a weekly run could therefore be the one that signs a release, with no commit to see.

## Design

1. Set the workflow's own permissions to `contents: read`, and take `GH_TOKEN` out of the workflow-wide `env:`.
2. Split each of the four update jobs (`flutter`, `packages`, `android-tools`, `helpers`) in two:
   - **`<name>-try`** reads only, checks out with `persist-credentials: false`, runs the upstream code, and uploads what it produced: a patch, the title and the body of the pull request.
   - **`<name>-pr`** needs the first, holds the write permissions, runs no Flutter, Gradle or project tool, applies the patch and opens the pull request.
3. The second job treats the patch as untrusted. Before applying it, check that it touches only the files that job is allowed to change, and refuse it otherwise. Without that check the split only moves the problem, because the patch could still carry a change to anything.

| Job | Files its patch may touch |
| --- | --- |
| `flutter` | `pubspec.yaml`, `pubspec.lock`, THIRD-PARTY-NOTICES.md |
| `packages` | The list in the job's own `$FILES`, written out in full in the check |
| `android-tools` | `android/settings.gradle.kts`, the Gradle wrapper's properties, `tool/android_tools.dart`, THIRD-PARTY-NOTICES.md, the Android lockfiles |
| `helpers` | `lib/binary_installer.dart` |

   These are the jobs' own `git add` lines as read on 2026-12-19. Read them again before writing the check.

4. The title and body come out of the same artifact, so pass them as files (`--body-file`) and never through `${{ }}` into a script.
5. Set `cache: false` for Flutter in this workflow and in both release jobs in `release.yml`, and drop `cache: gradle` from the release job. Each then downloads afresh, which costs a few minutes a release.

`sonar-rules` runs no upstream code. It still loses the write permissions it doesn't use.

## Tests

- A unit test reads the workflow: no job with a write permission has a step that runs `flutter`, `dart`, `gradlew` or a downloaded binary, and no `-try` job has one. It has to fail on the file as it is now.
- A second test feeds the patch check a change to `.github/` and one to `lib/`, and sees both refused.
- One manual run from a `try/` branch with a step added to `-try` that attempts a push. It has to be refused. Take the step out afterwards.
- A manual run from `dev` of all four jobs, each opening or updating its pull request as before.
- The `workflow_timeouts_test.dart` rule (ID-906) applies to the new jobs: each carries `timeout-minutes`.

## Not covered

- Whether a malicious update is noticed in the pull request itself. Known: the pull request's own checks run with a read-only token, and Andrew merges it.

## Not known yet

- How long a release takes without its caches. Note the first one's time here.

## Log

- 2026-12-19: plan written. Nothing built.
