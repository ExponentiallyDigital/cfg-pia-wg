// test/unit/bash_rules_iphone_test.dart - the iPhone tests before a commit that changes ios/ or the packages (ID-1106).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bash_rules_harness.dart';
import '../posix_shell.dart';

void main() {
  final skip = scriptToolsPresent(const ['git', 'jq']) ? null : 'git, jq and sh are needed';
  late Directory repo;

  setUp(() {
    if (skip == null) repo = hookRepo();
  });
  tearDown(() {
    if (skip == null) repo.deleteSync(recursive: true);
  });

  // ID-1106: build 627 was committed with an iPhone change and no Simulator run.
  group('the iPhone tests before a commit that changes ios/', () {
    void write(String path, String text) => (File('${repo.path}/$path')..createSync(recursive: true)).writeAsStringSync(text);

    /// Runs scripts/ios-tests.sh in [repo] with a stand-in `ssh`, whose run on the Mac prints [mac].
    ProcessResult iosTests({List<String> args = const [], String mac = 'IOS-TESTS-PASSED 4 tests', int code = 0, Map<String, String> standIns = const {}}) {
      final ssh = 'case "\$2" in *ios-tests-mac.sh*) printf \'%b\\n\' \'$mac\'; exit $code ;; esac\ncat > /dev/null';
      final script = scriptPath(File('scripts/ios-tests.sh').absolute.path);
      return withStandIns({'ssh': ssh, ...standIns}, (before) => runScript(['-c', '${before}sh "\$@"', 'x', script, ...args], workingDirectory: repo.path));
    }

    String commit({Map<String, String> standIns = const {}}) {
      recordTestsPassed(repo);
      return pre(repo, 'git commit -m "$kSubject"', standIns: standIns);
    }

    // ID-1288: with Windows' `sort` found first no file was listed, so every digest was the same one and always fitted.
    // Each stand-in fails at one step; the real git is found again behind it.
    const broken = {
      'a sort that fails': {'sort': 'cat > /dev/null; exit 1'},
      'a sort that says nothing': {'sort': 'cat > /dev/null'},
      'a git that cannot make a digest': {'git': r'PATH="${PATH#*:}"; [ "$1" = hash-object ] && exit 1; exec git "$@"'},
      'a git that cannot list the files': {'git': r'PATH="${PATH#*:}"; [ "$1" = ls-files ] && exit 1; exec git "$@"'},
    };
    for (final MapEntry(key: what, value: standIns) in broken.entries) {
      test('with $what the commit is refused, and the iPhone run records nothing', () {
        write('ios/Runner/a.swift', '// a\n');
        expect(iosTests().exitCode, 0);
        expect(commit(), isEmpty, reason: 'control: recorded, with the real tools');
        expect(commit(standIns: standIns), allOf(contains(kDeny), contains('ID-1288')));
        final record = File('${repo.path}/.claude/ios-tests-passed');
        final kept = record.readAsStringSync();
        final r = iosTests(standIns: standIns);
        expect(r.exitCode, isNot(0));
        expect('${r.stderr}', contains('Nothing was run'));
        expect(record.readAsStringSync(), kept, reason: 'the record there was is left alone');
      }, skip: skip);
    }

    test('a git that cannot say what changed counts as a change', () {
      write('ios/Runner/a.swift', '// a\n');
      final standIns = {'git': r'PATH="${PATH#*:}"; case "$*" in "status --porcelain -- ios"*) exit 1 ;; esac; exec git "$@"'};
      expect(commit(standIns: standIns), allOf(contains(kDeny), contains('ios-tests.sh')));
    }, skip: skip);

    test('with no record the commit is refused, and allowed once the tests are recorded for those files', () {
      write('ios/Runner/a.swift', '// a\n');
      expect(commit(), allOf(contains(kDeny), contains('ios-tests.sh')));
      final r = iosTests();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(commit(), isEmpty);
      write('ios/Runner/a.swift', '// changed\n');
      expect(commit(), allOf(contains(kDeny), contains('ios-tests.sh')), reason: 'the record is of the files as they were');
    }, skip: skip);

    test('a failed run records nothing', () {
      write('ios/Runner/a.swift', '// a\n');
      expect(iosTests(mac: 'FAILED: xcodebuild test', code: 1).exitCode, isNot(0));
      expect(iosTests(mac: 'ended with nothing said').exitCode, isNot(0));
      expect(commit(), contains(kDeny));
    }, skip: skip);

    test('a screen or widget change in it needs a Simulator run as well', () {
      write('ios/Runner/a.swift', '// a\n');
      write('lib/screens/a.dart', '// a\n');
      expect(iosTests().exitCode, 0);
      expect(commit(), allOf(contains(kDeny), contains('--simulator')));
      expect(iosTests(args: ['--simulator']).exitCode, isNot(0), reason: 'the Mac never said the Simulator run passed');
      expect(commit(), contains(kDeny));
      final r = iosTests(args: ['--simulator'], mac: r'IOS-SIMULATOR-PASSED x\nIOS-TESTS-PASSED 4 tests');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(commit(), isEmpty);
      write('lib/screens/a.dart', '// changed\n');
      expect(commit(), contains(kDeny));
    }, skip: skip);

    test('a commit that leaves ios/ alone needs neither', () {
      write('lib/screens/a.dart', '// a\n');
      expect(commit(), isEmpty);
    }, skip: skip);

    // ID-1251: GitHub's simulator check built the app for these, and it was removed.
    test('a package or Flutter update needs the iPhone tests, and a new version number does not', () {
      write('pubspec.yaml', 'name: a\nversion: 0.0.1+1\nenvironment:\n  flutter: 3.0.0\n');
      write('pubspec.lock', 'a: 1\n');
      expect(commit(), allOf(contains(kDeny), contains('ios-tests.sh')), reason: 'a new lockfile');
      expect(iosTests().exitCode, 0);
      expect(commit(), isEmpty);
      write('pubspec.yaml', 'name: a\nversion: 0.0.2+2\nenvironment:\n  flutter: 3.0.0\n');
      expect(commit(), isEmpty, reason: 'the version line alone');
      write('pubspec.yaml', 'name: a\nversion: 0.0.2+2\nenvironment:\n  flutter: 3.0.1\n');
      expect(commit(), contains(kDeny), reason: 'a Flutter update');
      expect(iosTests().exitCode, 0);
      write('pubspec.lock', 'a: 2\n');
      expect(commit(), contains(kDeny), reason: 'a package update');
    }, skip: skip);

    test("an update merged on GitHub and pulled is caught, though this commit doesn't change it", () {
      write('pubspec.lock', 'a: 1\n');
      expect(iosTests().exitCode, 0);
      write('pubspec.lock', 'a: 2\n');
      for (final args in [
        ['add', '-A'],
        ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid', 'commit', '-qm', 'a bot'],
        ['update-ref', 'refs/remotes/origin/dev', 'HEAD'],
      ]) {
        expect(Process.runSync('git', args, workingDirectory: repo.path).exitCode, 0, reason: '$args');
      }
      write('lib/a.dart', '// this commit\n');
      expect(commit(), allOf(contains(kDeny), contains('ios-tests.sh')));
    }, skip: skip);
  });
}
