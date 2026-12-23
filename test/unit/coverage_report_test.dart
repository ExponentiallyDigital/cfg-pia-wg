// test/unit/coverage_report_test.dart - the coverage report CI prints leaves the generated translation code out, as
// SonarCloud does (ID-1091). With it, the totals read 84.7% for code that is at 97%.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;

  test('the report is made without lib/l10n/generated, whichever way the paths are written', () async {
    final root = await Directory.systemTemp.createTemp('coverage');
    addTearDown(() => root.delete(recursive: true));
    for (final d in ['scripts', 'coverage', 'bin']) {
      Directory('${root.path}/$d').createSync();
    }
    File('${root.path}/scripts/coverage-html.sh').writeAsStringSync(File('scripts/coverage-html.sh').readAsStringSync().replaceAll('\r\n', '\n'));
    // Stands in for genhtml, which only has to be found: what it is given is read from the file the script writes.
    File('${root.path}/bin/genhtml').writeAsStringSync('#!/bin/sh\nexit 0\n');
    File('${root.path}/coverage/lcov.info').writeAsStringSync([
      r'SF:lib\app_shell.dart', 'DA:1,1', 'end_of_record',
      r'SF:lib\l10n\generated\app_localizations_es.dart', 'DA:1,0', 'end_of_record',
      'SF:lib/l10n/generated/app_localizations.dart', 'DA:2,0', 'end_of_record',
      r'SF:lib\l10n.dart', 'DA:3,1', 'end_of_record', //
    ].join('\n'));

    final r = shPath(root.path);
    final result = await runSh(shell!, ['-c', 'chmod +x "$r/bin/genhtml" && PATH="$r/bin:\$PATH" sh "$r/scripts/coverage-html.sh" --no-test']);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');

    final given = File('${root.path}/coverage/lcov.fixed.info').readAsStringSync();
    expect(given, contains('SF:lib/app_shell.dart'));
    expect(given, contains('SF:lib/l10n.dart'), reason: 'only the generated folder is left out');
    expect(given, isNot(contains('generated')));
    expect(given, isNot(contains('DA:1,0')));
    expect('end_of_record'.allMatches(given), hasLength(2));
  }, skip: skip);
}
