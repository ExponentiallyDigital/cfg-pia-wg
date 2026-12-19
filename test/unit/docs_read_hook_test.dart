// test/unit/docs_read_hook_test.dart - the hook that keeps work in this repository from starting on a summary (ID-912).
//
// CLAUDE.md says to read .claude/CONTEXT.md section 1 and CHANGE-PROCESS.md before starting work. After a compaction
// Claude carries on from a summary, and on 2026-12-19 documented rules were broken one after another. scripts/check-docs-read.sh
// is what the PreToolUse hook runs: it denies an Edit, a Write, a `git commit` or a `git push` until CONTEXT.md has been
// read to the end of its section 1 since the transcript's last compaction, and a commit until CHANGE-PROCESS.md has too.
// These run it in a throwaway git repository with a made-up transcript, as the hook does. Each denial is its own control:
// the same call with the read added is allowed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/check-docs-read.sh';
const String kDenied = '"permissionDecision":"deny"';

bool _toolsPresent() {
  try {
    return Process.runSync('git', ['--version']).exitCode == 0 &&
        Process.runSync('jq', ['--version']).exitCode == 0 &&
        Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// A repository whose CONTEXT.md has its section 1 on lines 1 to 11 and the next heading on line 12.
Directory _repo() {
  // The canonical path: Windows can hand back a short 8.3 temp name that git then spells another way.
  final dir = Directory(Directory.systemTemp.createTempSync('docs_read_').resolveSymbolicLinksSync());
  Directory('${dir.path}/.claude').createSync();
  final lines = [for (var i = 1; i <= 11; i++) 'rule $i', '### Conventions in force'];
  File('${dir.path}/.claude/CONTEXT.md').writeAsStringSync('${lines.join('\n')}\n');
  File('${dir.path}/CHANGE-PROCESS.md').writeAsStringSync('# process\n');
  final r = Process.runSync('git', ['init', '-q'], workingDirectory: dir.path);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return dir;
}

String _read(String path, {int? offset, int? limit}) => jsonEncode({
      'type': 'assistant',
      'message': {
        'content': [
          {
            'type': 'tool_use',
            'name': 'Read',
            'input': {'file_path': path, 'offset': ?offset, 'limit': ?limit}
          }
        ]
      }
    });

String _boundary() => jsonEncode({'type': 'system', 'subtype': 'compact_boundary'});

/// The script's stdout for [tool] with [input], with [transcript] lines as the session's transcript.
String _run(Directory repo, String tool, Map<String, Object?> input, List<String> transcript, {bool noTranscript = false}) {
  final tx = File('${repo.parent.path}/${repo.uri.pathSegments.where((s) => s.isNotEmpty).last}.jsonl')..writeAsStringSync('${transcript.join('\n')}\n');
  final stdinFile = File('${tx.path}.stdin');
  try {
    stdinFile.writeAsStringSync(jsonEncode({
      'tool_name': tool,
      'tool_input': input,
      if (!noTranscript) 'transcript_path': tx.path.replaceAll(r'\', '/'),
    }));
    final script = File(kScript).absolute.path.replaceAll(r'\', '/');
    // Process.runSync has no stdin, and JSON with backslashes does not survive a Windows command line: redirect a file.
    final r = Process.runSync('sh', ['-c', 'sh "\$1" pre < "\$2"', 'x', script, stdinFile.path.replaceAll(r'\', '/')],
        workingDirectory: repo.path, stdoutEncoding: utf8);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  } finally {
    tx.deleteSync();
    if (stdinFile.existsSync()) stdinFile.deleteSync();
  }
}

void main() {
  final ok = _toolsPresent();
  final skip = ok ? false : 'needs git, jq and sh';
  late Directory repo;

  setUp(() {
    if (ok) repo = _repo();
  });
  tearDown(() {
    if (ok) repo.deleteSync(recursive: true);
  });

  String base() => repo.path.replaceAll(r'\', '/');
  String context() => '${base()}/.claude/CONTEXT.md';
  String process() => '${base()}/CHANGE-PROCESS.md';
  String edit(List<String> transcript, {String file = 'lib/a.dart', bool noTranscript = false}) =>
      _run(repo, 'Edit', {'file_path': '${base()}/$file'}, transcript, noTranscript: noTranscript);
  String bash(String command, List<String> transcript) => _run(repo, 'Bash', {'command': command}, transcript);

  group('an edit', () {
    test('is denied until CONTEXT.md has been read, and names how far the reads reach', () {
      final out = edit([_read('${base()}/README.md')]);
      expect(out, contains(kDenied));
      expect(out, contains('CONTEXT.md'));
      expect(out, contains('reaches line 5'));
    });

    test('is allowed once the whole of section 1 has been read, whatever the slashes and case of the path', () {
      for (final path in [context(), context().replaceAll('/', r'\').toUpperCase(), r'c:\x\.claude\Context.md']) {
        expect(edit([_read(path)]), isEmpty, reason: path);
      }
    });

    test('is denied after a read that stops short of the end of section 1', () {
      expect(edit([_read(context(), limit: 5)]), contains(kDenied));
      expect(edit([_read(context(), offset: 3, limit: 6)]), contains(kDenied), reason: 'ends on line 8 of 11');
    });

    test('is allowed after reads that join up, in any order, and denied when they leave a gap', () {
      expect(edit([_read(context(), limit: 5), _read(context(), offset: 6, limit: 10)]), isEmpty);
      expect(edit([_read(context(), offset: 6, limit: 10), _read(context(), limit: 5)]), isEmpty);
      expect(edit([_read(context(), limit: 4), _read(context(), offset: 8, limit: 10)]), contains(kDenied), reason: 'lines 5 to 7 unread');
    });

    test('a read of another file with the name in it is not a read of CONTEXT.md', () {
      expect(edit([_read('${base()}/.claude/CONTEXT.md.bak'), _read('${base()}/notes-CONTEXT.md')]), contains(kDenied));
    });

    test('a read before the last compaction does not count, and one after it does', () {
      expect(edit([_read(context()), _boundary(), _read('${base()}/README.md')]), contains(kDenied));
      expect(edit([_read(context()), _boundary(), _read(context())]), isEmpty);
    });

    test('says nothing for a file outside the repository, and without a transcript', () {
      expect(_run(repo, 'Write', {'file_path': '${repo.parent.path.replaceAll(r'\', '/')}/elsewhere.txt'}, []), isEmpty);
      expect(edit([], noTranscript: true), isEmpty, reason: 'it cannot check, so it allows');
    });

    test('skips a line of the transcript that is not JSON', () {
      expect(edit(['not json', _read(context())]), isEmpty);
    });
  }, skip: skip);

  group('a git command', () {
    test('a push is denied without CONTEXT.md and allowed with it', () {
      expect(bash('git push origin dev', []), contains(kDenied));
      expect(bash('git push origin dev', [_read(context())]), isEmpty);
    });

    test('a commit is denied without CHANGE-PROCESS.md as well, and allowed with both', () {
      final out = bash('git commit -m "v0.8.247 build 617 - x"', [_read(context())]);
      expect(out, contains(kDenied));
      expect(out, contains('CHANGE-PROCESS.md'));
      expect(bash('git commit -m "v0.8.247 build 617 - x"', [_read(context()), _read(process())]), isEmpty);
    });

    test('a commit after a compaction needs both reads again', () {
      expect(bash('git commit -m x', [_read(context()), _read(process()), _boundary(), _read(context())]), contains(kDenied));
    });

    test('other commands are not its business', () {
      expect(bash('git status', []), isEmpty);
      expect(bash('flutter test', []), isEmpty);
    });
  }, skip: skip);
}
