// test/unit/bash_rules_checks_test.dart - what else a commit and a push are held to: the analysis, what is left behind, and
// the steps of CHANGE-PROCESS.md section 8 (ID-691, ID-1059).
import 'dart:convert';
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

  // ID-1059: on 2026-12-23 the tests passed on a tree with a fix that was never committed, and CI built the tree without it.
  group('a push that leaves a tested change behind', () {
    void change(String path, String text) => File('${repo.path}/$path').writeAsStringSync(text, mode: FileMode.append);

    test('is denied while a tracked file is modified, and names it', () {
      change('lib/a.dart', '// fixed\n');
      recordTestsPassed(repo);
      expect(pre(repo, 'git push origin dev'), allOf(contains(kDeny), contains('lib/a.dart'), contains('commit before pushing')));
      expect(pre(repo, 'git commit -m "throwaway: x" && git push origin dev'), contains(kDeny), reason: 'nothing was added');
      expect(pre(repo, 'git add -A && git commit -m "throwaway: x" && git push origin dev'), isEmpty);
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
      recordTestsPassed(repo);
      expect(pre(repo, 'git push origin dev'), isEmpty);
      change('pubspec.yaml', 'dependencies:\n');
      recordTestsPassed(repo);
      expect(pre(repo, 'git push origin dev'), allOf(contains(kDeny), contains('pubspec.yaml')));
    }, skip: skip);
  });

  // ID-1344: the warning about the App Store promotion was printed before build 636's commit, and overlooked.
  group('a GitHub job that has begun to fail', () {
    const commit = 'git commit -m "$kSubject"';

    /// 30 attempts that passed, and then 5 failures in 10, the first of them on day 36.
    void outcomes({bool failing = true}) => File('${repo.path}/scripts/ci-data/ci-job-outcomes.csv')
      ..createSync(recursive: true)
      ..writeAsStringSync([
        'run_id,attempt,started_utc,workflow,job,machine,outcome\n',
        for (var i = 0; i < 40; i++)
          '$i,1,${DateTime.utc(2026, 11, 1 + i, 1).toIso8601String().substring(0, 19)}Z,Promote release,Promote on the App Store,ubuntu-latest,${failing && i >= 35 ? 'failed' : 'passed'}\n'
      ].join());

    void logged(String when, String what) => File('${repo.path}/.claude/testing/failures.log')
      ..createSync(recursive: true)
      ..writeAsStringSync('$when | by hand | $what\n', mode: FileMode.append);

    test('stops the commit until its cause is written down after it began', () {
      outcomes();
      recordTestsPassed(repo);
      final denied = allOf(contains(kDeny), contains('ID-1344'), contains('Promote on the App Store (Promote release): 5 of its last 10'));
      expect(pre(repo, commit), denied);
      logged('2026-11-20T00:00:00Z', 'FAILING MORE: Promote on the App Store (Promote release) -> an older cause');
      expect(pre(repo, commit), denied, reason: 'written before these failures');
      logged('2026-12-30T00:00:00Z', 'FAILING MORE: Promote on the App Store (Promote release) -> ');
      logged('2026-12-30T00:00:00Z', 'FAILING MORE: Another job (Promote release) -> something else');
      expect(pre(repo, commit), denied, reason: 'no cause, and another job');
      logged('2026-12-30T00:00:00Z', 'FAILING MORE: Promote on the App Store (Promote release) -> one picture was stuck at Apple');
      expect(pre(repo, commit), isEmpty);
    }, skip: skip);

    test('one that passes, and a throwaway commit, are let through', () {
      outcomes(failing: false);
      recordTestsPassed(repo);
      expect(pre(repo, commit), isEmpty);
      outcomes();
      expect(pre(repo, 'git commit -m "throwaway: x"'), isEmpty);
    }, skip: skip);

    test('is not taken for none when the check itself fails', () {
      outcomes();
      recordTestsPassed(repo);
      const broken = {'python3': 'exit 1', 'python': 'exit 1'};
      expect(pre(repo, commit, standIns: broken), allOf(contains(kDeny), contains("can't be worked out")));
    }, skip: skip);
  });

  // Build 602's pull request failed on one info in a test that `dart analyze` on the changed files did not show (ID-797).
  group("the whole project's analyze before a commit, a push and a trial build", () {
    test('with the tests recorded and no analyze, all three are denied, and the denial names the command', () {
      recordTestsOnly(repo);
      for (final cmd in ['git commit -m "$kSubject"', 'git push origin dev', 'gh workflow run release.yml --ref dev -f dry_run=true']) {
        expect(pre(repo, cmd), allOf(contains(kDeny), contains('flutter analyze --fatal-infos')), reason: cmd);
      }
    }, skip: skip);

    test('a file changed after the analyze ran makes it stale, the tests being fresh', () async {
      recordAnalyzePassed(repo);
      await changeAfterTests(repo);
      recordTestsOnly(repo);
      expect(pre(repo, 'git push origin dev'), allOf(contains(kDeny), contains('flutter analyze --fatal-infos')));
      recordAnalyzePassed(repo);
      expect(pre(repo, 'git add -A && git commit -m "throwaway: x" && git push origin dev'), isEmpty);
    }, skip: skip);

    test('an analyze of some files, without --fatal-infos, or that shows an issue does not count', () {
      final marker = File('${repo.path}/.claude/analyze-passed');
      runHook(repo, 'post', stdin: hookResult('flutter analyze lib/a.dart', 'No issues found!'));
      expect(marker.existsSync(), isFalse, reason: 'a path is not the project');
      runHook(repo, 'post', stdin: hookResult('flutter analyze', 'No issues found!'));
      expect(marker.existsSync(), isFalse, reason: 'CI runs it with --fatal-infos');
      runHook(repo, 'post', stdin: hookResult('flutter analyze --fatal-infos', '1 issue found.'));
      expect(marker.existsSync(), isFalse);
      runHook(repo, 'post', stdin: hookResult('dart analyze --fatal-infos', 'No issues found!'));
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
          'tool_response': {'stdout': 'Analyzing cfg-pia-wg...', 'stderr': '', 'persistedOutputPath': scriptPath(path)},
        });
      }

      runHook(repo, 'post', stdin: response('3000 issues found.', saved.path));
      expect(marker.existsSync(), isFalse, reason: 'an issue beyond the preview is an issue');
      runHook(repo, 'post', stdin: response('No issues found! (ran in 4.8s)', '${saved.path}.gone'));
      expect(marker.existsSync(), isFalse, reason: 'a file that is not there proves nothing');
      runHook(repo, 'post', stdin: response('No issues found! (ran in 4.8s)', saved.path));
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
        runHook(repo, 'post', stdin: hookResult(cmd, 'No issues found! (ran in 2.1s)'));
        expect(marker.existsSync(), isTrue, reason: cmd);
      }
    }, skip: skip);
  });

  group('the commit: CHANGE-PROCESS.md section 8, steps 1 and 2', () {
    test('a header that still says in progress is denied', () {
      repo.deleteSync(recursive: true);
      repo = hookRepo(changelog: changelogText(header: '2026-11-23 v0.8.222 build 592 - in progress'));
      recordTestsPassed(repo);
      expect(pre(repo, 'git commit -m "v0.8.222 build 592 - in progress"'), allOf(contains(kDeny), contains('in progress')));
    }, skip: skip);

    test('a block with no play fence is denied', () {
      repo.deleteSync(recursive: true);
      repo = hookRepo(changelog: changelogText(play: false));
      recordTestsPassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), allOf(contains(kDeny), contains('play')));
    }, skip: skip);

    test('a play fence belonging to the older block does not count for the top one', () {
      repo.deleteSync(recursive: true);
      repo = hookRepo(changelog: changelogText(play: false));
      recordTestsPassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), contains(kDeny), reason: 'the older block has a fence, the top has none');
    }, skip: skip);

    test('a subject that differs from the header is denied, and the denial gives the right one', () {
      recordTestsPassed(repo);
      final out = pre(repo, 'git commit -m "v0.8.221 build 591 - something else"');
      expect(out, contains(kDeny));
      expect(out, contains(kSubject));
    }, skip: skip);

    test('the subject is read from a heredoc message too', () {
      recordTestsPassed(repo);
      expect(pre(repo, "git commit -m \"\$(cat <<'EOF'\nv0.8.221 build 591 - not the header\nEOF\n)\""), contains(kDeny));
      expect(pre(repo, "git commit -m \"\$(cat <<'EOF'\n$kSubject\nEOF\n)\""), isEmpty);
    }, skip: skip);

    test('a commit with the right header, play fence and subject, after the tests, is allowed', () {
      recordTestsPassed(repo);
      expect(pre(repo, 'git commit -m "$kSubject"'), isEmpty);
    }, skip: skip);

    test('a throwaway commit for a CI run is not held to the release steps', () {
      repo.deleteSync(recursive: true);
      repo = hookRepo(changelog: changelogText(header: '2026-11-23 v0.8.222 build 592 - in progress', play: false));
      expect(pre(repo, 'git commit -q -m "throwaway: ID-630 pipeline test, not for merging"'), isEmpty);
    }, skip: skip);
  });

  // ID-1271: a commit or push was refused 15 times for want of one of the two records.
  group('the full test records the analysis too', () {
    test('one clean run is enough for a push', () {
      final r = fullTest(repo);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(File('${repo.path}/.claude/analyze-passed').existsSync(), isTrue);
      expect(pre(repo, 'git push origin dev'), isNot(contains('flutter analyze --fatal-infos')));
    }, skip: skip);

    test('an issue ends it before the tests, and records neither', () {
      final r = fullTest(repo, analysis: '1 issue found.', during: ': > ran-the-tests');
      expect(r.exitCode, isNot(0));
      expect('${r.stderr}', contains('did not pass, so no test was run'));
      for (final f in ['.claude/analyze-passed', '.claude/full-test-passed', 'ran-the-tests']) {
        expect(File('${repo.path}/$f').existsSync(), isFalse, reason: f);
      }
    }, skip: skip);

    test('a file changed while the tests ran makes both stale', () {
      final r = fullTest(repo, during: 'sleep 2; echo "// edited mid-run" >> lib/a.dart');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final edited = File('${repo.path}/lib/a.dart').lastModifiedSync();
      expect(File('${repo.path}/.claude/analyze-passed').lastModifiedSync().isBefore(edited), isTrue);
    }, skip: skip);
  });
}
