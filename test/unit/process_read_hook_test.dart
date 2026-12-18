// test/unit/process_read_hook_test.dart - the hook that keeps CHANGELOG.md and BACKLOG.md from being edited without
// CHANGE-PROCESS.md (ID-876).
//
// Both files open with "Always read and follow CHANGE-PROCESS.md before changing this file", and ID-874 was written
// without it, at the top of its block instead of the bottom (2026-12-15). scripts/check-process-read.sh is what the
// PreToolUse hook runs: it denies an Edit or Write of either file until CHANGE-PROCESS.md has been read since the
// transcript's last compaction, and an item put directly under the newest block's header. These run it in a throwaway
// git repository with a made-up transcript, as the hook does. Each denial is its own control: the same call with the
// read added, or the item at the bottom, is allowed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/check-process-read.sh';
const String kChangelog = 'CHANGELOG.md';
const String kBacklog = 'BACKLOG.md';
const String kHeader = '2026-12-13 v0.8.242 build 612 - in progress';
const String kFirstItem = '- ID-871 DOC: the first item.';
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

/// A repository with a CHANGELOG.md whose newest block holds one item, and a BACKLOG.md.
Directory _repo({bool emptyBlock = false}) {
  // The canonical path: Windows can hand back a short 8.3 temp name that git then spells another way.
  final dir = Directory(Directory.systemTemp.createTempSync('process_read_').resolveSymbolicLinksSync());
  File('${dir.path}/$kChangelog').writeAsStringSync('# CHANGELOG.md\n\n$kHeader\n\n${emptyBlock ? '' : '$kFirstItem\n'}\n2026-12-12 v0.8.241 build 611 - Old\n');
  File('${dir.path}/$kBacklog').writeAsStringSync('# BACKLOG.md\n');
  File('${dir.path}/README.md').writeAsStringSync('# readme\n');
  final r = Process.runSync('git', ['init', '-q'], workingDirectory: dir.path);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return dir;
}

String _read(String path) => jsonEncode({
      'type': 'assistant',
      'message': {
        'content': [
          {
            'type': 'tool_use',
            'name': 'Read',
            'input': {'file_path': path}
          }
        ]
      }
    });

String _boundary() => jsonEncode({'type': 'system', 'subtype': 'compact_boundary'});

/// A tool result that merely quotes the boundary record: it is not one, and must not move the boundary.
String _quoted() => jsonEncode({
      'type': 'user',
      'message': {'content': 'the record {"type":"system","subtype":"compact_boundary"} is a compaction'}
    });

/// The script's stdout for an Edit or Write of [file], with [transcript] lines as the session's transcript.
String _run(Directory repo, String file, List<String> transcript, {String? oldText, String? newText, bool noTranscript = false}) {
  final base = repo.path.replaceAll(r'\', '/');
  final tx = File('${repo.parent.path}/${repo.uri.pathSegments.where((s) => s.isNotEmpty).last}.jsonl')..writeAsStringSync('${transcript.join('\n')}\n');
  final stdinFile = File('${tx.path}.stdin');
  try {
    stdinFile.writeAsStringSync(jsonEncode({
      'tool_name': 'Edit',
      'tool_input': {'file_path': '$base/$file', 'old_string': ?oldText, 'new_string': ?newText},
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

  String processPath() => '${repo.path.replaceAll(r'\', '/')}/CHANGE-PROCESS.md';

  group('the read check', () {
    test('denies an edit of CHANGELOG.md and of BACKLOG.md when CHANGE-PROCESS.md has not been read', () {
      for (final f in [kChangelog, kBacklog]) {
        final out = _run(repo, f, [_read('${repo.path}/README.md')]);
        expect(out, contains(kDenied), reason: f);
        expect(out, contains('CHANGE-PROCESS.md'), reason: f);
      }
    });

    test('allows it once CHANGE-PROCESS.md has been read, whatever the slashes and case of the path', () {
      for (final path in [processPath(), processPath().replaceAll('/', r'\').toUpperCase(), 'c:\\x\\change-process.md']) {
        expect(_run(repo, kChangelog, [_read(path)]), isEmpty, reason: path);
      }
    });

    test('a read of another file with the name in it is not a read of CHANGE-PROCESS.md', () {
      expect(_run(repo, kChangelog, [_read('${repo.path}/CHANGE-PROCESS.md.bak'), _read('${repo.path}/notes-CHANGE-PROCESS.txt')]), contains(kDenied));
    });

    test('a read before the last compaction does not count, and one after it does', () {
      expect(_run(repo, kChangelog, [_read(processPath()), _boundary(), _read('${repo.path}/README.md')]), contains(kDenied));
      expect(_run(repo, kChangelog, [_read(processPath()), _boundary(), _read(processPath())]), isEmpty);
      expect(_run(repo, kChangelog, [_boundary(), _read(processPath()), _quoted()]), isEmpty, reason: 'a quoted boundary is not one');
    });

    test('says nothing for other files, for a file outside the repository, and without a transcript', () {
      expect(_run(repo, 'README.md', []), isEmpty);
      expect(_run(repo, 'lib/a.dart', []), isEmpty);
      expect(_run(repo, kChangelog, [], noTranscript: true), isEmpty, reason: 'it cannot check, so it allows');
    });

    test('skips a line of the transcript that is not JSON', () {
      expect(_run(repo, kChangelog, ['not json', _read(processPath())]), isEmpty);
    });
  }, skip: skip);

  group('the position check', () {
    final read = [_read('/x/CHANGE-PROCESS.md')];
    const item = '- ID-872 DOC: the new item.\n';

    test('denies an item put directly under the header of a block that already has items', () {
      for (final old in ['$kHeader\n\n', kHeader, '$kHeader\n']) {
        final out = _run(repo, kChangelog, read, oldText: old, newText: '$old\n$item');
        expect(out, contains(kDenied), reason: jsonEncode(old));
        expect(out, contains('bottom'), reason: jsonEncode(old));
      }
    });

    test('allows an item at the bottom of the block, after the last one', () {
      expect(_run(repo, kChangelog, read, oldText: '$kFirstItem\n', newText: '$kFirstItem\n$item'), isEmpty);
    });

    test('allows the first item of a block that has none, and a new header', () {
      repo.deleteSync(recursive: true);
      repo = _repo(emptyBlock: true);
      expect(_run(repo, kChangelog, read, oldText: '$kHeader\n\n', newText: '$kHeader\n\n$item'), isEmpty);
      expect(_run(repo, kChangelog, read, oldText: '# CHANGELOG.md\n\n', newText: '# CHANGELOG.md\n\n2026-12-16 v0.8.243 build 613 - in progress\n\n'), isEmpty);
    });

    test('does not apply to BACKLOG.md', () {
      expect(_run(repo, kBacklog, read, oldText: '# BACKLOG.md\n', newText: '# BACKLOG.md\n- ID-1 DOC: x\n'), isEmpty);
    });
  }, skip: skip);
}
