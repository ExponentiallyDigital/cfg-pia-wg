// test/release_scripts_harness.dart - what the release script tests share (ID-982, ID-1287): a git repository with a bare
// origin, and a fake `gh`, `curl` and Snyk. The fake `gh` answers from files the test sets and records every call with the
// token variables it saw, since build 620's production approval was refused when GITHUB_TOKEN was left in place (ID-981).
//
// One file of 65 tests took nearly five minutes, since a file's tests run one after another, so they are in six. What
// is declared here is each file's own: every test file runs apart from the others.
//
// What these tests cannot show is a real release: the driver's first run on one is watched, and ID-985 tracks it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'posix_shell.dart';
import 'watchdog_harness.dart' show findShell;

/// Answers from `$STATE`: sequences (one line for each look, the last repeating) for a run's status, single files for the rest.
const String _gh = r'''#!/bin/sh
echo "$* [GITHUB_TOKEN=${GITHUB_TOKEN-unset} GH_TOKEN=${GH_TOKEN-unset}]" >> "$STATE/calls"
# Assumed (ID-988): gh adds "hint:" advice when these say a coding agent is running it; both names are in its binary.
if [ -n "${AI_AGENT-}${CLAUDECODE-}" ]; then echo "$*" >> "$STATE/hints"; fi
count() { cat "$STATE/$1" 2>/dev/null || echo 0; }
bump() { echo $(($(count "$1") + 1)) > "$STATE/$1"; }
next() {
  f="$STATE/$1"; [ -f "$f" ] || return 1
  n=$(cat "$f.n" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$f.n"
  l=$(sed -n "${n}p" "$f"); [ -n "$l" ] || l=$(tail -n 1 "$f"); echo "$l"
}
args="$*"
# With "flaky" set, GitHub isn't reached on the first try of each different read (ID-1143). A command that changes something
# is left alone, so a test sees that it is run once.
if [ -f "$STATE/flaky" ]; then
  case "$args" in
    "api -X"*) ;;
    "pr view"* | "run view "* | "run list"* | "api "*)
      seen="$STATE/seen_$(printf '%s' "$args" | cksum | tr -cd '0-9')"
      if [ ! -f "$seen" ]; then : > "$seen"; echo "error connecting to api.github.com" >&2; exit 1; fi ;;
  esac
fi
case "$args" in
  "pr view"*) echo 0123abc ;;
  # GitHub not reached for this many status reads, as the watch of pull request 119 met (ID-1140).
  "run view "*"--json status,conclusion"*)
    if [ "$(count status_down_done)" -lt "$(count status_down)" ]; then
      bump status_down_done; echo "error connecting to api.github.com" >&2; exit 1
    fi
    next "status_$3" || echo "completed|success" ;;
  "pr checks"*) cat "$STATE/pr_checks_bad" 2>/dev/null || echo 0 ;;
  "run list"*"--workflow quality_and_security.yml"*"--commit"*) echo 700 ;;
  "run cancel "*) bump cancels ;;
  "run view "*"--json workflowName,jobs"*) cat "$STATE/steps_$3" 2>/dev/null ;;
  "run view "*"--json jobs"*".steps"*) v=$(next "stuck_$3" || echo "="); [ "$v" = "=" ] && v=""; echo "$v" ;;
  # What a stage reads about the one before it (ID-1211).
  "run list"*"--workflow promote.yml --status success"*) cat "$STATE/promoted" 2>/dev/null ;;
  "run list"*"_listing.yml --status success"*) cat "$STATE/listed_at" 2>/dev/null || echo null ;;
  "run view "*"--json createdAt"*) echo 2026-12-20T10:00:00Z ;;
  "run list"*"--workflow promote.yml"*) echo $((500 + $(count n_promote.yml))) ;;
  "run list"*"--workflow app_store_listing.yml"*) echo $((300 + $(count n_app_store_listing.yml))) ;;
  "run list"*"--workflow play_listing.yml"*) echo $((400 + $(count n_play_listing.yml))) ;;
  "run list"*"--workflow release.yml"*"databaseId,headBranch"*) cat "$STATE/release_line" ;;
  "run list"*"--workflow release.yml"*) cat "$STATE/release_busy" 2>/dev/null || echo 0 ;;
  "workflow run"*)
    f=$3; bump "n_$f"
    if [ "$f" = promote.yml ]; then
      id=$((500 + $(count n_promote.yml)))
      b=$(echo "$args" | sed -n 's/.*build=\([^ ]*\).*/\1/p'); s=$(echo "$args" | sed -n 's/.*source_track=\([^ ]*\).*/\1/p')
      t=$(echo "$args" | sed -n 's/.*target_track=\(.*\) -f stores=.*/\1/p')
      echo "Promote build $b - $s to $t" > "$STATE/title_$id"
    fi ;;
  "run view "*"--json jobs"*) cat "$STATE/jobs_$3" 2>/dev/null ;;
  "run view "*"--json displayTitle"*) id=$3
    # GitHub gives a new run its workflow's name until it has applied run-name (ID-1001).
    if [ -f "$STATE/untitled_looks" ] && [ "$(count "looks_$id")" -lt "$(cat "$STATE/untitled_looks")" ]; then bump "looks_$id"; echo "Promote release"
    elif [ -f "$STATE/title_force_$id" ]; then cat "$STATE/title_force_$id"; else cat "$STATE/title_$id"; fi ;;
  "run view "*"--log-failed"*) cat "$STATE/failedlog_$3" 2>/dev/null || cat "$STATE/failedlog" 2>/dev/null ;;
  "run view "*"--log"*) cat "$STATE/log_$3" 2>/dev/null || cat "$STATE/log" 2>/dev/null ;;
  "run view "*"--json attempt"*) next "attempt_$3" || echo 1 ;;
  "run view "*"--json status --jq"*) next "now_$3" || echo completed ;;
  "run view "*"--repo owner/repo") cat "$STATE/annotations_$3" 2>/dev/null ;;
  "run rerun "*) bump reruns ;;
  "api -X POST"*)
    if [ -f "$STATE/approve_fail" ]; then echo '{"message":"Resource not accessible by personal access token"}' >&2; exit 1; fi
    bump approvals ;;
  "api"*"--jq length"*) cat "$STATE/pending_len" 2>/dev/null || echo 1 ;;
  "api"*"environment.id"*) echo 77 ;;
  "api"*)
    if [ -f "$STATE/login_fail" ]; then echo '{"message":"Resource not accessible by personal access token","status":"403"}' >&2; exit 1; fi
    echo '[]' ;;
esac
exit 0
''';

