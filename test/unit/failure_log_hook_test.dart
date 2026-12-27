// test/unit/failure_log_hook_test.dart - failures are written to a file for the session review (ID-1162).
//
// scripts/log-failure.sh is what the Stop hook runs. These run it in a throwaway git repository with a transcript whose
// entries have the shape Claude Code 2.1.356 wrote on 2026-12-26: a tool_use in an "assistant" entry, and its result in
// a "user" entry with is_error true, for a failed command, a call a hook denied and an Edit that found no match. The
// commands and ids here are invented.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/log-failure.sh';

bool _toolsPresent() {
  try {
    return Process.runSync('git', ['--version']).exitCode == 0 &&
        Process.runSync('jq', ['--version']).exitCode == 0 &&
        Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

String _call(String id, String tool, Map<String, String> input) => jsonEncode({
      'type': 'assistant',
      'message': {
        'content': [
          {'type': 'tool_use', 'id': id, 'name': tool, 'input': input}
        ]
      },
    });

String _result(String id, String text, {bool error = true, String type = 'user'}) => jsonEncode({
      'type': type,
      'timestamp': '2026-01-02T03:04:05.000Z',
      'message': {
        'content': [
          {'type': 'tool_result', 'tool_use_id': id, 'is_error': error, 'content': text}
        ]
      },
    });

/// Commands whose exit code 1 is a search that found nothing, and ones where it may be a real failure (ID-1253).
const List<String> kFoundNothing = [
  'grep -n planted lib/a.dart',
  "cat a.txt | grep -E 'one|two; three'",
  'ls; echo "=== a && b"\ngrep -c x a.txt 2>&1',
  'cd "C:/a b" && grep x a.txt',
  'git grep -n x',
];
const List<String> kRealFailure = [
  'python build.py',
  'python build.py && grep x a.txt',
  'grep x a.txt | python count.py',
  'grep x a.txt; false',
  'set -e; python build.py; grep x a.txt',
  'set -o pipefail; python build.py | grep x',
  'sh -c "python build.py; grep x a.txt"',
  'if true; then false; fi # grep x',
];

void main() {
  final ok = _toolsPresent();
  final skip = ok ? false : 'needs git, jq and sh';
  late Directory repo;

  String slashed(String path) => path.replaceAll(r'\', '/');
  File log() => File('${repo.path}/.claude/testing/failures.log');
  File transcript() => File('${repo.path}/transcript.jsonl');
  List<String> entries() => log().existsSync() ? const LineSplitter().convert(log().readAsStringSync()) : <String>[];

  void append(List<String> lines) =>
      transcript().writeAsStringSync(lines.map((l) => '$l\n').join(), mode: FileMode.append);

  /// Runs the script in [repo] as the hook (`stop`) or by hand (`add`), and returns its stdout.
  String run(List<String> args, {String stdin = ''}) {
    final stdinFile = File('${repo.path}.stdin')..writeAsStringSync(stdin);
    try {
      final script = slashed(File(kScript).absolute.path);
      final r = Process.runSync(
          'sh',
          [
            '-c',
            'f=\$1; shift; i=\$1; shift; sh "\$f" "\$@" < "\$i"',
            'x',
            script,
            slashed(stdinFile.path),
            ...args
          ],
          workingDirectory: repo.path,
          stdoutEncoding: utf8);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return '${r.stdout}';
    } finally {
      stdinFile.deleteSync();
    }
  }

  void stop() => run(['stop'], stdin: jsonEncode({'session_id': 's-1', 'transcript_path': transcript().path}));

  setUp(() {
    if (!ok) return;
    repo = Directory(Directory.systemTemp.createTempSync('failure_log_').resolveSymbolicLinksSync());
    final r = Process.runSync('git', ['init', '-q'], workingDirectory: repo.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
  tearDown(() {
    if (ok) repo.deleteSync(recursive: true);
  });

  test('a failed command, a denied call and a missed edit are each logged with what was run', () {
    append([
      _call('a', 'Bash', {'command': 'ls /nowhere'}),
      _result('a', 'Exit code 2\nls: cannot access'),
      _call('b', 'PowerShell', {'command': 'Get-Item C:\\nowhere'}),
      _result('b', 'PowerShell hook error: not allowed'),
      _call('c', 'Edit', {'file_path': '/repo/a.txt'}),
      _result('c', 'String to replace not found'),
      _call('d', 'Bash', {'command': 'true'}),
      _result('d', 'fine', error: false),
    ]);
    stop();
    expect(entries(), [
      '2026-01-02T03:04:05.000Z | Bash | ls /nowhere | Exit code 2 ls: cannot access',
      '2026-01-02T03:04:05.000Z | PowerShell | Get-Item C:\\nowhere | PowerShell hook error: not allowed',
      '2026-01-02T03:04:05.000Z | Edit | /repo/a.txt | String to replace not found',
    ]);
  }, skip: skip);

  // ID-1182: cut at 220 characters, the end of a message, where the cause usually is, was lost (Andrew, 2026-12-26).
  test('a long command and a long message are kept whole, on one line', () {
    final command = 'run ${List.filled(60, 'part').join(' ')} END-OF-COMMAND';
    final message = 'Exit code 1\n${List.filled(300, 'detail').join(' ')}\nEND-OF-MESSAGE';
    append([_call('a', 'Bash', {'command': command}), _result('a', message)]);
    stop();
    expect(entries(), hasLength(1));
    expect(entries().single, contains('END-OF-COMMAND'));
    expect(entries().single, endsWith('END-OF-MESSAGE'));
  }, skip: skip);

  // ID-1253: 58 of 272 entries were in the catch-all kind on 2026-12-27, empty searches among them.
  test('a search that found nothing is not logged, and a failure with the same exit code is', () {
    var n = 0;
    append([
      for (final c in [...kFoundNothing, ...kRealFailure]) ...[
        _call('t${++n}', 'Bash', {'command': c}),
        _result('t$n', 'Exit code 1\nsome output'),
      ],
      _call('e', 'Bash', {'command': 'grep x missing.txt'}),
      _result('e', 'Exit code 2\ngrep: missing.txt: No such file or directory'),
      _call('h', 'Bash', {'command': 'grep x a.txt'}),
      _result('h', 'PreToolUse:Bash hook error: refused'),
    ]);
    stop();
    expect(entries(), hasLength(kRealFailure.length + 2), reason: entries().join('\n'));
    expect(entries().map((e) => e.split(' | ').last).toSet(),
        {'Exit code 1 some output', 'Exit code 2 grep: missing.txt: No such file or directory', 'PreToolUse:Bash hook error: refused'});
  }, skip: skip);

  test('each failure is logged once, and a line still being written waits', () {
    append([
      _call('a', 'Bash', {'command': 'one'}),
      _result('a', 'first'),
    ]);
    stop();
    stop();
    expect(entries(), hasLength(1));
    final second = '${_call('b', 'Bash', {'command': 'two'})}\n${_result('b', 'second')}';
    transcript().writeAsStringSync(second.substring(0, second.length - 10), mode: FileMode.append);
    stop();
    expect(entries(), hasLength(1));
    transcript().writeAsStringSync('${second.substring(second.length - 10)}\n', mode: FileMode.append);
    stop();
    expect(entries(), hasLength(2));
    expect(entries().last, contains('| second'));
  }, skip: skip);

  test('a copy of a result in another kind of entry is not logged again', () {
    append([
      _call('a', 'Bash', {'command': 'one'}),
      _result('a', 'first'),
      _result('a', 'first', type: 'api-request-blob'),
    ]);
    stop();
    expect(entries(), hasLength(1));
  }, skip: skip);

  test('what looks like a credential never reaches the file', () {
    final planted = <String>[
      'ghp_${'A1b2' * 9}',
      'goog_${'Zz9' * 6}',
      'hunter2hunter2',
      'abc.def.ghi-jkl',
      'f00d' * 16,
    ];
    append([
      _call('a', 'Bash', {'command': 'GH_TOKEN=${planted[0]} KEY=${planted[1]} run'}),
      _result('a', 'password: ${planted[2]} and Authorization: Bearer ${planted[3]} then ${planted[4]}'),
    ]);
    stop();
    expect(entries(), hasLength(1));
    for (final secret in planted) {
      expect(entries().single, isNot(contains(secret)));
    }
    expect(entries().single, contains('[redacted]'));
  }, skip: skip);

  test('a change of approach is added by hand and printed back', () {
    final out = run(['add', 'the first check missed two screens, replaced']);
    expect(entries().single, endsWith('| by hand | the first check missed two screens, replaced'));
    expect(out.trim(), entries().single);
  }, skip: skip);

  test('the Stop hook runs it, and the file it writes is ignored by git', () {
    expect(File('.claude/settings.json').readAsStringSync(), contains('scripts/log-failure.sh\\" stop'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/testing/'));
  });
}
