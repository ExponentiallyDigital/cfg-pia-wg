// test/unit/house_style_read_hook_test.dart - a screen is not edited until the house style has been read (ID-1003).
//
// CLAUDE.md says to read ARCHITECTURE.md section 13 before any screen, widget, colour or text change. On 2026-12-21 it
// was skipped again after the file was too large to read whole. scripts/check-house-style-read.sh is what the
// PreToolUse hook runs. These run it in a throwaway git repository with a made-up transcript, as the hook does.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/check-house-style-read.sh';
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

/// A repository whose ARCHITECTURE.md has section 13 on lines 4 to 9, with an appendix after it.
Directory _repo() {
  final dir = Directory(Directory.systemTemp.createTempSync('house_style_').resolveSymbolicLinksSync());
  final lines = ['# a', 'b', '## 12. Other', '## 13. <a name=\'house-style\'></a>Appendix: House style', 'r5', '### 13.1.', 'r7', 'r8', 'r9', '## 14. Next', 'r11'];
  File('${dir.path}/ARCHITECTURE.md').writeAsStringSync('${lines.join('\n')}\n');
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

String _run(Directory repo, String file, List<String> transcript) {
  final tx = File('${repo.parent.path}/${repo.uri.pathSegments.where((s) => s.isNotEmpty).last}.jsonl')
    ..writeAsStringSync('${transcript.join('\n')}\n');
  final stdinFile = File('${tx.path}.stdin');
  try {
    stdinFile.writeAsStringSync(jsonEncode({
      'tool_name': 'Edit',
      'tool_input': {'file_path': '${repo.path.replaceAll(r'\', '/')}/$file'},
      'transcript_path': tx.path.replaceAll(r'\', '/'),
    }));
    final script = File(kScript).absolute.path.replaceAll(r'\', '/');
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
  late Directory repo;
  setUp(() {
    if (ok) repo = _repo();
  });
  tearDown(() {
    if (ok) repo.deleteSync(recursive: true);
  });
  String doc() => '${repo.path.replaceAll(r'\', '/')}/ARCHITECTURE.md';

  group('the house style hook', () {
    test('denies an edit of a screen, widget, dialog, colour or theme file until section 13 is read', () {
      for (final file in [
        'lib/screens/a.dart',
        'lib/widgets/b.dart',
        'lib/watchdog_dialog.dart',
        'lib/app_colors.dart',
        'lib/app_shell.dart'
      ]) {
        final out = _run(repo, file, [_read(doc(), limit: 3)]);
        expect(out, contains(kDenied), reason: file);
        expect(out, contains('lines 4 to 9'), reason: file);
        expect(_run(repo, file, [_read(doc(), offset: 4, limit: 6)]), isEmpty, reason: file);
      }
    });

    test('takes reads that join up, and not ones that stop short', () {
      expect(_run(repo, 'lib/screens/a.dart', [_read(doc(), offset: 7, limit: 5), _read(doc(), offset: 1, limit: 6)]), isEmpty);
      expect(_run(repo, 'lib/screens/a.dart', [_read(doc(), offset: 4, limit: 4)]), contains(kDenied));
    });

    test('a read before the last compaction does not count', () {
      expect(_run(repo, 'lib/screens/a.dart', [_read(doc()), _boundary()]), contains(kDenied));
    });

    test('leaves every other file alone', () {
      for (final file in ['lib/router_watchdog.dart', 'test/screens/a_test.dart', 'README.md']) {
        expect(_run(repo, file, []), isEmpty, reason: file);
      }
    });

    test('is registered for edits in the project settings', () {
      expect(File('.claude/settings.json').readAsStringSync(), contains(kScript));
    });
  }, skip: ok ? false : 'needs git, jq and sh');
}