const String _curl = r'''#!/bin/sh
case "$*" in
  *project_pull_requests*) cat "$STATE/sonar_prs" 2>/dev/null ;;
  *issues/search*) cat "$STATE/sonar_issues" 2>/dev/null ;;
  *measures*) cat "$STATE/sonar_dup" 2>/dev/null ;;
esac
''';

/// Stands in for Snyk (ID-1010): records each scan and the files it was shown, and answers with the output and exit status the test
/// sets. No test spends one of the month's real scans, since SNYK_BIN always points here.
const String _snyk = r'''#!/bin/sh
echo "$*" >> "$STATE/snyk_calls"
find . -type f | sed 's|^\./||' | sort > "$STATE/snyk_saw"
cat "$STATE/snyk_out" 2>/dev/null
exit "$(cat "$STATE/snyk_exit" 2>/dev/null || echo 0)"
''';

/// A Snyk result in SARIF, holding one entry for each `rule path` pair.
String sarif(List<(String, String)> findings) {
  final results = findings
      .map((f) => '{"ruleId":"${f.$1}","locations":[{"physicalLocation":{"artifactLocation":{"uri":"${f.$2}"},"region":{"startLine":1}}}]}')
      .join(',');
  return '{"version":"2.1.0","runs":[{"results":[$results]}]}';
}

const String releaseChangelog = '''## 1. Implemented - chronological change history

2026-12-20 v0.8.2 build 2 - A summary of the release

```play
• One thing a user will notice
• Full changelog https://example.invalid/CHANGELOG.md
```

- ID-1 ADD: an item
''';

final String? shell = findShell();
final String preflight = shPath(File('scripts/release-preflight.sh').absolute.path);
final String driver = shPath(File('scripts/drive-release.sh').absolute.path);
final String watchPr = shPath(File('scripts/watch-pr.sh').absolute.path);

late Directory root;
late String r;

