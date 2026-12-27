// ShellCheck finds nothing in scripts/, and actionlint finds nothing in the workflows (ID-1239).
//
// Both report warnings and errors. ShellCheck's lower levels are advice on style: on 2026-12-27 they were unquoted counts and
// `ls` in the workflows, none of them a fault. A finding that is meant is marked where it is, with its reason.
//
// On Windows the tools are in WSL. A machine without one skips its test and says so: CI's machine has ShellCheck and not
// actionlint, so Andrew's machine is where the workflows are read.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show shPath;

ProcessResult _run(String command, [List<String> args = const []]) => Platform.isWindows
    ? Process.runSync('wsl.exe', ['-e', 'sh', '-c', command, 'lint', ...args])
    : Process.runSync('sh', ['-c', command, 'lint', ...args]);

String? _missing(String tool) {
  try {
    return _run('command -v $tool').exitCode == 0 ? null : '$tool is not on this machine';
  } on ProcessException {
    return '$tool is not on this machine';
  }
}

/// What ShellCheck says of the scripts in [folder].
String shellcheck(String folder) => '${_run(r'cd "$1" && shellcheck -S warning -f gcc *.sh', [shPath(folder)]).stdout}'.trim();

/// What actionlint says of the workflows [files] of the project in [root], or of them all.
String actionlint(String root, [List<String> files = const []]) {
  final r = _run(r'cd "$1" && shift && SHELLCHECK_OPTS="-S warning" actionlint -oneline "$@"', [shPath(root), ...files.map(shPath)]);
  return '${r.stdout}${r.stderr}'.trim();
}

void main() {
  final root = Directory.current.path;

  group('ShellCheck', skip: _missing('shellcheck'), () {
    test('finds nothing in scripts/', () => expect(shellcheck('$root/scripts'), isEmpty));

    test('finds a planted mistake', () {
      final dir = Directory.systemTemp.createTempSync('lint_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/bad.sh').writeAsStringSync('#!/bin/sh\nset -- \$(date)\necho "\$1"\n');
      expect(shellcheck(dir.path), contains('SC2046'));
    });

    test('every mark carries its reason', () {
      final bare = [
        for (final f in Directory('scripts').listSync().whereType<File>().where((f) => f.path.endsWith('.sh')))
          for (final l in f.readAsLinesSync())
            if (l.contains('shellcheck disable=') && !RegExp(r'disable=SC\d+ # \S').hasMatch(l) && !l.contains('"')) '${f.path}: $l',
      ];
      expect(bare, isEmpty);
    });
  });

  group('actionlint', skip: _missing('actionlint'), () {
    test('finds nothing in the workflows', () => expect(actionlint(root), isEmpty));

    test('finds a planted mistake, in the workflow and in its script', () {
      final dir = Directory.systemTemp.createTempSync('lint_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final bad = File('${dir.path}/bad.yml')
        ..writeAsStringSync('on: push\njobs:\n  a:\n    runs-on: no-such-machine\n    steps:\n      - run: rm \$(ls)\n');
      expect(actionlint(root, [bad.path]), allOf(contains('no-such-machine'), contains('SC2046')));
    });
  });
}
