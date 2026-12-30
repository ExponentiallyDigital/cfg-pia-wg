// test/unit/release_preflight_test.dart - scripts/release-preflight.sh, run for real against a repository of its own (ID-982).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../release_scripts_harness.dart';

void main() {
  releaseTests('release-preflight.sh', () {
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

    // ID-1288: a step that didn't work gave the same digest for any files, so a record made that way always fitted.
    test('a sort or a git that does not work fails it, whatever the record says', () async {
      final lib = shPath(File('scripts/ios-record-lib.sh').absolute.path);
      File('${root.path}/work/.gitignore').writeAsStringSync('.claude/\n');
      File('${root.path}/work/ios/Runner/a.swift')
        ..createSync(recursive: true)
        ..writeAsStringSync('// a\n');
      await commitRelease();
      Future<void> standIn(String name, String script) async {
        File('${root.path}/bin/$name').writeAsStringSync('#!/bin/sh\n$script\n');
        expect((await runSh(shell!, ['-c', 'chmod +x "$r/bin/$name"'])).exitCode, 0);
      }

      // As Windows' own sort answers `-u`: an error, and nothing printed.
      await standIn('sort', 'echo "Input file specified two times." >&2; exit 1');
      await runSh(shell!, ['-c', 'PATH="$r/bin:\$PATH"; cd "$r/work" && . "$lib" && mkdir -p .claude && ios_tests_digest > "\$IOS_TESTS_RECORD"']);
      expect(File('${root.path}/work/.claude/ios-tests-passed').existsSync(), isTrue);
      expect(await check(), allOf(contains('FAIL: the iPhone tests are not recorded'), contains('exit=1')));

      File('${root.path}/bin/sort').deleteSync();
      await standIn('git', 'case "\$1" in ls-tree) echo "fatal: broken" >&2; exit 128 ;; esac\nPATH="\${PATH#*:}"; exec git "\$@"');
      final out = await check();
      expect(out, allOf(contains('has an iPhone app, so its tests can\'t be checked: fatal: broken'), contains('exit=1')));
      expect(out, isNot(contains('there is no iPhone app')));
    });

    test("a pull request without the build's title fails it (ID-1339)", () async {
      await commitRelease();
      expect(await check(), contains("ok:   pull request 110 has the build's title"));
      setState('pr_title', 'Merge dev\n');
      expect(await check(), allOf(contains("FAIL: pull request 110 is titled 'Merge dev', and the build's title is 'v"), contains('exit=1')));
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
      await commitRelease(changelog: releaseChangelog.replaceFirst('A summary of the release', 'in progress'));
      final out = await check();
      expect(out, contains("FAIL: the newest CHANGELOG block still says 'in progress'"), reason: out);
    });

    test('a block with no play fence fails it', () async {
      await commitRelease(changelog: releaseChangelog.replaceFirst(RegExp(r'```play[\s\S]*?```\n\n'), ''));
      final out = await check();
      expect(out, contains('FAIL: the newest CHANGELOG block has no ```play fence'), reason: out);
    });

    test('a play note of 501 characters fails it and one of 500 does not', () async {
      String withNote(int chars) => releaseChangelog.replaceFirst('• One thing a user will notice\n• Full changelog https://example.invalid/CHANGELOG.md', 'x' * chars);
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
      String withSpanish(int length) => releaseChangelog.replaceFirst('- ID-1', '```play-es\n${'a' * length}\n```\n\n- ID-1');
      await commitRelease(changelog: withSpanish(501));
      expect(await check(), contains('the es play note is 501 characters'));
      await commitRelease(changelog: withSpanish(500));
      final out = await check();
      expect(out, contains('the es play note is 500 characters'), reason: out);
      expect(out, contains('PREFLIGHT PASSED'), reason: out);
    });

    test('the note is counted in characters, not bytes: 400 bullets are 400, though they are 1,200 bytes', () async {
      await commitRelease(changelog: releaseChangelog.replaceFirst('• One thing a user will notice\n• Full changelog https://example.invalid/CHANGELOG.md', '•' * 400));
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
}
