// scripts/open-bot-pr.sh, run for real against a git repository and a fake `gh` (ID-922), and the split in
// weekly_updates.yml that makes it matter: the jobs that run new upstream code hold no token that can write.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;
import 'release_gate_test.dart' show jobBlock;

/// Answers `pr list` from the files the test sets, and records every call.
const String _gh = r'''#!/bin/sh
echo "$*" >> "$STATE/calls"
case "$1 $2" in
  "pr list") case "$*" in *"--head"*) cat "$STATE/open_here" 2>/dev/null || echo 0 ;; *) cat "$STATE/open_prs" 2>/dev/null ;; esac ;;
  "pr view") echo 101 ;;
esac
exit 0
''';

/// What in [job] runs code from upstream: Flutter or Dart, Gradle, or a program just downloaded.
final RegExp _runsUpstream = RegExp(r'^\s*(?:run: |- )?(?:flutter |dart |\./android/gradlew|"\$bin"|"\$d/)', multiLine: true);

/// The jobs of [yml] that can both write to the repository and run upstream code.
List<String> jobsThatDoBoth(String yml) {
  final jobs = yml.substring(yml.indexOf('\njobs:'));
  final top = yml.substring(0, yml.indexOf('\njobs:'));
  final ids = RegExp(r'^  ([a-z][a-z0-9-]*):$', multiLine: true).allMatches(jobs).map((m) => m.group(1)!);
  bool writes(String text) => RegExp(r'^\s+[a-z-]+: write\b', multiLine: true).hasMatch(text);
  return [
    for (final id in ids)
      if (_runsUpstream.hasMatch(jobBlock(jobs, id)) && (writes(jobBlock(jobs, id)) || (writes(top) && !jobBlock(jobs, id).contains('permissions:')))) id
  ];
}

