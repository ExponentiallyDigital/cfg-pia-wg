// test/unit/records_current_hook_test.dart - a turn doesn't end with a correction captured nowhere, or a work item left
// behind (ID-1226, ID-1223); and what to read is listed after a memory summary (ID-1215).
//
// scripts/check-records-current.sh is a Stop hook. On 2026-12-26 four corrections were acted on or only logged, and work
// items twice fell behind what had happened, each found by Andrew asking. These run it in a throwaway repository with a
// made-up transcript. Each block is its own control: the same turn with the record made is allowed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

const String kScript = 'scripts/check-records-current.sh';
const String kBlocked = '"decision":"block"';

String _iso(DateTime t) => '${t.toUtc().toIso8601String().substring(0, 19)}.000Z';

String _user(String text, DateTime at) => jsonEncode({
      'type': 'user',
      'timestamp': _iso(at),
      'message': {'content': text}
    });

String _reply(String text) => jsonEncode({
      'type': 'assistant',
      'message': {
        'content': [
          {'type': 'text', 'text': text}
        ]
      }
    });

String _command(String command) => jsonEncode({
      'type': 'assistant',
      'message': {
        'content': [
          {
            'type': 'tool_use',
            'name': 'Bash',
            'input': {'command': command}
          }
        ]
      }
    });

const String kBacklog = '# BACKLOG.md\n\n## 1. Current Release - x\n\nRelease plan for build 5. x\n\n1. Andrew: decide.\n   - A. Is it so? Answer: open\n   - B. And this? Answer: yes\n   - Need, PC: on. Answer: open\n   - Done\n'
    '2. Claude: test.\n   - WIP\n\n- ID-10 BLD: one\n  - Now: waiting for a parcel.\n\n'
    '- ID-11 BLD: two\n\n## 2. Blocked - x\n\n- ID-12 BLD: three\n  - Now: waits for Apple.\n\n'
    '## 3. Next Release - x\n\n- ID-13 BLD: four\n  - Now: later.\n';