/// The tests of [body], each in a repository of its own.
void releaseTests(String name, void Function() body) {
  group(name, skip: shell == null ? 'no POSIX shell on the PATH' : null, () {
    setUp(() async {
      root = Directory.systemTemp.createTempSync('release_scripts_');
      r = shPath(root.path);
      for (final d in ['state', 'bin', 'work']) {
        Directory('${root.path}/$d').createSync();
      }
      File('${root.path}/bin/gh').writeAsStringSync(_gh);
      File('${root.path}/bin/curl').writeAsStringSync(_curl);
      File('${root.path}/bin/snyk').writeAsStringSync(_snyk);
      File('${root.path}/state/snyk_out').writeAsStringSync(sarif([]));
      File('${root.path}/state/snyk_known').writeAsStringSync('# count rule path\n1 python/PT scripts/a.py  # a reason\n');
      File('${root.path}/state/sonar_prs').writeAsStringSync('{"pullRequests":[{"key":"110","title":"x"}]}');
      File('${root.path}/state/sonar_issues').writeAsStringSync('{"total":0,"issues":[]}');
      File('${root.path}/state/sonar_dup')
          .writeAsStringSync('{"component":{"measures":[{"metric":"new_duplicated_lines","periods":[{"index":1,"value":"0","bestValue":true}]}]}}');
      File('${root.path}/state/release_line').writeAsStringSync('900 v0.8.2\n');
      File('${root.path}/state/log').writeAsStringSync('Promote on the App Store\t2026-12-20T16:38:44Z   Sent 0.8.2 (2) to App Review. It is released when approved.\n'
          'Promote Google Play Track\t2026-12-20T16:38:50Z Promoted 2 (v0.8.2), version code 2 from beta to production.\n');
      final made = await runSh(shell!, [
        '-c',
        '''
chmod +x "$r/bin/gh" "$r/bin/curl" "$r/bin/snyk"
git init -q --bare "$r/origin.git"
git init -q "$r/work" && cd "$r/work" || exit 1
git config user.email t@example.com; git config user.name t; git config core.autocrlf false
git checkout -q -b main 2>/dev/null
mkdir -p play-store/screenshots/phone app-store/screenshots/iphone
echo a > play-store/screenshots/phone/01.png; echo a > app-store/screenshots/iphone/01.png
printf 'name: x\\nversion: 0.8.1+1\\n' > pubspec.yaml; echo old > CHANGELOG.md
git add -A && git commit -qm first && git tag v0.8.1
git remote add origin "$r/origin.git" && git push -q origin main v0.8.1
git checkout -q -b dev
'''
      ]);
      expect(made.exitCode, 0, reason: '${made.stdout}${made.stderr}');
    });
    tearDown(() => root.deleteSync(recursive: true));
    body();
  });
}

String state(String name) => '${root.path}/state/$name';
void setState(String name, String text) => File(state(name)).writeAsStringSync(text);
String calls() => File(state('calls')).existsSync() ? File(state('calls')).readAsStringSync() : '';
int count(String name) => File(state(name)).existsSync() ? int.parse(File(state(name)).readAsStringSync().trim()) : 0;

/// Commits the release into the work tree: pubspec, CHANGELOG, and a store screenshot changed when [pictures].
Future<void> commitRelease({String pubspec = '0.8.2+2', String? changelog, bool pictures = false, String branch = 'dev'}) async {
  File('${root.path}/work/pubspec.yaml').writeAsStringSync('name: x\nversion: $pubspec\n');
  File('${root.path}/work/CHANGELOG.md').writeAsStringSync(changelog ?? releaseChangelog);
  if (pictures) File('${root.path}/work/play-store/screenshots/phone/01.png').writeAsStringSync('redrawn\n');
  final res = await runSh(shell!, ['-c', 'cd "$r/work" && git add -A && git commit -qm release && git push -q origin $branch:$branch']);
  expect(res.exitCode, 0, reason: '${res.stdout}${res.stderr}');
}

/// Runs script [path] with the fakes first on the PATH, and a GITHUB_TOKEN in place that no call may see.
Future<String> run(String path, String args, {String extraEnv = ''}) async {
  final res = await runSh(shell!, [
    '-c',
    '''
cd "$r/work" || exit 9
PATH="$r/bin:\$PATH"; export PATH
STATE="$r/state"; export STATE
GITHUB_TOKEN=a-token-that-cannot-approve; GH_TOKEN=another; export GITHUB_TOKEN GH_TOKEN
GITHUB_REPOSITORY=owner/repo; export GITHUB_REPOSITORY
SNYK_BIN="$r/bin/snyk"; SNYK_KNOWN="$r/state/snyk_known"; export SNYK_BIN SNYK_KNOWN
WATCH_INTERVAL=0; export WATCH_INTERVAL
$extraEnv
sh "$path" $args
echo "exit=\$?"
'''
  ]);
  return '${res.stdout}${res.stderr}';
}

/// A run whose one running step, the simulator tests, began at [from].
String running(DateTime from) => '{"workflowName":"Quality & security","jobs":[{"name":"iOS simulator build","steps":'
    '[{"name":"Run the iOS tests on a simulator","status":"in_progress","conclusion":"","startedAt":"${from.toIso8601String()}"}]}]}';

/// The origin's tags, as a line.
Future<String> originTags() async =>
    '${(await runSh(shell!, ['-c', 'git -C "$r/origin.git" tag --list | tr "\\n" " "'])).stdout}';

/// Merges the release onto main in origin, as the pull request does.
Future<void> mergeRelease({bool pictures = false}) async {
  await commitRelease(pictures: pictures);
  final res = await runSh(shell!, ['-c', 'cd "$r/work" && git push -q origin dev:main']);
  expect(res.exitCode, 0, reason: '${res.stdout}${res.stderr}');
}

Future<String> drive([String args = '2']) => run(driver, args);

int at(String text) => calls().indexOf(text);
