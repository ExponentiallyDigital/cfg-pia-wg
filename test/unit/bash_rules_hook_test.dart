// test/unit/bash_rules_hook_test.dart - the hooks that make CLAUDE.md's working rules impossible to skip (ID-691).
//
// scripts/check-bash-rules.sh is what three Claude Code hooks run: `pre` before a Bash command, `post` after one,
// and `prompt` with each request. Andrew's review of 2026-11-23 found rules that were in files and still broken:
// code in bash heredocs, a push to CI before the full tests had run, a release commit without its play block.
// These run the script in a throwaway git repository, as the hooks do, and each denial is also run with the
// protection taken out, so the test can tell.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/check-bash-rules.sh';
const String kDeny = '"permissionDecision":"deny"';
const String kHeader = '2026-11-23 v0.8.221 build 591 - the guides are simpler';
const String kSubject = 'v0.8.221 build 591 - the guides are simpler';

bool _toolsPresent() {
  try {
    return Process.runSync('git', ['--version']).exitCode == 0 &&
        Process.runSync('jq', ['--version']).exitCode == 0 &&
        Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

String _changelog({String header = kHeader, bool play = true}) => '# CHANGELOG.md\n\n## 1. Implemented\n\n$header\n\n'
    '${play ? '```play\n• A thing.\n• Full changelog https://example.invalid\n```\n\n' : ''}- ID-1 DOC: x.\n\n'
    '2026-11-22 v0.8.220 build 590 - the older one\n\n```play\n• Old.\n```\n';

/// A repository with one commit and its CHANGELOG.md, the full tests recorded as passed afterwards.
Directory _repo({String? changelog}) {
  final dir = Directory(Directory.systemTemp.createTempSync('bash_rules_').resolveSymbolicLinksSync());
  void write(String path, String text) {
    final f = File('${dir.path}/$path')..createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  write('CHANGELOG.md', changelog ?? _changelog());
  write('lib/a.dart', '// a\n');
  for (final args in [
    ['init', '-q'],
    ['config', 'user.email', 'test@example.com'],
    ['config', 'user.name', 'Test'],
    ['add', '-A'],
    ['commit', '-q', '-m', 'first'],
  ]) {
    final r = Process.runSync('git', args, workingDirectory: dir.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }
  return dir;
}

/// The script's stdout for [mode] in [repo] with [stdin] on its standard input.
String _run(Directory repo, String mode, {String stdin = '{}'}) {
  final script = File(kScript).absolute.path.replaceAll(r'\', '/');
  final input = File('${repo.parent.path}/${repo.uri.pathSegments.where((s) => s.isNotEmpty).last}.stdin')..writeAsStringSync(stdin);
  try {
    final inputPath = input.path.replaceAll(r'\', '/');
    final r = Process.runSync('sh', ['-c', 'sh "\$1" "\$2" < "\$3"', 'x', script, mode, inputPath], workingDirectory: repo.path, stdoutEncoding: utf8);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  } finally {
    input.deleteSync();
  }
}

String _command(String command) => jsonEncode({
      'tool_input': {'command': command}
    });

String _result(String command, String output) => jsonEncode({
      'tool_input': {'command': command},
      'tool_response': {'stdout': output, 'stderr': ''}
    });

String _pre(Directory repo, String command) => _run(repo, 'pre', stdin: _command(command));

/// Runs scripts/full-test.sh in [repo] with a stand-in `flutter`, whose `test` prints [output] and ends with [code],
/// after running the shell line [during] as something done while the tests run.
ProcessResult _fullTest(Directory repo,
    {List<String> args = const [], String output = '00:12 +2600: All tests passed!', int code = 0, String during = ':'}) {
  final bin = Directory.systemTemp.createTempSync('stand_in_flutter_');
  try {
    File('${bin.path}/flutter').writeAsStringSync('#!/bin/sh\n[ "\$1" = test ] || exit 0\n$during\necho \'$output\'\nexit $code\n');
    final script = File('scripts/full-test.sh').absolute.path.replaceAll(r'\', '/');
    final path = bin.path.replaceAll(r'\', '/');
    const run = r'chmod +x "$1/flutter"; d=$(cd "$1" && pwd); s=$2; shift 2; PATH="$d:$PATH" sh "$s" "$@"';
    return Process.runSync('sh', ['-c', run, 'x', path, script, ...args], workingDirectory: repo.path, stdoutEncoding: utf8);
  } finally {
    bin.deleteSync(recursive: true);
  }
}

/// Records the full tests as passed, as a run of scripts/full-test.sh does.
void _recordTestsOnly(Directory repo) {
  final r = _fullTest(repo);
  expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
}

/// Records the whole project's `flutter analyze --fatal-infos` as clean, as the `post` hook does.
void _recordAnalyzePassed(Directory repo) {
  _run(repo, 'post', stdin: _result('flutter analyze --fatal-infos', 'Analyzing cfg-pia-wg...\n\nNo issues found! (ran in 4.8s)'));
}

/// Both, the checks CI runs before a pull request can merge.
void _recordTestsPassed(Directory repo) {
  _recordTestsOnly(repo);
  _recordAnalyzePassed(repo);
}

/// Changes a source file after the tests were recorded, in a later second.
Future<void> _changeAfterTests(Directory repo) async {
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  File('${repo.path}/lib/a.dart').writeAsStringSync('// changed\n', mode: FileMode.append);
}

void main() {
  final skip = _toolsPresent() ? null : 'git, jq and sh are needed';
  late Directory repo;

  setUp(() {
    if (skip == null) repo = _repo();
  });
  tearDown(() {
    if (skip == null) repo.deleteSync(recursive: true);
  });

  group('code in a heredoc', () {
    test('Python and Dart in a heredoc are denied, whichever way they are run', () {
      expect(_pre(repo, "python - <<'EOF'\nprint('x')\nEOF"), contains(kDeny));
      expect(_pre(repo, "python3 <<EOF\nprint(1)\nEOF"), contains(kDeny));
      expect(_pre(repo, "cat > test/unit/x_test.dart <<'EOF'\nvoid main() {}\nEOF"), contains(kDeny));
      expect(_pre(repo, "cat > tool/x.py <<'EOF'\nprint(1)\nEOF"), contains(kDeny));
      expect(_pre(repo, "node <<'JS'\nconsole.log(1)\nJS"), contains(kDeny));
    }, skip: skip);

    test('the denial says to use the Write tool', () {
      expect(_pre(repo, "python - <<'EOF'\nprint(1)\nEOF"), contains('Write tool'));
    }, skip: skip);

    test('a commit message in a heredoc, a shell heredoc and python without a heredoc are allowed', () {
      expect(_pre(repo, "echo hi <<'EOF'\nplain text\nEOF"), isEmpty);
      expect(_pre(repo, "cat > notes.txt <<'EOF'\nplain text\nEOF"), isEmpty);
      expect(_pre(repo, 'python -c "print(1)"'), isEmpty);
      expect(_pre(repo, 'dart run tool/release_notes.dart --tag v1.0.0'), isEmpty);
    }, skip: skip);
  });

  // ID-863: on 2026-12-12 dart format relaid four whole files, about 1,200 lines of layout-only diff in build 610.
  group('the formatter', () {
    test('on a file git already has, or on a folder, it is denied', () {
      for (final cmd in [
        'dart format lib/a.dart',
        'dart format --line-length 130 lib/a.dart',
        'dart format -l 130 "lib/a.dart" && git diff --stat',
        'dart format lib',
        'flutter format .',
      ]) {
        expect(_pre(repo, cmd), allOf(contains(kDeny), contains('ID-863')), reason: cmd);
      }
    }, skip: skip);

    test('on a new file, or as a check that writes nothing, it is allowed', () {
      File('${repo.path}/lib/new.dart').writeAsStringSync('// new\n');
      expect(_pre(repo, 'dart format -l 130 lib/new.dart'), isEmpty);
      expect(_pre(repo, 'dart format --output=none --set-exit-if-changed lib'), isEmpty);
      expect(_pre(repo, 'dart format -o none lib/a.dart'), isEmpty);
      expect(_pre(repo, 'grep -n "dart format" BUILDING.md'), isEmpty);
    }, skip: skip);
  });

  group('the full tests before a commit, a push and a trial build', () {
    test('with none recorded, a commit, a branch push and a trial build are denied', () {
      expect(_pre(repo, 'git commit -m "$kSubject"'), contains(kDeny));
      expect(_pre(repo, 'git push origin dev'), contains(kDeny));
      expect(_pre(repo, 'gh workflow run release.yml --ref dev -f dry_run=true -f tag_name=v0.8.221'), contains(kDeny));
    }, skip: skip);

    test('recorded after the last change, all three are allowed', () {
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), isEmpty);
      expect(_pre(repo, 'git push origin dev'), isEmpty);
      expect(_pre(repo, 'gh workflow run release.yml --ref dev -f dry_run=true -f tag_name=v0.8.221'), isEmpty);
    }, skip: skip);

    test('a file changed after the tests passed makes them stale again', () async {
      _recordTestsPassed(repo);
      await _changeAfterTests(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('full flutter test')));
      expect(_pre(repo, 'git push origin dev'), contains(kDeny));
      expect(_pre(repo, 'gh workflow run release.yml --ref dev'), contains(kDeny));
    }, skip: skip);

    test('a file edited inside a new folder makes them stale too', () async {
      File('${repo.path}/new/folder/b.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('b');
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      File('${repo.path}/new/folder/b.txt').writeAsStringSync('edited');
      expect(_pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('full flutter test')));
    }, skip: skip);

    test('a change under .claude/ does not, since the tests do not read it', () async {
      _recordTestsPassed(repo);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      File('${repo.path}/.claude/notes.md')
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      expect(_pre(repo, 'git push origin dev'), isEmpty);
    }, skip: skip);

    test('a tag push, a deletion and a promote carry no new code, so they are not held', () {
      expect(_pre(repo, 'git push origin v0.8.221'), isEmpty);
      expect(_pre(repo, 'git push origin --delete ci-test'), isEmpty);
      expect(_pre(repo, 'git push origin :refs/tags/v0.8.78'), isEmpty);
      expect(_pre(repo, 'gh workflow run promote.yml --ref main -f build=591'), isEmpty);
    }, skip: skip);

    // ID-1107: a run moved to the background on 2026-12-24 passed and was not counted, and the suite was run again.
    test('a passed run records itself, so it counts with no hook seeing it, as in the background', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      final r = _fullTest(repo, args: ['--coverage']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(marker.existsSync(), isTrue);
      _recordAnalyzePassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), isEmpty);
    }, skip: skip);

    test('a file changed after the run started makes it stale, even though the run then passed', () {
      _recordAnalyzePassed(repo);
      final r = _fullTest(repo, during: 'sleep 2; echo "// edited mid-run" >> lib/a.dart');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      _recordAnalyzePassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('full flutter test')));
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
        final r = _fullTest(repo, args: args);
        expect(r.exitCode, 2, reason: '$args');
        expect(marker.existsSync(), isFalse, reason: '$args');
      }
    }, skip: skip);

    test('a failed run and an unfinished one leave no record, and take away the one before', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      final cases = <String, ProcessResult Function()>{
        'failed': () => _fullTest(repo, output: '00:12 +2598 -2: Some tests failed.', code: 1),
        'an error line beside a passing last line': () => _fullTest(repo, output: '00:01 +1 -1: a test [E]\n00:12 +2600: All tests passed!'),
        'ended without the passing line': () => _fullTest(repo, output: '00:09 +1900: a test'),
        'stopped part way': () => _fullTest(repo, during: r'kill $$'),
      };
      cases.forEach((name, run) {
        _recordTestsOnly(repo);
        expect(marker.existsSync(), isTrue);
        expect(run().exitCode, isNot(0), reason: name);
        expect(marker.existsSync(), isFalse, reason: name);
      });
    }, skip: skip);

    // ID-1123: a Python test failed on CI after every test here had passed.
    test('a failing Python script test leaves no record, and a passing one is recorded', () {
      final marker = File('${repo.path}/.claude/full-test-passed');
      final py = File('${repo.path}/scripts/test_x.py')..createSync(recursive: true);
      String suite(String check) => 'import unittest\n\n\nclass X(unittest.TestCase):\n    def test_x(self):\n        $check\n';

      py.writeAsStringSync(suite('self.fail("planted")'));
      final failed = _fullTest(repo);
      expect(failed.exitCode, isNot(0), reason: '${failed.stdout}');
      expect('${failed.stderr}', contains('Python tests'));
      expect(marker.existsSync(), isFalse);

      py.writeAsStringSync(suite('pass'));
      _recordTestsOnly(repo);
      expect(marker.existsSync(), isTrue);
    }, skip: skip);

    test('the output of a flutter test command records nothing: only the script does', () {
      for (final cmd in ['flutter test', 'flutter test --coverage 2>&1 | tail -5', 'flutter test --name=one']) {
        _run(repo, 'post', stdin: _result(cmd, '01:08 +2606: All tests passed!'));
        expect(File('${repo.path}/.claude/full-test-passed').existsSync(), isFalse, reason: cmd);
      }
    }, skip: skip);
  });

  // ID-1059: on 2026-12-23 the tests passed on a tree with a fix that was never committed, and CI built the tree without it.
  group('a push that leaves a tested change behind', () {
    void change(String path, String text) => File('${repo.path}/$path').writeAsStringSync(text, mode: FileMode.append);

    test('is denied while a tracked file is modified, and names it', () {
      change('lib/a.dart', '// fixed\n');
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git push origin dev'), allOf(contains(kDeny), contains('lib/a.dart'), contains('commit before pushing')));
      expect(_pre(repo, 'git commit -m "throwaway: x" && git push origin dev'), contains(kDeny), reason: 'nothing was added');
      expect(_pre(repo, 'git add -A && git commit -m "throwaway: x" && git push origin dev'), isEmpty);
    }, skip: skip);

    test('is allowed with only the work item files and the version waiting for the next commit', () {
      File('${repo.path}/pubspec.yaml').writeAsStringSync('name: a\nversion: 1.0.0+1\n');
      for (final args in [
        ['add', '-A'],
        ['commit', '-q', '-m', 'second'],
      ]) {
        expect(Process.runSync('git', args, workingDirectory: repo.path).exitCode, 0);
      }
      File('${repo.path}/pubspec.yaml').writeAsStringSync('name: a\nversion: 1.0.0+2\n');
      change('CHANGELOG.md', '\n');
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git push origin dev'), isEmpty);
      change('pubspec.yaml', 'dependencies:\n');
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git push origin dev'), allOf(contains(kDeny), contains('pubspec.yaml')));
    }, skip: skip);
  });

  // ID-1059: scripted edits broke three things on 2026-12-23.
  group('sed rewriting code in place', () {
    test('is denied under lib/ and test/', () {
      for (final cmd in [
        "sed -i 's/a/b/' lib/a.dart",
        'sed -i "s/a/b/" test/unit/x_test.dart',
        "cd x && sed --in-place 's/a/b/' ./lib/a.dart",
        "sed -e 's/a/b/' -i lib/a.dart",
        // The command that broke firmware_notice.dart, and one with a separator in a double-quoted script.
        r"sed -i '77s/\burl)/target)/; 77s/url: url\b/url: target/' lib/widgets/firmware_notice.dart",
        'sed -i "s/a|b/c&d/" "lib/a.dart"',
      ]) {
        expect(_pre(repo, cmd), allOf(contains(kDeny), contains('sed -i')), reason: cmd);
      }
    }, skip: skip);

    test('reading with sed, and editing elsewhere, are allowed', () {
      for (final cmd in ["sed -n 1,20p lib/a.dart", "sed -i 's/a/b/' README.md", "sed 's/a/b/' lib/a.dart > /tmp/x"]) {
        expect(_pre(repo, cmd), isEmpty, reason: cmd);
      }
    }, skip: skip);
  });

  // Build 602's pull request failed on one info in a test that `dart analyze` on the changed files did not show (ID-797).
  group("the whole project's analyze before a commit, a push and a trial build", () {
    test('with the tests recorded and no analyze, all three are denied, and the denial names the command', () {
      _recordTestsOnly(repo);
      for (final cmd in ['git commit -m "$kSubject"', 'git push origin dev', 'gh workflow run release.yml --ref dev -f dry_run=true']) {
        expect(_pre(repo, cmd), allOf(contains(kDeny), contains('flutter analyze --fatal-infos')), reason: cmd);
      }
    }, skip: skip);

    test('a file changed after the analyze ran makes it stale, the tests being fresh', () async {
      _recordAnalyzePassed(repo);
      await _changeAfterTests(repo);
      _recordTestsOnly(repo);
      expect(_pre(repo, 'git push origin dev'), allOf(contains(kDeny), contains('flutter analyze --fatal-infos')));
      _recordAnalyzePassed(repo);
      expect(_pre(repo, 'git add -A && git commit -m "throwaway: x" && git push origin dev'), isEmpty);
    }, skip: skip);

    test('an analyze of some files, without --fatal-infos, or that shows an issue does not count', () {
      final marker = File('${repo.path}/.claude/analyze-passed');
      _run(repo, 'post', stdin: _result('flutter analyze lib/a.dart', 'No issues found!'));
      expect(marker.existsSync(), isFalse, reason: 'a path is not the project');
      _run(repo, 'post', stdin: _result('flutter analyze', 'No issues found!'));
      expect(marker.existsSync(), isFalse, reason: 'CI runs it with --fatal-infos');
      _run(repo, 'post', stdin: _result('flutter analyze --fatal-infos', '1 issue found.'));
      expect(marker.existsSync(), isFalse);
      _run(repo, 'post', stdin: _result('dart analyze --fatal-infos', 'No issues found!'));
      expect(marker.existsSync(), isFalse, reason: 'dart analyze on files is what missed it');
    }, skip: skip);

    test('a clean run too large to hand over whole is read from the file it was saved to (ID-1035)', () {
      // As the harness gives it: the first part of the output in stdout, and the whole of it in a file.
      final marker = File('${repo.path}/.claude/analyze-passed');
      final saved = File('${repo.parent.path}/${repo.uri.pathSegments.where((s) => s.isNotEmpty).last}.saved');
      addTearDown(() {
        if (saved.existsSync()) saved.deleteSync();
      });
      String response(String end, String path) {
        saved.writeAsStringSync('Analyzing cfg-pia-wg...\n${'   info - a line\n' * 3000}$end\n');
        return jsonEncode({
          'tool_input': {'command': 'flutter analyze --fatal-infos'},
          'tool_response': {'stdout': 'Analyzing cfg-pia-wg...', 'stderr': '', 'persistedOutputPath': path},
        });
      }

      _run(repo, 'post', stdin: response('3000 issues found.', saved.path));
      expect(marker.existsSync(), isFalse, reason: 'an issue beyond the preview is an issue');
      _run(repo, 'post', stdin: response('No issues found! (ran in 4.8s)', '${saved.path}.gone'));
      expect(marker.existsSync(), isFalse, reason: 'a file that is not there proves nothing');
      _run(repo, 'post', stdin: response('No issues found! (ran in 4.8s)', saved.path));
      expect(marker.existsSync(), isTrue);
    }, skip: skip);

    test('a clean run is recorded, with or without other flags and redirection', () {
      for (final cmd in [
        'flutter analyze --fatal-infos',
        'flutter analyze --fatal-infos --no-pub',
        'flutter analyze --fatal-infos > out.txt 2>&1; tail -2 out.txt',
        'flutter analyze --fatal-infos 2>&1 | tail -2',
      ]) {
        final marker = File('${repo.path}/.claude/analyze-passed');
        if (marker.existsSync()) marker.deleteSync();
        _run(repo, 'post', stdin: _result(cmd, 'No issues found! (ran in 2.1s)'));
        expect(marker.existsSync(), isTrue, reason: cmd);
      }
    }, skip: skip);
  });

  group('the commit: CHANGE-PROCESS.md section 8, steps 1 and 2', () {
    test('a header that still says in progress is denied', () {
      repo.deleteSync(recursive: true);
      repo = _repo(changelog: _changelog(header: '2026-11-23 v0.8.222 build 592 - in progress'));
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git commit -m "v0.8.222 build 592 - in progress"'), allOf(contains(kDeny), contains('in progress')));
    }, skip: skip);

    test('a block with no play fence is denied', () {
      repo.deleteSync(recursive: true);
      repo = _repo(changelog: _changelog(play: false));
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('play')));
    }, skip: skip);

    test('a play fence belonging to the older block does not count for the top one', () {
      repo.deleteSync(recursive: true);
      repo = _repo(changelog: _changelog(play: false));
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), contains(kDeny), reason: 'the older block has a fence, the top has none');
    }, skip: skip);

    test('a subject that differs from the header is denied, and the denial gives the right one', () {
      _recordTestsPassed(repo);
      final out = _pre(repo, 'git commit -m "v0.8.221 build 591 - something else"');
      expect(out, contains(kDeny));
      expect(out, contains(kSubject));
    }, skip: skip);

    test('the subject is read from a heredoc message too', () {
      _recordTestsPassed(repo);
      expect(_pre(repo, "git commit -m \"\$(cat <<'EOF'\nv0.8.221 build 591 - not the header\nEOF\n)\""), contains(kDeny));
      expect(_pre(repo, "git commit -m \"\$(cat <<'EOF'\n$kSubject\nEOF\n)\""), isEmpty);
    }, skip: skip);

    test('a commit with the right header, play fence and subject, after the tests, is allowed', () {
      _recordTestsPassed(repo);
      expect(_pre(repo, 'git commit -m "$kSubject"'), isEmpty);
    }, skip: skip);

    test('a throwaway commit for a CI run is not held to the release steps', () {
      repo.deleteSync(recursive: true);
      repo = _repo(changelog: _changelog(header: '2026-11-23 v0.8.222 build 592 - in progress', play: false));
      expect(_pre(repo, 'git commit -q -m "throwaway: ID-630 pipeline test, not for merging"'), isEmpty);
    }, skip: skip);
  });

  // ID-1106: build 627 was committed with an iPhone change and no Simulator run.
  group('the iPhone tests before a commit that changes ios/', () {
    void write(String path, String text) => (File('${repo.path}/$path')..createSync(recursive: true)).writeAsStringSync(text);

    /// Runs scripts/ios-tests.sh in [repo] with a stand-in `ssh`, whose run on the Mac prints [mac].
    ProcessResult iosTests({List<String> args = const [], String mac = 'IOS-TESTS-PASSED 4 tests', int code = 0}) {
      final bin = Directory.systemTemp.createTempSync('stand_in_ssh_');
      try {
        File('${bin.path}/ssh').writeAsStringSync(
            '#!/bin/sh\ncase "\$2" in *ios-tests-mac.sh*) printf \'%b\\n\' \'$mac\'; exit $code ;; esac\ncat > /dev/null\n');
        final script = File('scripts/ios-tests.sh').absolute.path.replaceAll(r'\', '/');
        const run = r'chmod +x "$1/ssh"; d=$(cd "$1" && pwd); s=$2; shift 2; PATH="$d:$PATH" sh "$s" "$@"';
        return Process.runSync('sh', ['-c', run, 'x', bin.path.replaceAll(r'\', '/'), script, ...args],
            workingDirectory: repo.path, stdoutEncoding: utf8);
      } finally {
        bin.deleteSync(recursive: true);
      }
    }

    String commit() {
      _recordTestsPassed(repo);
      return _pre(repo, 'git commit -m "$kSubject"');
    }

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

  // ID-1252: on 26 and 27 December 2026 Andrew saw a failed step and a stuck one before Claude did.
  group('a release watcher is run where its lines are read', () {
    String pre(String command, {bool background = false}) => _run(repo, 'pre',
        stdin: jsonEncode({
          'tool_input': {'command': command, 'run_in_background': background}
        }));

    test('in the background or into a file it is refused, and pointed at the Monitor tool', () {
      for (final script in ['sh scripts/watch-pr.sh 123', 'sh scripts/drive-release.sh 633 auto tag']) {
        expect(pre(script, background: true), allOf(contains(kDeny), contains('Monitor')), reason: script);
        for (final cmd in ['$script > a.log 2>&1', '$script >> a.log', '$script &', 'nohup $script', 'cd x && $script 2>&1 > /dev/null; echo done']) {
          expect(pre(cmd), allOf(contains(kDeny), contains('ID-1252')), reason: cmd);
        }
      }
    }, skip: skip);

    test('in the foreground, and any command that only names it, is let through', () {
      for (final cmd in [
        'sh scripts/watch-pr.sh 123',
        'sh scripts/watch-pr.sh 123 2>&1',
        'sh scripts/drive-release.sh 633 auto tag && echo done',
        'grep -n STOP scripts/watch-pr.sh > a.txt',
        'cat scripts/drive-release.sh',
      ]) {
        expect(pre(cmd), isEmpty, reason: cmd);
      }
      expect(pre('sleep 1; echo ok', background: true), isEmpty);
    }, skip: skip);
  });

  group('the rules no machine can see', () {
    test('each request carries them: restate, root cause first, look before asking, follow the rules', () {
      final out = _run(repo, 'prompt');
      // ID-843: guesses stated as readings, twice on 2026-12-11 hours after ID-822 wrote the rule against them.
      for (final phrase in [
        'restate the outcome',
        'root cause first',
        'before asking',
        'Follow every documented rule',
        'finish all the work',
        'quotes the line it rests on',
        // ID-856: "nothing needed" was said on 2026-12-12 while a step waited on Andrew's login.
        'name who must act',
        // ID-1100: Merlin emails were spoken of as his on 2026-12-23, with the rule already in CONTEXT.md.
        'The test router runs stock',
        // ID-1101 and ID-1102: held only by private memory notes until build 628.
        'English only',
        'without evidence',
        'what it is, why, and that what he relies on still works',
      ]) {
        expect(out, contains(phrase), reason: phrase);
      }
    }, skip: skip);
  });

  // ID-855: on 2026-12-12 the router was sent `sh` (its memory tool), `diff` and curl to an address, each found once
  // before and kept only in Claude's memory.
  group('commands for the router', () {
    const ssh = "ssh -i ~/.ssh/k -o BatchMode=yes root@router.test /bin/sh";
    String viaWsl(String body) => "wsl.exe -e sh -c '$ssh' <<'EOF'\n$body\nEOF";

    test('a tool BusyBox lacks is denied, and the denial names what to use', () {
      for (final tool in ['seq', 'tee', 'uniq', 'logread', 'timeout', 'diff']) {
        final out = _pre(repo, viaWsl('echo x | $tool /tmp/a'));
        expect(out, contains(kDeny), reason: tool);
        expect(out, contains('no $tool'), reason: tool);
      }
    }, skip: skip);

    test('sh is denied for /bin/sh, command -v and curl to an address are denied', () {
      expect(_pre(repo, viaWsl('sh /tmp/x.sh')), allOf(contains(kDeny), contains('/bin/sh')));
      expect(_pre(repo, viaWsl('command -v jq')), contains(kDeny));
      expect(_pre(repo, viaWsl('curl -s https://1.1.1.1/cdn-cgi/trace')), allOf(contains(kDeny), contains('--resolve')));
    }, skip: skip);

    test('the R helper is checked too', () {
      expect(_pre(repo, "source lib.sh\necho 'diff /tmp/a /tmp/b' | R"), contains(kDeny));
      expect(_pre(repo, "R <<'EOF'\nseq 1 3\nEOF"), contains(kDeny));
    }, skip: skip);

    // ID-1216: a command built by hand is denied even when the router could run it, and sent to the script instead.
    test('what the router has is not called missing, and is sent to the router script', () {
      for (final body in [
        'cmp /tmp/a /tmp/b && /bin/sh /tmp/x.sh; i=0; while [ \$i -lt 3 ]; do i=\$((i+1)); done',
        'curl -s --resolve www.example.com:443:1.2.3.4 https://www.example.com/',
      ]) {
        final out = _pre(repo, viaWsl(body));
        expect(out, allOf(contains(kDeny), contains('ID-1216'), contains('scripts/router.sh')), reason: body);
        expect(out, isNot(contains('ID-855')), reason: body);
      }
    }, skip: skip);

    test('any ssh to the login the router script reads is denied, and nothing else is', () {
      expect(_pre(repo, 'ssh someone@router.test uptime'), isEmpty, reason: 'control: the login is not known yet');
      File('${repo.path}/.claude/testing/router-login')
        ..createSync(recursive: true)
        ..writeAsStringSync('ROUTER_LOGIN=someone@router.test\n');
      expect(_pre(repo, 'ssh someone@router.test uptime'), contains('ID-1216'));
      expect(_pre(repo, "wsl.exe -e sh -c 'ssh -i k other@router.test uptime'"), contains('ID-1216'));
      expect(_pre(repo, 'sh scripts/router.sh run /tmp/x.sh'), isEmpty);
      expect(_pre(repo, "ROUTER_SSH='ssh someone@router.test' sh scripts/check-reboot.sh"), isEmpty, reason: 'the project check takes the way in');
      expect(_pre(repo, 'ping router.test'), isEmpty);
      expect(_pre(repo, 'ssh macbook uptime'), isEmpty);
    }, skip: skip);

    test('other ssh hosts and local commands are allowed', () {
      expect(_pre(repo, 'ssh macbook "diff a b; sh x.sh"'), isEmpty, reason: 'not the router');
      expect(_pre(repo, 'diff a b; timeout 5 ls'), isEmpty, reason: 'local');
    }, skip: skip);
  });

  // ID-1210: on 2026-12-26 watchers of Claude's own missed a failed step that scripts/watch-pr.sh acts on.
  group('watching a run', () {
    test('gh run watch and gh pr checks --watch are denied, and the script is named', () {
      for (final c in ['gh run watch 123', 'cd x && gh run watch', 'GH_TOKEN= gh pr checks 122 --watch', 'gh pr checks 122 --interval 30 --watch | tail']) {
        expect(_pre(repo, c), allOf(contains(kDeny), contains('scripts/watch-pr.sh')), reason: c);
      }
    }, skip: skip);

    test('a single look, the script, and the words in a search are allowed', () {
      for (final c in ['gh pr checks 122', 'gh run view 123 --json status', 'sh scripts/watch-pr.sh 122', 'grep -rn "gh run watch" scripts']) {
        expect(_pre(repo, c), isEmpty, reason: c);
      }
    }, skip: skip);
  });

  // ID-1249: GitHub starts such a run and then refuses each job, as on 2026-12-22 and 2026-12-26.
  group('a store workflow from a branch without the store keys', () {
    test('is denied, naming the branch', () {
      for (final c in [
        'gh workflow run promote.yml --ref try/build-632 -f build=632',
        'ls; gh workflow run play_listing.yml -f check_only=true --ref=try/spanish',
        'env -u GH_TOKEN gh workflow run app_store_listing.yml -r "try/x"',
      ]) {
        expect(_pre(repo, c), allOf(contains(kDeny), contains('ID-1249'), contains('try/')), reason: c);
      }
    }, skip: skip);

    test('from main, dev or a tag, or of another workflow, it is allowed', () {
      for (final c in [
        'gh workflow run promote.yml -f build=632',
        'gh workflow run play_listing.yml --ref main',
        'gh workflow run app_store_listing.yml --ref dev',
        'gh workflow run promote.yml --ref v0.8.263',
        'gh workflow run quality_and_security.yml --ref try/mac',
        'gh workflow run quality_and_security.yml --ref try/mac; gh workflow run promote.yml --ref main',
      ]) {
        expect(_pre(repo, c), isNot(contains('ID-1249')), reason: c);
      }
    }, skip: skip);
  });

  // ID-1218: seen twice on 2026-12-25. Git Bash turns /c/Users into C:/Users for a program's arguments, except with
  // MSYS_NO_PATHCONV set, and never inside code.
  group('a Git Bash path given to Python', () {
    test('is denied where nothing converts it', () {
      for (final c in [
        'MSYS_NO_PATHCONV=1 python /c/Users/a/x.py',
        'export MSYS_NO_PATHCONV=1; ls; python3 x.py --in=/c/Users/a',
        'python -c "print(open(\'/c/Users/a/x\').read())"',
      ]) {
        expect(_pre(repo, c), allOf(contains(kDeny), contains('ID-1218')), reason: c);
      }
    }, skip: skip);

    test('is allowed where Git Bash converts it, and a drive path always is', () {
      for (final c in [
        'python /c/Users/a/x.py',
        'MSYS_NO_PATHCONV=1 python C:/Users/a/x.py',
        'MSYS_NO_PATHCONV=1 wsl.exe -e ls /c/x; python x.py',
        'python -c "print(1)"',
      ]) {
        expect(_pre(repo, c), isEmpty, reason: c);
      }
    }, skip: skip);
  });

  test('the hooks are wired in .claude/settings.json', () {
    final settings = File('.claude/settings.json').readAsStringSync();
    for (final mode in ['pre', 'post', 'prompt']) {
      expect(settings, contains('check-bash-rules.sh\\" $mode'), reason: mode);
    }
    expect(settings, contains('"PreToolUse"'));
    expect(settings, contains('"UserPromptSubmit"'));
  });

  test('the marker the hook writes is not committed', () {
    expect(File('.gitignore').readAsStringSync(), contains('.claude/full-test-passed'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/analyze-passed'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/full-test-started.*'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/full-test.log'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/ios-tests-passed'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/ios-simulator-passed'));
  });
}