void main() {
  final ok = scriptToolsPresent(const ['git', 'jq', 'stat']);
  final skip = ok ? false : 'needs git, jq, sh and GNU stat';
  late Directory repo;

  File at(String name) => File('${repo.path}/$name');
  String slashed(String path) => scriptPath(path);
  // BACKLOG.md is written now: a turn that began in the future finds it unchanged, one that began in the past finds it changed.
  DateTime unchanged() => DateTime.now().add(const Duration(hours: 1));
  DateTime changed() => DateTime.now().subtract(const Duration(hours: 1));

  String run(List<String> transcript, {bool active = false}) {
    at('t.jsonl').writeAsStringSync('${transcript.join('\n')}\n');
    at('stdin').writeAsStringSync(jsonEncode({'transcript_path': slashed(at('t.jsonl').path), 'stop_hook_active': active}));
    final r = runScript(['-c', 'sh "\$1" < "\$2"', 'x', slashed(File(kScript).absolute.path), slashed(at('stdin').path)],
        workingDirectory: repo.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  }

  void log(String line) => at('.claude/testing/failures.log')
    ..createSync(recursive: true)
    ..writeAsStringSync('$line\n', mode: FileMode.append);

  setUp(() {
    if (!ok) return;
    repo = Directory(Directory.systemTemp.createTempSync('records_').resolveSymbolicLinksSync());
    expect(Process.runSync('git', ['init', '-q'], workingDirectory: repo.path).exitCode, 0);
    at('BACKLOG.md').writeAsStringSync(kBacklog);
  });
  tearDown(() {
    if (ok) repo.deleteSync(recursive: true);
  });

  group('a logged correction', () {
    test('that names no place it was captured blocks the stop, and is quoted', () {
      for (final line in ['CORRECTION: left the run alone', 'CORRECTION: left the run alone -> ', 'CORRECTION: left the run alone -> noted']) {
        log('2026-01-02T03:04:05Z | by hand | $line');
        expect(run([_user('Go.', changed())]), allOf(contains(kBlocked), contains('ID-1226'), contains('left the run alone')), reason: line);
        at('.claude/testing/failures.log').deleteSync();
      }
    });

    test('that names an item, a rule, a hook or a memory note does not', () {
      for (final place in ['ID-1226', 'CONTEXT section 1', 'CHANGE-PROCESS.md section 8', 'scripts/check-x.sh', 'a memory note']) {
        log('2026-01-02T03:04:05Z | by hand | CORRECTION: left the run alone -> $place');
      }
      log('2026-01-02T03:04:05Z | by hand | an ordinary failure');
      expect(run([_user('Go.', changed())]), isEmpty);
    });
  }, skip: skip);

  group('a message worded as a correction', () {
    test('blocks until a correction is logged after it', () {
      final said = changed();
      final turn = [_user('you should have done that', said), _reply('Fixed.')];
      log('${_iso(said.subtract(const Duration(days: 1)))} | by hand | CORRECTION: an older one -> ID-1');
      expect(run(turn), allOf(contains(kBlocked), contains('log-failure.sh add')));
      log('${_iso(DateTime.now())} | by hand | CORRECTION: this one -> ID-2');
      expect(run(turn), isEmpty);
    });

    test('that a summary, a hook or an agent quotes does not, and the same words from a person do', () {
      final sent = jsonDecode(_user('you should have done that', changed())) as Map<String, dynamic>;
      for (final marker in <Map<String, dynamic>>[
        {'isCompactSummary': true},
        {'isMeta': true},
        {'origin': {'kind': 'task-notification'}},
        {'origin': {'kind': 'peer'}, 'isMeta': true},
      ]) {
        expect(run([jsonEncode({...sent, ...marker}), _reply('Noted.')]), isEmpty, reason: '$marker');
      }
      expect(run([jsonEncode({...sent, 'origin': {'kind': 'human'}}), _reply('Noted.')]), contains(kBlocked));
    });

    test('an ordinary message does not', () {
      expect(run([_user('Please carry on.', changed()), _reply('Done.')]), isEmpty);
    });
  }, skip: skip);

  group('the open items', () {
    test('are listed after a commit or a release step with BACKLOG.md unchanged', () {
      for (final c in ['git add -A && git commit -m "x"', 'git push', 'gh pr merge 5 --merge', 'gh workflow run promote.yml', 'sh scripts/drive-release.sh 5']) {
        final out = run([_user('Go.', unchanged()), _command(c), _reply('Done.')]);
        expect(out, allOf(contains(kBlocked), contains('ID-10: waiting for a parcel.'), contains('ID-12: waits for Apple.')), reason: c);
        expect(out, isNot(contains('ID-13')), reason: 'the next release is not open work');
        expect(out, allOf(contains('Plan, step 1. Andrew: decide. [Done]'), contains('Plan, still open: A. Is it so?'), contains('Plan, still open: Need, PC: on.'), isNot(contains('And this?')), contains('Plan, step 2. Claude: test. [WIP]')), reason: 'ID-1356');
      }
    });

    test("are listed after Andrew's answer to a question", () {
      expect(run([_reply('Shall I send it?'), _user('Yes.', unchanged()), _reply('Sent.')]), contains("Andrew's answer"));
    });

    test('are not listed when BACKLOG.md changed in the turn, or nothing happened that could make them stale', () {
      expect(run([_user('Go.', changed()), _command('git push'), _reply('Done.')]), isEmpty);
      expect(run([_reply('All done.'), _user('Thanks.', unchanged()), _command('git status'), _reply('Fine.')]), isEmpty);
      const search = 'grep -n "every git commit is a build" CHANGE-PROCESS.md';
      expect(run([_reply('All done.'), _user('Thanks.', unchanged()), _command(search), _reply('Fine.')]), isEmpty);
      expect(run([_user('Go.', unchanged()), _command(search), _command('git push'), _reply('Done.')]), contains(kBlocked));
      expect(run([_reply('Shall I?'), _user('<task-notification>a job ended</task-notification>', unchanged()), _reply('Noted.')]), isEmpty,
          reason: 'a notification is not an answer');
    });

    test('the stop goes through once it has been blocked this turn', () {
      expect(run([_user('Go.', unchanged()), _command('git push')], active: true), isEmpty);
    });
  }, skip: skip);

  test('it says nothing with no transcript, no log and no BACKLOG.md', () {
    at('BACKLOG.md').deleteSync();
    expect(run([]), isEmpty);
  }, skip: skip);

  group('after a memory summary', () {
    String listed() {
      final r = runScript([slashed(File('scripts/list-docs-to-read.sh').absolute.path)], workingDirectory: repo.path);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return '${r.stdout}';
    }

    test('each file is named with the lines the other hooks will ask for', () {
      at('.claude/CONTEXT.md')
        ..createSync(recursive: true)
        ..writeAsStringSync('${[for (var i = 1; i <= 11; i++) 'rule $i'].join('\n')}\n### Conventions in force\n');
      at('CHANGE-PROCESS.md').writeAsStringSync('# process\n');
      at('ARCHITECTURE.md').writeAsStringSync('# a\n\n## 13. House style\n\nx\n\n## 14. More\n');
      final out = listed();
      expect(out, contains('.claude/CONTEXT.md, lines 1 to 11'));
      expect(out, contains('CHANGE-PROCESS.md, all of it'));
      expect(out, contains('ARCHITECTURE.md, lines 3 to 6'));
    });

    test('it says nothing in a repository without those files', () => expect(listed(), isEmpty));

    test('the range named is the one check-docs-read.sh asks for, in this repository', () {
      final context = File('.claude/CONTEXT.md').readAsLinesSync();
      final end = context.indexWhere((l) => l.startsWith('### Conventions in force'));
      final r = runScript(['scripts/list-docs-to-read.sh']);
      expect(r.stdout, contains('lines 1 to $end:'));
    });
  }, skip: skip);

  test('both hooks are wired in .claude/settings.json, the list after a compaction only', () {
    final hooks = (jsonDecode(File('.claude/settings.json').readAsStringSync()) as Map)['hooks'] as Map;
    expect(jsonEncode(hooks['Stop']), contains('scripts/check-records-current.sh'));
    final start = (hooks['SessionStart'] as List).single as Map;
    expect(start['matcher'], 'compact');
    expect(jsonEncode(start), contains('scripts/list-docs-to-read.sh'));
  });
}