void main() {
  final weekly = File('.github/workflows/weekly_updates.yml').readAsStringSync().replaceAll('\r\n', '\n');
  final release = File('.github/workflows/release.yml').readAsStringSync().replaceAll('\r\n', '\n');

  group('weekly_updates.yml', () {
    test('no job that runs upstream code can write to the repository', () {
      expect(jobsThatDoBoth(weekly), isEmpty);
      for (final id in ['flutter', 'packages', 'android-tools', 'helpers']) {
        expect(_runsUpstream.hasMatch(jobBlock(weekly, id)), isTrue, reason: 'the check can see that $id runs upstream code');
        expect(jobBlock(weekly, '$id-pr'), contains('sh scripts/open-bot-pr.sh $id '), reason: id);
        expect(jobBlock(weekly, '$id-pr'), contains('contents: write'), reason: id);
      }
    });

    test('control: with the write permission back for the whole workflow, as it was until build 617, all four are named', () {
      final old = weekly.replaceFirst('permissions:\n  contents: read', 'permissions:\n  contents: write # to push');
      expect(jobsThatDoBoth(old), ['flutter', 'packages', 'android-tools', 'helpers']);
    });

    test('every checkout leaves the token out of the repository, and no token is in every step', () {
      final checkouts = 'uses: actions/checkout@'.allMatches(weekly).length;
      expect('persist-credentials: false'.allMatches(weekly).length, checkouts);
      expect(weekly.substring(0, weekly.indexOf('\njobs:')), isNot(contains('GH_TOKEN')));
    });

    test('no Flutter or Gradle cache is shared between these jobs and the builds that are signed', () {
      expect(weekly, isNot(contains('cache: true')));
      for (final id in ['android-build', 'release', 'ios-release']) {
        expect(jobBlock(release, id), isNot(matches(RegExp(r'cache: (true|gradle)'))), reason: id);
      }
    });

    test('a version read from upstream reaches a step as a variable, never as text in its script (ID-923)', () {
      for (final m in RegExp(r'run: (?:\|\n((?: {10}.*\n|\n)+)|(.*)\n)').allMatches(weekly)) {
        expect(m.group(0), isNot(contains(r'${{ steps')), reason: m.group(0));
      }
    });
  });

  final shell = findShell();
  group('open-bot-pr.sh', skip: shell == null ? 'no POSIX shell on the PATH' : null, () {
    late Directory root;
    late String r;
    setUp(() async {
      root = Directory.systemTemp.createTempSync('bot_pr_');
      r = shPath(root.path);
      Directory('${root.path}/state').createSync();
      Directory('${root.path}/bin').createSync();
      File('${root.path}/bin/gh').writeAsStringSync(_gh);
      final made = await runSh(shell!, [
        '-c',
        '''
chmod +x "$r/bin/gh"
git init -q --bare "$r/origin.git"
git init -q "$r/work" && cd "$r/work" || exit 1
git config user.email t@example.com; git config user.name t; git config core.autocrlf false
mkdir -p android/app lib .github/workflows tool
for f in pubspec.yaml pubspec.lock THIRD-PARTY-NOTICES.md android/app/gradle.lockfile lib/binary_installer.dart lib/main.dart .github/workflows/release.yml tool/android_tools.dart; do echo one > \$f; done
git add -A && git commit -qm dev && git branch -M dev
'''
      ]);
      expect(made.exitCode, 0, reason: '${made.stdout}${made.stderr}');
    });
    tearDown(() => root.deleteSync(recursive: true));

    /// Makes a proposal with [change] run in the work tree, then runs the script on it.
    Future<String> propose(String kind, String change, {required String branch, String ready = 'true', String openHere = '0', String openPrs = ''}) async {
      File('${root.path}/state/open_here').writeAsStringSync('$openHere\n');
      File('${root.path}/state/open_prs').writeAsStringSync(openPrs);
      final res = await runSh(shell!, [
        '-c',
        '''
PATH="$r/bin:\$PATH"; export PATH
cd "$r/work" || exit 9
mkdir -p "$r/p"; $change
git add -A; git diff --cached --binary > "$r/p/change.patch"; git reset -q --hard
printf '%b' '$branch' > "$r/p/branch.txt"; echo $ready > "$r/p/ready.txt"; echo 'A title' > "$r/p/title.txt"; echo body > "$r/p/body.md"
STATE="$r/state" GITHUB_REPOSITORY=owner/repo GH_TOKEN=x PUSH_URL="$r/origin.git" sh "${shPath(File('scripts/open-bot-pr.sh').absolute.path)}" $kind "$r/p"
echo "exit=\$?"; echo "branches=\$(git -C "$r/origin.git" for-each-ref --format='%(refname:short)' | tr '\\n' ' ')"
'''
      ]);
      return '${res.stdout}${res.stderr}';
    }

    String calls() => File('${root.path}/state/calls').existsSync() ? File('${root.path}/state/calls').readAsStringSync() : '';

    test('a proposal that keeps to its files is pushed and opened, and the one it replaces is closed', () async {
      final out = await propose('flutter', 'echo two > pubspec.yaml; echo two > pubspec.lock',
          branch: r'bot/flutter-3.51.0\n', openPrs: '97 bot/flutter-3.50.4\n98 bot/helpers-jq1.8.3-mailsend\n101 bot/flutter-3.51.0\n');
      expect(out, contains('exit=0'));
      expect(out, contains('branches=bot/flutter-3.51.0'));
      expect(calls(), contains('pr create --repo owner/repo --base dev --head bot/flutter-3.51.0 --title A title'));
      expect(RegExp(r'pr close (\d+)').allMatches(calls()).map((m) => m.group(1)), ['97'], reason: 'its own kind, and not itself');
    });

    test('one whose checks did not all pass is a draft', () async {
      final out = await propose('helpers', 'echo two > lib/binary_installer.dart', branch: r'bot/helpers-jq1.8.3-mailsendv1.0.16\n', ready: 'false');
      expect(out, contains('exit=0'));
      expect(calls(), contains('--draft'));
    });

    test('the packages pull request is updated in place when it is open', () async {
      final out = await propose('packages', 'echo two > android/app/gradle.lockfile', branch: r'bot/weekly-packages\n', openHere: '1');
      expect(out, contains('exit=0'));
      expect(calls(), contains('pr edit bot/weekly-packages'));
      expect(calls(), isNot(contains('pr create')));
    });

    // What the split is for: each of these is what code running in the first job could leave behind.
    for (final (what, kind, change, branch) in const [
      ('a workflow', 'flutter', 'echo two > pubspec.yaml; echo evil > .github/workflows/release.yml', r'bot/flutter-3.51.0\n'),
      ('the app', 'packages', 'echo two > pubspec.lock; echo evil > lib/main.dart', r'bot/weekly-packages\n'),
      ('a file of another kind', 'helpers', 'echo two > pubspec.yaml', r'bot/helpers-jq1.8.3-mailsend\n'),
      ('a new file', 'packages', 'echo evil > android/app/new.lockfile', r'bot/weekly-packages\n'),
      ('a file taken away', 'packages', 'rm pubspec.lock', r'bot/weekly-packages\n'),
      ('nothing', 'flutter', ':', r'bot/flutter-3.51.0\n'),
      ('the branch dev', 'flutter', 'echo two > pubspec.yaml', r'dev\n'),
      ('a branch with shell in it', 'flutter', 'echo two > pubspec.yaml', r'bot/flutter-3;id\n'),
      ('two branch names', 'flutter', 'echo two > pubspec.yaml', r'bot/flutter-3.51.0\ndev\n'),
    ]) {
      test('a proposal that names $what is refused, and nothing is pushed', () async {
        final out = await propose(kind, change, branch: branch);
        expect(out, contains('::error::the proposal was refused and nothing was pushed'), reason: out);
        expect(out, contains('exit=1'));
        expect(out, contains('branches=\n'), reason: 'nothing reached the repository: $out');
        expect(calls(), isNot(contains('pr create')));
      });
    }
  });
}
