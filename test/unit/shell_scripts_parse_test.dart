// test/unit/shell_scripts_parse_test.dart - every shell script in scripts/ parses (ID-1089). An edit that lost a space
// left `if[` in a release script on 2026-12-23, and only the tests that happened to run that script caught it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

/// What `-n` says of the script at [path], read by the shell its first line names; empty when it parses.
Future<String> parseErrors(String shell, String path) async {
  final bash = File(path).readAsLinesSync().first.contains('bash');
  final file = shPath(File(path).absolute.path);
  // bash is asked from inside the shell: under WSL, runSh always starts `sh`.
  final result = await runSh(shell, bash ? ['-c', 'bash -n "\$1"', 'parse', file] : ['-n', file]);
  return result.exitCode == 0 ? '' : '${result.stderr}'.trim();
}

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;

  test('every script in scripts/ parses', () async {
    final scripts = Directory('scripts').listSync().whereType<File>().where((f) => f.path.endsWith('.sh')).toList();
    expect(scripts.length, greaterThan(20), reason: 'the scripts were not found');
    final wrong = <String>[];
    for (final f in scripts) {
      final errors = await parseErrors(shell!, f.path);
      if (errors.isNotEmpty) wrong.add('${f.path}: $errors');
    }
    expect(wrong, isEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('control: the line that lost its space is found', () async {
    final dir = await Directory.systemTemp.createTemp('parse');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/broken.sh')..writeAsStringSync('#!/bin/sh\nif[ -n "\$1" ]; then echo yes; fi\n');
    expect(await parseErrors(shell!, file.path), isNotEmpty);
  }, skip: skip);
}
