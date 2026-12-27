// scripts/release-preflight.sh and scripts/drive-release.sh, run for real against a git repository with a bare origin and a fake `gh`
// and `curl` (ID-982). The fake `gh` answers from files the test sets and records every call with the token variables it saw, since
// build 620's production approval was refused when GITHUB_TOKEN was left in place (ID-981).
//
// What these tests cannot show is a real release: the driver's first run on one is watched, and ID-985 tracks it.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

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
String _sarif(List<(String, String)> findings) {
  final results = findings
      .map((f) => '{"ruleId":"${f.$1}","locations":[{"physicalLocation":{"artifactLocation":{"uri":"${f.$2}"},"region":{"startLine":1}}}]}')
      .join(',');
  return '{"version":"2.1.0","runs":[{"results":[$results]}]}';
}

const String _changelog = '''## 1. Implemented - chronological change history

2026-12-20 v0.8.2 build 2 - A summary of the release

```play
• One thing a user will notice
• Full changelog https://example.invalid/CHANGELOG.md
```

- ID-1 ADD: an item
''';

void main() {
  final shell = findShell();
  final preflight = shPath(File('scripts/release-preflight.sh').absolute.path);
  final driver = shPath(File('scripts/drive-release.sh').absolute.path);
  final watchPr = shPath(File('scripts/watch-pr.sh').absolute.path);

  group('the release scripts', skip: shell == null ? 'no POSIX shell on the PATH' : null, () {
    late Directory root;
    late String r;

    setUp(() async {
      root = Directory.systemTemp.createTempSync('release_scripts_');
      r = shPath(root.path);
      for (final d in ['state', 'bin', 'work']) {
        Directory('${root.path}/$d').createSync();
      }
      File('${root.path}/bin/gh').writeAsStringSync(_gh);
      File('${root.path}/bin/curl').writeAsStringSync(_curl);
      File('${root.path}/bin/snyk').writeAsStringSync(_snyk);
      File('${root.path}/state/snyk_out').writeAsStringSync(_sarif([]));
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

    String state(String name) => '${root.path}/state/$name';
    void setState(String name, String text) => File(state(name)).writeAsStringSync(text);
    String calls() => File(state('calls')).existsSync() ? File(state('calls')).readAsStringSync() : '';
    int count(String name) => File(state(name)).existsSync() ? int.parse(File(state(name)).readAsStringSync().trim()) : 0;

    /// Commits the release into the work tree: pubspec, CHANGELOG, and a store screenshot changed when [pictures].
    Future<void> commitRelease({String pubspec = '0.8.2+2', String? changelog, bool pictures = false, String branch = 'dev'}) async {
      File('${root.path}/work/pubspec.yaml').writeAsStringSync('name: x\nversion: $pubspec\n');
      File('${root.path}/work/CHANGELOG.md').writeAsStringSync(changelog ?? _changelog);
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

    // ---------------------------------------------------------------------------------------------- the preflight
    group('release-preflight.sh', () {
      Future<String> check({String args = '110 dev'}) => run(preflight, args);

      test('a release that is in order passes every check, and says so', () async {
        await commitRelease();
        final out = await check();
        expect(out, contains('PREFLIGHT PASSED'), reason: out);
        expect(out, contains('exit=0'));
        for (final ok in ['can read pending deployments', 'no release.yml run', 'are both 0.8.2+2', 'has its summary', 'play note is', 'SonarCloud shows 0 new issues', 'no store listing changed']) {
          expect(out, contains('ok:   '), reason: out);
          expect(out, contains(ok), reason: out);
        }
        expect(out, isNot(contains('FAIL')));
      });

      // ID-1251: no pull request check builds the iPhone app, so a release needs the MacBook's record for what it carries.
      test('a release whose iPhone app or packages have not been tested on the MacBook fails it', () async {
        final lib = shPath(File('scripts/ios-record-lib.sh').absolute.path);
        Future<void> record() async {
          final res = await runSh(shell!, ['-c', 'cd "$r/work" && . "$lib" && mkdir -p .claude && ios_tests_digest > "\$IOS_TESTS_RECORD"']);
          expect(res.exitCode, 0, reason: '${res.stderr}');
        }

        File('${root.path}/work/.gitignore').writeAsStringSync('.claude/\n');
        File('${root.path}/work/ios/Runner/a.swift')
          ..createSync(recursive: true)
          ..writeAsStringSync('// a\n');
        File('${root.path}/work/ios/Runner-b.txt').writeAsStringSync('b\n');
        File('${root.path}/work/pubspec.lock').writeAsStringSync('a: 1\n');
        await commitRelease();
        expect(await check(), allOf(contains('FAIL: the iPhone tests are not recorded'), contains('exit=1')));
        await record();
        expect(await check(), allOf(contains('ok:   the iPhone tests are recorded'), contains('exit=0')));
        // As a bot's update merged on GitHub does: a commit after the record was made.
        File('${root.path}/work/pubspec.lock').writeAsStringSync('a: 2\n');
        await commitRelease();
        expect(await check(), contains('FAIL: the iPhone tests are not recorded'));
      });

      // ID-988: SonarCloud answers "0 issues" for a pull request it has not read, so it is asked whether it has.
      test('a pull request SonarCloud has not analysed yet fails it, saying so', () async {
        await commitRelease();
        setState('sonar_prs', '{"pullRequests":[{"key":"109","title":"x"}]}');
        final out = await check();
        expect(out, contains('FAIL: SonarCloud has not analysed pull request 110 yet'), reason: out);
        expect(out, isNot(contains('SonarCloud shows 0 new issues')));
        expect(out, contains('exit=1'));
      });

      test('no gh call is made in a way that has it add its hint lines, when a coding agent runs the script', () async {
        await commitRelease();
        final out = await run(preflight, '110 dev', extraEnv: 'AI_AGENT=x CLAUDECODE=1; export AI_AGENT CLAUDECODE');
        expect(out, contains('PREFLIGHT PASSED'), reason: out);
        expect(calls(), isNotEmpty);
        expect(File(state('hints')).existsSync(), isFalse, reason: 'no call saw AI_AGENT or CLAUDECODE');
      });

      test('every call it makes to gh uses the login: the token variables are not seen', () async {
        await commitRelease();
        await check();
        expect(calls(), isNotEmpty);
        for (final l in calls().trim().split('\n')) {
          expect(l, endsWith('[GITHUB_TOKEN=unset GH_TOKEN=unset]'), reason: l);
        }
      });

      test('a login that cannot read pending deployments fails it, naming the refusal', () async {
        await commitRelease();
        setState('login_fail', '1');
        final out = await check();
        expect(out, contains('FAIL: the gh login cannot read pending deployments'), reason: out);
        expect(out, contains('Resource not accessible by personal access token'));
        expect(out, contains('PREFLIGHT FAILED'));
        expect(out, contains('exit=1'));
      });

      test('a release run still queued or running fails it', () async {
        await commitRelease();
        setState('release_busy', '1\n');
        final out = await check();
        expect(out, contains('FAIL: release.yml has 1 run(s) queued or running'), reason: out);
        expect(out, contains('exit=1'));
      });

      test('a pubspec that disagrees with the newest block fails it, naming both', () async {
        await commitRelease(pubspec: '0.8.3+3');
        final out = await check();
        expect(out, contains('FAIL: pubspec.yaml says 0.8.3+3 and the newest CHANGELOG block is 0.8.2+2'), reason: out);
      });

      test('a block still in progress fails it', () async {
        await commitRelease(changelog: _changelog.replaceFirst('A summary of the release', 'in progress'));
        final out = await check();
        expect(out, contains("FAIL: the newest CHANGELOG block still says 'in progress'"), reason: out);
      });

      test('a block with no play fence fails it', () async {
        await commitRelease(changelog: _changelog.replaceFirst(RegExp(r'```play[\s\S]*?```\n\n'), ''));
        final out = await check();
        expect(out, contains('FAIL: the newest CHANGELOG block has no ```play fence'), reason: out);
      });

      test('a play note of 501 characters fails it and one of 500 does not', () async {
        String withNote(int chars) => _changelog.replaceFirst('• One thing a user will notice\n• Full changelog https://example.invalid/CHANGELOG.md', 'x' * chars);
        await commitRelease(changelog: withNote(501));
        expect(await check(), allOf(contains('FAIL: the play note is 501 characters'), contains('exit=1')));
        await commitRelease(changelog: withNote(500));
        final out = await check();
        expect(out, contains('the play note is 500 characters'), reason: out);
        expect(out, isNot(contains('FAIL')));
      });

      test('a listed language with no note, or one over 500, fails it (ID-1097)', () async {
        const languages = '{\n  "en": {"storeFolder": ""},\n  "es": {"storeFolder": "es"}\n}\n';
        File('${root.path}/work/lib/l10n/languages.json')
          ..createSync(recursive: true)
          ..writeAsStringSync(languages);
        await commitRelease();
        expect(await check(), contains('no ```play-es fence'));
        String withSpanish(int length) => _changelog.replaceFirst('- ID-1', '```play-es\n${'a' * length}\n```\n\n- ID-1');
        await commitRelease(changelog: withSpanish(501));
        expect(await check(), contains('the es play note is 501 characters'));
        await commitRelease(changelog: withSpanish(500));
        final out = await check();
        expect(out, contains('the es play note is 500 characters'), reason: out);
        expect(out, contains('PREFLIGHT PASSED'), reason: out);
      });

      test('the note is counted in characters, not bytes: 400 bullets are 400, though they are 1,200 bytes', () async {
        await commitRelease(changelog: _changelog.replaceFirst('• One thing a user will notice\n• Full changelog https://example.invalid/CHANGELOG.md', '•' * 400));
        final out = await check();
        expect(out, contains('the play note is 400 characters'), reason: out);
        expect(out, isNot(contains('FAIL')));
      });

      test('SonarCloud showing a new issue, or a new duplicated line, fails it', () async {
        await commitRelease();
        setState('sonar_issues', '{"total":2,"issues":[{},{}]}');
        expect(await check(), contains('FAIL: SonarCloud shows 2 new issue(s) and 0 new duplicated line(s) on pull request 110'));
        setState('sonar_issues', '{"total":0}');
        setState('sonar_dup', '{"component":{"measures":[{"metric":"new_duplicated_lines","periods":[{"index":1,"value":"14"}]}]}}');
        expect(await check(), contains('FAIL: SonarCloud shows 0 new issue(s) and 14 new duplicated line(s)'));
      });

      test('an answer from SonarCloud that cannot be read fails it, and no pull request number skips the check', () async {
        await commitRelease();
        setState('sonar_issues', '');
        expect(await check(), contains('FAIL: SonarCloud\'s answer for pull request 110 could not be read'));
        final skipped = await check(args: '"" dev');
        expect(skipped, contains('skip: no pull request number given'));
        expect(skipped, isNot(contains('FAIL')), reason: skipped);
      });

      test('a changed store screenshot is a note, not a failure: both listings are part of the release', () async {
        await commitRelease(pictures: true);
        final out = await check();
        expect(out, contains('note: the store listings changed since v0.8.1'), reason: out);
        expect(out, contains('PREFLIGHT PASSED'));
      });

      test('every failure is reported, not only the first', () async {
        await commitRelease(pubspec: '0.8.3+3');
        setState('login_fail', '1');
        setState('release_busy', '2\n');
        final out = await check();
        expect(out, contains('PREFLIGHT FAILED: 3 problem(s)'), reason: out);
      });
    });

    // ------------------------------------------------------------------------------------- the preflight's Snyk scan
    group('release-preflight.sh, the Snyk scan (ID-1010)', () {
      Future<String> check({String extraEnv = ''}) => run(preflight, '110 dev', extraEnv: extraEnv);
      int scans() => File(state('snyk_calls')).existsSync() ? File(state('snyk_calls')).readAsLinesSync().length : 0;

      /// Puts [text] in the work tree at [path] and commits it as part of the release.
      Future<void> commitFile(String path, String text) async {
        File('${root.path}/work/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
        await commitRelease();
      }

      test('a release that changes no code is not scanned', () async {
        await commitRelease();
        final out = await check();
        expect(out, contains('ok:   no code changed since v0.8.1, so no Snyk scan was run'), reason: out);
        expect(scans(), 0);
      });

      test('the known findings pass, and only the committed files are scanned', () async {
        await commitFile('lib/a.dart', 'void a() {}\n');
        File('${root.path}/work/private.md').writeAsStringSync('never uploaded\n');
        setState('snyk_out', _sarif([('python/PT', 'scripts/a.py')]));
        setState('snyk_exit', '1');
        final out = await check();
        expect(out, contains('ok:   Snyk found nothing new'), reason: out);
        expect(out, contains('PREFLIGHT PASSED'), reason: out);
        expect(scans(), 1);
        final saw = File(state('snyk_saw')).readAsLinesSync();
        expect(saw, contains('lib/a.dart'));
        expect(saw, isNot(contains('private.md')));
      });

      test('a finding that is not known fails it, naming the type and file', () async {
        await commitFile('lib/a.dart', 'void a() {}\n');
        setState('snyk_out', _sarif([('dart/PT', 'lib/a.dart')]));
        setState('snyk_exit', '1');
        final out = await check();
        expect(out, contains('FAIL: Snyk found something new: 1 dart/PT lib/a.dart'), reason: out);
        expect(out, contains('exit=1'));
      });

      test('one more of a known type in a known file fails it', () async {
        await commitFile('scripts/a.py', 'x = 1\n');
        setState('snyk_out', _sarif([('python/PT', 'scripts/a.py'), ('python/PT', 'scripts/a.py')]));
        setState('snyk_exit', '1');
        expect(await check(), contains('FAIL: Snyk found something new: 1 python/PT scripts/a.py'));
      });

      test('the same code is scanned once, however often the preflight runs', () async {
        await commitFile('lib/a.dart', 'void a() {}\n');
        await check();
        await commitFile('notes.md', 'a later commit that changes no code\n');
        final out = await check();
        expect(out, contains('ok:   Snyk found nothing new'), reason: out);
        expect(out, contains('saved result'), reason: out);
        expect(scans(), 1);
        await commitFile('lib/a.dart', 'void a() { a(); }\n');
        await check();
        expect(scans(), 2);
      });

      test('a scan that cannot run is skipped with its reason, and is tried again next time', () async {
        await commitFile('lib/a.dart', 'void a() {}\n');
        setState('snyk_out', 'ERROR Authentication error (SNYK-0005)\n');
        setState('snyk_exit', '2');
        final out = await check();
        expect(out, contains('skip: Snyk could not scan (exit 2): ERROR Authentication error'), reason: out);
        expect(out, contains('PREFLIGHT PASSED'), reason: out);
        await check();
        expect(scans(), 2, reason: 'a failure is not saved as a result');
      });

      test('no Snyk tool is a skip, not a failure', () async {
        await commitFile('lib/a.dart', 'void a() {}\n');
        final out = await check(extraEnv: 'SNYK_BIN=/nowhere/snyk; export SNYK_BIN');
        expect(out, contains('skip: the Snyk tool was not found'), reason: out);
        expect(out, contains('PREFLIGHT PASSED'), reason: out);
      });

      test('the known list in the repository names files that exist, and holds twelve findings', () {
        final entries = File('scripts/snyk-known.txt')
            .readAsLinesSync()
            .where((l) => l.isNotEmpty && !l.startsWith('#'))
            .map((l) => l.split(RegExp(r'\s+')))
            .toList();
        for (final e in entries) {
          expect(File(e[2]).existsSync(), isTrue, reason: e[2]);
          expect(e, contains('#'), reason: 'each entry says why it is a false alarm: ${e[2]}');
        }
        expect(entries.fold<int>(0, (n, e) => n + int.parse(e[0])), 12);
      });
    });

    // ------------------------------------------------------------------------------- the pull request's checks
    /// A run whose one running step, the simulator tests, began at [from].
    String running(DateTime from) => '{"workflowName":"Quality & security","jobs":[{"name":"iOS simulator build","steps":'
        '[{"name":"Run the iOS tests on a simulator","status":"in_progress","conclusion":"","startedAt":"${from.toIso8601String()}"}]}]}';

    // ID-1241: named once, and nothing is cancelled for it.
    test('the watcher names a step running well past its recorded times, once, and leave it running', () async {
      final now = DateTime.now().toUtc();
      setState('status_700', 'in_progress|\nin_progress|\nin_progress|\ncompleted|success\n');
      setState('steps_700', running(now.subtract(const Duration(hours: 3))));
      final pr = await run(watchPr, '110');
      expect('SLOW STEP in run 700, left running: iOS simulator build: '.allMatches(pr), hasLength(1), reason: pr);
      expect(pr, contains('every check passed'));

      File(state('status_700.n')).deleteSync();
      setState('steps_700', running(now.subtract(const Duration(minutes: 1))));
      final normal = await run(watchPr, '110');
      expect(normal, isNot(contains('SLOW STEP')), reason: normal);
      expect(normal, contains('every check passed'));

      expect(count('cancels') + count('reruns'), 0);
    });

    group('watch-pr.sh', () {
      Future<String> watch() => run(watchPr, '110');

      test('checks that pass, with every other check of the pull request passing, end it at once with exit 0', () async {
        setState('status_700', 'in_progress|\ncompleted|success\n');
        final out = await watch();
        expect(out, contains('pull request 110: every check passed'), reason: out);
        expect(out, contains('exit=0'));
        expect(count('cancels'), 0);
        expect(count('reruns'), 0);
      });

      test('a read of GitHub that fails is tried again, and the watch stops only when five in a row fail', () async {
        setState('status_700', 'completed|success\n');
        setState('status_down', '4');
        var out = await watch();
        expect(out, contains('pull request 110: every check passed'), reason: out);
        File(state('status_down_done')).deleteSync();
        setState('status_down', '5');
        out = await watch();
        expect(out, contains('STOP: cannot read run 700'), reason: out);
      });

      test('a step that has failed in a job still running cancels the run and re-runs its failed jobs once, then the checks pass', () async {
        setState('status_700', 'in_progress|\nin_progress|\ncompleted|cancelled\nin_progress|\ncompleted|success\n');
        setState('stuck_700', '=\niOS simulator build\n=\n=\n');
        final out = await watch();
        expect(out, contains('a step has failed in a job still running: iOS simulator build'), reason: out);
        expect(out, contains('cancelling run 700 and re-running its failed jobs once'));
        expect(count('cancels'), 1);
        expect(count('reruns'), 1);
        expect(out, contains('every check passed'));
        expect(out, contains('exit=0'));
        expect(calls().indexOf('run cancel'), lessThan(calls().indexOf('run rerun')), reason: 'cancelled first, then re-run');
      });

      test('the same failure after the one re-run stops it, and nothing is cancelled a second time', () async {
        setState('status_700', 'in_progress|\ncompleted|cancelled\nin_progress|\nin_progress|\n');
        setState('stuck_700', 'iOS simulator build\n=\niOS simulator build\n');
        final out = await watch();
        expect(out, contains('STOP: a step failed again in iOS simulator build after the one re-run'), reason: out);
        expect(count('cancels'), 1);
        expect(count('reruns'), 1);
        expect(out, contains('exit=1'));
      });

      test('a run that ends in failure on a 429 is re-run once, and one that ends on anything else stops with the log', () async {
        setState('status_700', 'completed|failure\ncompleted|success\n');
        setState('failedlog_700', 'Build debug APK\tHTTP 429 from Maven Central\n');
        var out = await watch();
        expect(count('reruns'), 1, reason: out);
        expect(out, contains('every check passed'));
        File(state('calls')).deleteSync();
        File(state('reruns')).deleteSync();
        File(state('status_700.n')).deleteSync();
        setState('status_700', 'completed|failure\n');
        setState('failedlog_700', 'Quality\tTest failed: expected 1, got 2\n');
        out = await watch();
        expect(out, contains('Test failed: expected 1, got 2'), reason: out);
        expect(out, contains("STOP: run 700 ended 'failure'"));
        expect(count('reruns'), 0);
        expect(out, contains('exit=1'));
      });

      // ID-1083: the job never started, so only the annotation says why.
      const noRunner = 'X The job was not acquired by Runner of type hosted even after multiple attempts\n';

      test('a job no runner took is re-run up to four times, and the checks then pass', () async {
        setState('status_700', 'completed|failure\ncompleted|failure\ncompleted|failure\ncompleted|failure\ncompleted|success\n');
        setState('annotations_700', noRunner);
        setState('attempt_700', '1\n2\n3\n4\n');
        final out = await watch();
        expect(count('reruns'), 4, reason: out);
        expect(out, contains('every check passed'));
      });

      test('on its fifth attempt it stops', () async {
        setState('status_700', 'completed|failure\n');
        setState('annotations_700', noRunner);
        setState('attempt_700', '5\n');
        final out = await watch();
        expect(count('reruns'), 0, reason: out);
        expect(out, contains("STOP: run 700 ended 'failure'"));
      });

      // ID-1098, as GitHub answered on 2026-12-24: the run read as failed, its own re-run had started by the next look, and that
      // look had no log and no annotation.
      test('a re-run GitHub has already started is watched on, not stopped on', () async {
        for (final now in ['queued\n', 'completed\nqueued\n']) {
          for (final f in ['status_700', 'status_700.n', 'now_700', 'now_700.n']) {
            if (File(state(f)).existsSync()) File(state(f)).deleteSync();
          }
          setState('status_700', 'completed|failure\ncompleted|success\n');
          setState('now_700', now);
          final out = await watch();
          expect(out, contains('a re-run has already started'), reason: out);
          expect(out, contains('every check passed'), reason: out);
          expect(count('reruns'), 0, reason: 'no second re-run is asked for');
        }
      });

      test('a run that passed while another check of the pull request has not does not end it as passed', () async {
        setState('status_700', 'completed|success\n');
        setState('pr_checks_bad', '1\n');
        final res = await run(watchPr, '110', extraEnv: 'WATCH_INTERVAL=1; STALL_MINUTES=0; export WATCH_INTERVAL STALL_MINUTES');
        expect(res, isNot(contains('every check passed')), reason: res);
        expect(res, contains('STOP: the checks of pull request 110 have run for more than 0 minutes'));
      });

      test('no call to gh sees GITHUB_TOKEN or GH_TOKEN', () async {
        setState('status_700', 'completed|success\n');
        await watch();
        for (final l in calls().trim().split('\n')) {
          expect(l, endsWith('[GITHUB_TOKEN=unset GH_TOKEN=unset]'), reason: l);
        }
      });
    });

    // ------------------------------------------------------------------------------------------------ the driver
    group('drive-release.sh', () {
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

      test('a step of the release run well past its recorded times is named once, and the release goes on (ID-1241)', () async {
        await mergeRelease();
        setState('status_900', 'in_progress|\nin_progress|\ncompleted|success\n');
        setState('steps_900', running(DateTime.now().toUtc().subtract(const Duration(hours: 3))));
        final out = await drive('2 no tag');
        expect('SLOW STEP in run 900, left running: '.allMatches(out), hasLength(1), reason: out);
        expect(out, contains('STAGE DONE: tag'));
        expect(count('cancels') + count('reruns'), 0);
      });

      int at(String text) => calls().indexOf(text);

      test('a release with new pictures is tagged, watched, listed, promoted, approved once and read back, in that order', () async {
        await mergeRelease(pictures: true);
        final out = await drive();
        expect(out, contains('RELEASE DONE: v0.8.2 (build 2)'), reason: out);
        expect(out, contains('exit=0'));
        expect(await originTags(), contains('v0.8.2'));
        final order = [
          'run list --repo owner/repo --workflow release.yml',
          'workflow run app_store_listing.yml',
          'workflow run play_listing.yml',
          'build=2 -f source_track=internal -f target_track=alpha',
          'build=2 -f source_track=alpha -f target_track=beta',
          'build=2 -f source_track=beta -f target_track=** PRODUCTION **',
          'api -X POST repos/owner/repo/actions/runs/503/pending_deployments',
        ];
        final positions = [for (final c in order) at(c)];
        expect(positions, everyElement(greaterThanOrEqualTo(0)), reason: calls());
        expect(positions, orderedEquals([...positions]..sort()), reason: 'in this order: ${calls()}');
        expect(count('approvals'), 1);
        expect(out, contains('Google Play: Promoted 2 (v0.8.2)'));
        expect(out, contains('App Store: Sent 0.8.2 (2) to App Review'));
      });

      // ID-1211: Andrew looks at the test builds before production, so each stage can be run alone and checks the one before.
      group('one stage at a time', () {
        const alpha = 'Promote build 2 - internal to alpha';
        const beta = 'Promote build 2 - alpha to beta';

        test('tag stops after the release run, and promotes and lists nothing', () async {
          await mergeRelease(pictures: true);
          final out = await drive('2 auto tag');
          expect(out, allOf(contains('STAGE DONE: tag'), contains('2 auto listings'), contains('exit=0')), reason: out);
          expect(await originTags(), contains('v0.8.2'));
          expect(calls(), isNot(contains('workflow run')));
        });

        test('no later stage makes the tag', () async {
          await mergeRelease();
          for (final stage in ['listings', 'alpha', 'beta', 'production']) {
            final out = await drive('2 auto $stage');
            expect(out, allOf(contains('STOP: there is no tag v0.8.2'), contains('exit=1')), reason: stage);
          }
          expect(await originTags(), isNot(contains('v0.8.2')));
          expect(calls(), isNot(contains('workflow run')));
        });

        test('listings publishes both and stops there', () async {
          await mergeRelease(pictures: true);
          await drive('2 auto tag');
          final out = await drive('2 auto listings');
          expect(out, contains('STAGE DONE: listings'), reason: out);
          expect(count('n_app_store_listing.yml'), 1);
          expect(count('n_play_listing.yml'), 1);
          expect(calls(), isNot(contains('workflow run promote.yml')));
        });

        test('alpha waits for changed listings to be published after the release run started', () async {
          await mergeRelease(pictures: true);
          await drive('2 auto tag');
          for (final at in ['null', '2026-12-20T09:59:59Z']) {
            setState('listed_at', '$at\n');
            expect(await drive('2 auto alpha'), contains('has not been published since the release run'), reason: at);
          }
          expect(calls(), isNot(contains('workflow run')));
          setState('listed_at', '2026-12-20T10:30:00Z\n');
          final out = await drive('2 auto alpha');
          expect(out, contains('STAGE DONE: alpha'), reason: out);
          expect(count('n_promote.yml'), 1);
          expect(calls(), contains('source_track=internal -f target_track=alpha'));
        });

        test('beta waits for alpha on both stores, and production for beta', () async {
          await mergeRelease();
          await drive('2 auto tag');
          const wrong = [
            '',
            'Promote build 1 - internal to alpha\nPromote build 1 - alpha to beta',
            '$alpha (dry run)\n$beta (dry run)',
            '$alpha (Google Play only)\n$beta (App Store only)',
          ];
          for (final titles in wrong) {
            setState('promoted', '$titles\n');
            expect(await drive('2 auto beta'), contains('no successful promotion from internal to alpha'), reason: titles);
            expect(await drive('2 auto production'), contains('no successful promotion from alpha to beta'), reason: titles);
          }
          expect(calls(), isNot(contains('workflow run')));
          expect(count('approvals'), 0);
        });

        test('beta and production each promote once, and only production is approved and read back', () async {
          await mergeRelease();
          await drive('2 auto tag');
          setState('promoted', '$alpha (App Store only)\n$alpha (Google Play only)\n');
          var out = await drive('2 auto beta');
          expect(out, contains('STAGE DONE: beta'), reason: out);
          expect(count('n_promote.yml'), 1);
          expect(count('approvals'), 0);
          setState('promoted', '$beta\n$alpha\n');
          out = await drive('2 auto production');
          expect(out, contains('RELEASE DONE: v0.8.2 (build 2)'), reason: out);
          expect(count('n_promote.yml'), 2);
          expect(count('approvals'), 1);
          expect(calls(), isNot(contains('source_track=internal')));
        });

        test('a stage it does not know is refused', () async {
          await mergeRelease();
          expect(await drive('2 auto everything'), contains('exit=2'));
          expect(calls(), isEmpty);
        });
      });

      test('no call to gh sees GITHUB_TOKEN or GH_TOKEN', () async {
        await mergeRelease();
        await drive();
        for (final l in calls().trim().split('\n')) {
          expect(l, endsWith('[GITHUB_TOKEN=unset GH_TOKEN=unset]'), reason: l);
        }
      });

      test('with no new picture the listings are left alone, and "yes" forces them and "no" suppresses them', () async {
        await mergeRelease();
        var out = await drive();
        expect(out, contains('no store listing changed since v0.8.1'), reason: out);
        expect(calls(), isNot(contains('listing.yml')));
        File(state('calls')).deleteSync();
        File(state('n_promote.yml')).deleteSync();
        out = await drive('2 yes');
        expect(calls(), contains('workflow run app_store_listing.yml'));
        expect(calls(), contains('workflow run play_listing.yml'));
      });

      // ID-1064: the Spanish listing text changed with no new picture, and no release would have published it.
      test('changed listing text alone publishes both listings', () async {
        Directory('${root.path}/work/play-store/es').createSync(recursive: true);
        File('${root.path}/work/play-store/es/description.md').writeAsStringSync('texto\n');
        await mergeRelease();
        final out = await drive();
        expect(out, contains('the store listings changed since v0.8.1'), reason: out);
        expect(calls(), contains('workflow run app_store_listing.yml'));
        expect(calls(), contains('workflow run play_listing.yml'));
      });

      test('"no" keeps the listings back even when a picture changed', () async {
        await mergeRelease(pictures: true);
        await drive('2 no');
        expect(calls(), isNot(contains('listing.yml')));
        expect(calls(), contains('workflow run promote.yml'));
      });

      test('a release run that fails on a 429 is re-run once and the release goes on', () async {
        await mergeRelease();
        setState('status_900', 'in_progress|\ncompleted|failure\ncompleted|success\n');
        setState('failedlog_900', 'Build the Android release\tFAILED: HTTP 429 from Maven Central\n');
        final out = await drive();
        expect(count('reruns'), 1, reason: out);
        expect(out, contains('worth one re-run'));
        expect(out, contains('RELEASE DONE'));
      });

      test('a release run with a job no runner took is re-run and the release goes on (ID-1083)', () async {
        await mergeRelease();
        setState('status_900', 'completed|failure\ncompleted|failure\ncompleted|success\n');
        setState('annotations_900', 'X The job was not acquired by Runner of type hosted even after multiple attempts\n');
        setState('attempt_900', '1\n2\n');
        final out = await drive();
        expect(count('reruns'), 2, reason: out);
        expect(out, contains('RELEASE DONE'));
      });

      test('a release run whose re-run GitHub has already started is watched on (ID-1098)', () async {
        await mergeRelease();
        setState('status_900', 'completed|failure\ncompleted|success\n');
        setState('now_900', 'queued\n');
        final out = await drive();
        expect(count('reruns'), 0, reason: out);
        expect(out, contains('RELEASE DONE'), reason: out);
      });

      test('a release run that fails on anything else stops the script with the log, and nothing more is started', () async {
        await mergeRelease(pictures: true);
        setState('status_900', 'completed|failure\n');
        setState('failedlog_900', 'Android build\terror: the Dart compiler exited unexpectedly\n');
        final out = await drive();
        expect(out, contains('STOP: the release run ended \'failure\''), reason: out);
        expect(out, contains('the Dart compiler exited unexpectedly'), reason: 'the log tail is printed');
        expect(out, contains('exit=1'));
        expect(count('reruns'), 0);
        expect(calls(), isNot(contains('workflow run')));
        expect(calls(), isNot(contains('--cancel')));
        expect(calls(), isNot(contains('run cancel')), reason: 'a release run is never cancelled');
      });

      test('a second failure after the one re-run stops it', () async {
        await mergeRelease();
        setState('status_900', 'completed|failure\ncompleted|failure\n');
        setState('failedlog_900', 'HTTP 429\n');
        final out = await drive();
        expect(count('reruns'), 1, reason: out);
        expect(out, contains('after its one re-run'));
        expect(out, contains('exit=1'));
        expect(calls(), isNot(contains('workflow run')));
      });

      test('a promotion that has not got its title yet is waited for, and the release goes on (ID-1001)', () async {
        await mergeRelease();
        setState('untitled_looks', '3\n');
        final out = await drive();
        expect(out, contains('RELEASE DONE'), reason: out);
        expect(count('approvals'), 1);
      });

      test('a promotion that never gets its title is left alone and never approved (ID-1001)', () async {
        await mergeRelease();
        setState('untitled_looks', '1000\n');
        final out = await drive();
        expect(out, contains("STOP: run 501 is titled 'Promote release'"), reason: out);
        expect(count('approvals'), 0);
        expect(out, contains('exit=1'));
      });

      test('a promotion titled for another build is left alone and never approved', () async {
        await mergeRelease();
        setState('title_force_503', 'Promote build 619 - beta to ** PRODUCTION **\n');
        final out = await drive();
        expect(out, contains("STOP: run 503 is titled 'Promote build 619 - beta to ** PRODUCTION **'"), reason: out);
        expect(count('approvals'), 0);
        expect(out, contains('exit=1'));
      });

      test('an approval the login is refused stops it with the refusal, and the run is not read as done', () async {
        await mergeRelease();
        setState('approve_fail', '1');
        final out = await drive();
        expect(out, contains('STOP: the approval of run 503 was refused'), reason: out);
        expect(out, contains('Resource not accessible by personal access token'));
        expect(out, isNot(contains('RELEASE DONE')));
      });

      test('a production run that passes but whose log has no Apple or Google line is not confirmed', () async {
        await mergeRelease();
        setState('log', 'Promote Google Play Track\tPromoted 2 (v0.8.2), version code 2 from beta to production.\n');
        var out = await drive();
        expect(out, contains("has no 'Sent ... (2) to App Review' line"), reason: out);
        expect(out, isNot(contains('RELEASE DONE')));
        File(state('calls')).deleteSync();
        File(state('n_promote.yml')).deleteSync();
        setState('log', 'Promote on the App Store\tSent 0.8.2 (2) to App Review.\n');
        out = await drive();
        expect(out, contains("has no 'Promoted 2' line from Google Play"), reason: out);
      });

      test('a build number that is not the one on main stops it before anything is tagged', () async {
        await mergeRelease();
        final out = await drive('9');
        expect(out, contains("STOP: build 9 was given, and pubspec.yaml on origin/main says '0.8.2+2'"), reason: out);
        expect(await originTags(), isNot(contains('v0.8.2')));
        expect(calls(), isNot(contains('workflow run')));
      });

      test('a release run that is still queued or running stops it before the tag', () async {
        await mergeRelease();
        setState('release_busy', '1\n');
        final out = await drive();
        expect(out, contains("STOP: release.yml has '1' run(s) queued or running"), reason: out);
        expect(await originTags(), isNot(contains('v0.8.2')));
      });

      test('a tag already on origin is not made again, and the release run is still watched', () async {
        await mergeRelease();
        await runSh(shell!, ['-c', 'cd "$r/work" && git fetch -q origin && git tag v0.8.2 origin/main && git push -q origin v0.8.2']);
        final out = await drive();
        expect(out, contains('tag v0.8.2 is already on origin'), reason: out);
        expect(out, contains('RELEASE DONE'));
      });

      test('every read of GitHub that fails once is tried again, and nothing that changes something is repeated (ID-1143)', () async {
        await mergeRelease(pictures: true);
        setState('flaky', '1');
        final checked = await run(preflight, '110 origin/main');
        expect(checked, contains('can read pending deployments'), reason: checked);
        expect(checked, isNot(contains('could not read the release.yml runs')), reason: checked);
        for (final f in Directory(state('')).listSync().where((f) => f.path.contains('seen_'))) {
          f.deleteSync();
        }
        final out = await drive();
        expect(out, contains('RELEASE DONE'), reason: out);
        expect(out, contains('exit=0'));
        expect(count('n_promote.yml'), 3);
        expect(count('n_app_store_listing.yml'), 1);
        expect(count('n_play_listing.yml'), 1);
        expect(count('approvals'), 1);
      });

      test('a run that goes on past the stall limit stops it without cancelling anything', () async {
        await mergeRelease();
        setState('status_900', 'in_progress|\n');
        final res = await run(driver, '2', extraEnv: 'WATCH_INTERVAL=1; STALL_MINUTES=0; export WATCH_INTERVAL STALL_MINUTES');
        expect(res, contains('has run for more than 0 minutes. Nothing was cancelled'), reason: res);
        expect(calls(), isNot(contains('cancel')));
      });
    });
  });
}
