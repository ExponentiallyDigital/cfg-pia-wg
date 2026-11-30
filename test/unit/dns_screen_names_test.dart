// test/unit/dns_screen_names_test.dart - the three DNS screens keep one set of names (ID-788).
//
// DNS SETTINGS, DNS PATHS and DNS STATUS had titles with a ROUTER prefix until 2026-11-30 (they are
// built below, so that this file does not carry them). The old names survive in CHANGELOG.md, where they are history,
// in BACKLOG.md, where the work item describes the rename, and in the plans, whose dated logs record
// what was said at the time. Everywhere else a left-over old name would send a reader looking for a
// screen that no longer has that title.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Directories that are not source, and `plans` and `testing`, which keep their history as it was written.
const _skipDirs = {'.git', '.dart_tool', 'build', 'coverage', '.gradle', '.idea', 'images', 'plans', 'testing'};
const _historyFiles = {'CHANGELOG.md', 'BACKLOG.md'};
const _textEndings = ['.md', '.dart', '.sh', '.py', '.yaml', '.txt', '.html'];

/// The old titles, built from pieces so that this file does not contain them and flag itself.
final _oldNames = RegExp(
  '${'ROUTER '}DNS ${'OPTIONS'}|${'ROUTER '}DNS ${'ROUTING'}|${'ROUTER '}${'RESOLVER '}STATUS',
  caseSensitive: false,
);

Iterable<File> _sourceFiles() sync* {
  final stack = <Directory>[Directory('.')];
  while (stack.isNotEmpty) {
    for (final e in stack.removeLast().listSync()) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (e is Directory) {
        if (!_skipDirs.contains(name)) stack.add(e);
      } else if (e is File && _textEndings.any(name.endsWith) && !_historyFiles.contains(name)) {
        yield e;
      }
    }
  }
}

void main() {
  test('no file outside the history still uses the old names of the three DNS screens', () {
    final offenders = <String>[];
    for (final file in _sourceFiles()) {
      final lines = file.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (_oldNames.hasMatch(lines[i])) offenders.add('${file.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty,
        reason: 'the screens are DNS SETTINGS, DNS PATHS and DNS STATUS (ID-788):\n${offenders.join('\n')}');
  });
}
