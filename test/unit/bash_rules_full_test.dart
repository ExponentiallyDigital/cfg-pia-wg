// test/unit/bash_rules_full_test.dart - the full tests before a commit, a push and a trial build (ID-691, ID-1107).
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

  group('the full tests before a commit, a push and a trial build', () {
    test('with none recorded, a commit, a branch push and a trial build are denied', () {
      expect(pre(repo, 'git commit -m "$kSubject"'), contains(kDeny));
      expect(pre(repo, 'git push origin dev'), contains(kDeny));
      expect(pre(repo, 'gh workflow run release.yml --ref dev -f dry_run=true -f tag_name=v0.8.221'), contains(kDeny));
    }, skip: skip);

    test('recorded after the last change, all three are allowed', () {
      recordTestsPassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), isEmpty);
      expect(pre(repo, 'git push origin dev'), isEmpty);
      expect(pre(repo, 'gh workflow run release.yml --ref dev -f dry_run=true -f tag_name=v0.8.221'), isEmpty);
    }, skip: skip);

    test('a file changed after the tests passed makes them stale again', () async {
      recordTestsPassed(repo);
      await changeAfterTests(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('full flutter test')));
      expect(pre(repo, 'git push origin dev'), contains(kDeny));
      expect(pre(repo, 'gh workflow run release.yml --ref dev'), contains(kDeny));
    }, skip: skip);

    test('a file edited inside a new folder makes them stale too', () async {
      File('${repo.path}/new/folder/b.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('b');
      recordTestsPassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      File('${repo.path}/new/folder/b.txt').writeAsStringSync('edited');
      expect(pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('full flutter test')));
    }, skip: skip);

    test('a change under .claude/ does not, since the tests do not read it', () async {
      recordTestsPassed(repo);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      File('${repo.path}/.claude/notes.md')
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      expect(pre(repo, 'git push origin dev'), isEmpty);
    }, skip: skip);

    test('a tag push, a deletion and a promote carry no new code, so they are not held', () {
      expect(pre(repo, 'git push origin v0.8.221'), isEmpty);
      expect(pre(repo, 'git push origin --delete ci-test'), isEmpty);
      expect(pre(repo, 'git push origin :refs/tags/v0.8.78'), isEmpty);
      expect(pre(repo, 'gh workflow run promote.yml --ref main -f build=591'), isEmpty);
    }, skip: skip);

    // ID-1107: a run moved to the background on 2026-12-24 passed and was not counted, and the suite was run again.
    test('a passed run records itself, so it counts with no hook seeing it, as in the background', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      final r = fullTest(repo, args: ['--coverage']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(marker.existsSync(), isTrue);
      recordAnalyzePassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), isEmpty);
    }, skip: skip);

    test('a file changed after the run started makes it stale, even though the run then passed', () {
      recordAnalyzePassed(repo);
      final r = fullTest(repo, during: 'sleep 2; echo "// edited mid-run" >> lib/a.dart');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      recordAnalyzePassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('full flutter test')));
    }, skip: skip);

    test('a run of only some tests is refused, and leaves no record', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      for (final args in [
        ['test/unit/a_test.dart'],
        ['--name=one'],
        ['--plain-name', 'one'],
        ['--tags=slow'],
        ['--coverage', 'test/unit'],
      ]) {
        final r = fullTest(repo, args: args);
        expect(r.exitCode, 2, reason: '$args');
        expect(marker.existsSync(), isFalse, reason: '$args');
      }
    }, skip: skip);

    test('a failed run and an unfinished one leave no record, and take away the one before', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      final cases = <String, ProcessResult Function()>{
        'failed': () => fullTest(repo, output: '00:12 +2598 -2: Some tests failed.', code: 1),
        'an error line beside a passing last line': () => fullTest(repo, output: '00:01 +1 -1: a test [E]\n00:12 +2600: All tests passed!'),
        'ended without the passing line': () => fullTest(repo, output: '00:09 +1900: a test'),
        'stopped part way': () => fullTest(repo, during: r'kill $$'),
      };
      cases.forEach((name, run) {
        recordTestsOnly(repo);
        expect(marker.existsSync(), isTrue);
        expect(run().exitCode, isNot(0), reason: name);
        expect(marker.existsSync(), isFalse, reason: name);
      });
    }, skip: skip);

    // ID-1123: a Python test failed on CI after every test here had passed.
    test('a failing Python script test leaves no record, and a passing one is recorded', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      final py = File('${repo.path}/scripts/tests/test_x.py')..createSync(recursive: true);
      File('${repo.path}/scripts/tests/__init__.py').createSync();
      String suite(String check) => 'import unittest\n\n\nclass X(unittest.TestCase):\n    def test_x(self):\n        $check\n';

      py.writeAsStringSync(suite('self.fail("planted")'));
      final failed = fullTest(repo);
      expect(failed.exitCode, isNot(0), reason: '${failed.stdout}');
      expect('${failed.stderr}', contains('Python tests'));
      expect(marker.existsSync(), isFalse);

      py.writeAsStringSync(suite('pass'));
      recordTestsOnly(repo);
      expect(marker.existsSync(), isTrue);
    }, skip: skip);

    test('the output of a flutter test command records nothing: only the script does', () {
      for (final cmd in ['flutter test', 'flutter test --coverage 2>&1 | tail -5', 'flutter test --name=one']) {
        runHook(repo, 'post', stdin: hookResult(cmd, '01:08 +2606: All tests passed!'));
        expect(File('${repo.path}/.claude/full-test-passed').existsSync(), isFalse, reason: cmd);
      }
    }, skip: skip);
  });
}
