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

const String _pins = 'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved';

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

  // ID-1170: a checksum from the release it describes proves only that the two agree.
  test('jq is verified against its publisher\'s signature before it is run, and an unsigned helper stays a draft', () {
    final job = jobBlock(weekly, 'helpers');
    final verify = job.indexOf(r'gh attestation verify "$d/$f" --repo jqlang/jq');
    expect(verify, greaterThan(0));
    expect(verify, lessThan(job.indexOf(r'chmod +x "$d/jq-linux-amd64"')), reason: 'before anything downloaded is run');
    expect(job.indexOf('unset GH_TOKEN'), inExclusiveRange(verify, job.indexOf(r'chmod +x "$d/jq-linux-amd64"')),
        reason: 'the downloaded program is not handed the token');
    expect(job, contains("steps.plan.outputs.mailsend == '' }}"), reason: 'a mailsend-go update is a draft');
    expect(job, contains('mailsend-go signature, which it does not publish: check the release by hand=missing'));
  });

  test('whether a pull request is a draft is not decided by the job that ran upstream code (ID-1170)', () {
    expect(weekly, isNot(contains('ready.txt')));
    for (final id in ['flutter', 'packages', 'android-tools', 'helpers']) {
      expect(jobBlock(weekly, id), contains(r'ready: ${{ steps.'), reason: id);
      expect(jobBlock(weekly, '$id-pr'), contains('READY: \${{ needs.$id.outputs.ready }}'), reason: id);
    }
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
mkdir -p android/app lib .github/workflows tool ios/Runner.xcworkspace/xcshareddata/swiftpm
echo > ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved
for f in pubspec.yaml pubspec.lock THIRD-PARTY-NOTICES.md android/app/gradle.lockfile lib/binary_installer.dart lib/main.dart .github/workflows/release.yml tool/android_tools.dart; do echo > \$f; done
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
printf '%b' '$branch' > "$r/p/branch.txt"; echo 'A title' > "$r/p/title.txt"; echo body > "$r/p/body.md"
READY=$ready STATE="$r/state" GITHUB_REPOSITORY=owner/repo GH_TOKEN=x PUSH_URL="$r/origin.git" sh "${shPath(File('scripts/open-bot-pr.sh').absolute.path)}" $kind "$r/p"
echo "exit=\$?"; echo "branches=\$(git -C "$r/origin.git" for-each-ref --format='%(refname:short)' | tr '\\n' ' ')"
'''
      ]);
      return '${res.stdout}${res.stderr}';
    }

    /// Appends [line] to [file], as a change.
    String add(String file, String line) => "echo '$line' >> $file";
    final flutterLine = add('pubspec.yaml', '  flutter: 3.51.0');
    final lockLine = add('pubspec.lock', '  dart: ">=3.0.0"');

    String calls() => File('${root.path}/state/calls').existsSync() ? File('${root.path}/state/calls').readAsStringSync() : '';

    test('a proposal that keeps to its files is pushed and opened, and the one it replaces is closed', () async {
      final out = await propose('flutter', '$flutterLine; $lockLine',
          branch: r'bot/flutter-3.51.0\n', openPrs: '97 bot/flutter-3.50.4\n98 bot/helpers-jq1.8.3-mailsend\n101 bot/flutter-3.51.0\n');
      expect(out, contains('exit=0'));
      expect(out, contains('branches=bot/flutter-3.51.0'));
      expect(calls(), contains('pr create --repo owner/repo --base dev --head bot/flutter-3.51.0 --title A title'));
      expect(RegExp(r'pr close (\d+)').allMatches(calls()).map((m) => m.group(1)), ['97'], reason: 'its own kind, and not itself');
    });

    // ID-1294: a run that stopped part way left its branch, and every later run was refused by it.
    test('a branch left by a run that opened no pull request is replaced', () async {
      final left = 'git commit -q --allow-empty -m left && git push -q "\$r/origin.git" HEAD:refs/heads/bot/flutter-3.51.0 && git reset -q --hard HEAD~1'
          .replaceAll(r'$r', r);
      final out = await propose('flutter', '$left; $flutterLine', branch: r'bot/flutter-3.51.0\n');
      expect(out, contains('exit=0'));
      expect(calls(), contains('pr create --repo owner/repo --base dev --head bot/flutter-3.51.0'));
      final log = await runSh(shell!, ['-c', 'git -C "$r/origin.git" log --format=%s bot/flutter-3.51.0']);
      expect('${log.stdout}', allOf(contains('Flutter, from the weekly check'), isNot(contains('left'))));
    });

    test('with its pull request open already, only the one it replaces is closed', () async {
      final out = await propose('flutter', flutterLine,
          branch: r'bot/flutter-3.51.0\n', openHere: '1', openPrs: '97 bot/flutter-3.50.4\n101 bot/flutter-3.51.0\n');
      expect(out, contains('exit=0'));
      expect(calls(), isNot(contains('pr create')));
      expect(RegExp(r'pr close (\d+)').allMatches(calls()).map((m) => m.group(1)), ['97']);
    });

    test('one whose checks did not all pass is a draft', () async {
      final out = await propose('helpers', add('lib/binary_installer.dart', '      bytes: 2,'), branch: r'bot/helpers-jq1.8.3-mailsendv1.0.16\n', ready: 'false');
      expect(out, contains('exit=0'));
      expect(calls(), contains('--draft'));
    });

    test('the packages pull request is updated in place when it is open', () async {
      final out = await propose('packages', add('android/app/gradle.lockfile', 'a.b:c:1.0=debugClasspath,unified-test-platform-x'), branch: r'bot/weekly-packages\n', openHere: '1');
      expect(out, contains('exit=0'));
      expect(calls(), contains('pr edit bot/weekly-packages'));
      expect(calls(), isNot(contains('pr create')));
    });

    test('the packages pull request carries the iPhone package pins (ID-1298)', () async {
      final out = await propose('packages', '${add(_pins, '        "revision" : "${'a' * 40}",')}; ${add(_pins, '        "version" : "22.4.0"')}',
          branch: r'bot/weekly-packages\n');
      expect(out, contains('exit=0'), reason: out);
      expect(out, contains('branches=bot/weekly-packages'));
    });

    // What the split is for: each of these is what code running in the first job could leave behind.
    for (final (what, kind, change, branch) in const [
      ('a workflow', 'flutter', 'echo >> pubspec.yaml; echo evil > .github/workflows/release.yml', r'bot/flutter-3.51.0\n'),
      ('the app', 'packages', 'echo >> pubspec.lock; echo evil > lib/main.dart', r'bot/weekly-packages\n'),
      ('a file of another kind', 'helpers', 'echo >> pubspec.yaml', r'bot/helpers-jq1.8.3-mailsend\n'),
      ('a new file', 'packages', 'echo evil > android/app/new.lockfile', r'bot/weekly-packages\n'),
      ('a file taken away', 'packages', 'rm pubspec.lock', r'bot/weekly-packages\n'),
      ('nothing', 'flutter', ':', r'bot/flutter-3.51.0\n'),
      ('the branch dev', 'flutter', 'echo >> pubspec.yaml', r'dev\n'),
      ('a branch with shell in it', 'flutter', 'echo >> pubspec.yaml', r'bot/flutter-3;id\n'),
      ('two branch names', 'flutter', 'echo >> pubspec.yaml', r'bot/flutter-3.51.0\ndev\n'),
      // ID-1170: the right file, with a line the update never writes.
      ('a helper downloaded from elsewhere', 'helpers', 'echo "      url: \'https://example.com/jq\'," >> lib/binary_installer.dart',
          r'bot/helpers-jq1.8.3-mailsend\n'),
      ('code in the app file it may touch', 'helpers', 'echo "void main() {}" >> lib/binary_installer.dart', r'bot/helpers-jq1.8.3-mailsend\n'),
      ('a package from a git address', 'packages', 'echo "    source: git" >> pubspec.lock', r'bot/weekly-packages\n'),
      ('a package from another server', 'packages', 'echo "      url: \\"https://example.com\\"" >> pubspec.lock', r'bot/weekly-packages\n'),
      ('an iPhone package from elsewhere', 'packages', 'echo "      \\"location\\" : \\"https://example.com/x.git\\"," >> $_pins',
          r'bot/weekly-packages\n'),
      ('an iPhone commit that is not one', 'packages', 'echo "        \\"revision\\" : \\"abc123\\"," >> $_pins', r'bot/weekly-packages\n'),
      ('an iPhone package pin from another kind of update', 'flutter', 'echo "        \\"version\\" : \\"1.0.0\\"" >> $_pins', r'bot/flutter-3.51.0\n'),
      ('a new dependency in pubspec.yaml', 'flutter', 'echo "  evil: ^1.0.0" >> pubspec.yaml', r'bot/flutter-3.51.0\n'),
      // A line that reads like a diff's file header once git puts its own plus or minus in front of it.
      ('a line disguised as a diff header', 'helpers', 'echo "++ i; evil();" >> lib/binary_installer.dart', r'bot/helpers-jq1.8.3-mailsend\n'),
      ('code in the tool CI runs', 'android-tools', 'echo "void main() {}" >> tool/android_tools.dart', r'bot/android-tools-9.9.9-9.9.9-2.4.29\n'),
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
