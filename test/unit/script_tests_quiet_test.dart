// test/unit/script_tests_quiet_test.dart - the release scripts' own tests print no GitHub workflow command (ID-961).
//
// GitHub reads `::error::` and `::warning::` from a step's output as its own, so on 2026-12-20 a passing run of
// `python3 -m unittest discover -s scripts/tests -t scripts -p 'test_*.py'` listed three errors and three warnings that were
// `test_app_store_connect.py` making the script fail on purpose. Its tests now capture what the script prints and check it
// (the `Quiet` class there); this runs the same command the quality workflow does and fails if a line still starts a command.
// Skipped on a machine with no `python3`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a passing run of the release script tests prints no workflow command', () async {
    final ProcessResult result;
    try {
      result = await Process.run('python3', ['-m', 'unittest', 'discover', '-s', 'scripts/tests', '-t', 'scripts', '-p', 'test_*.py']);
    } on ProcessException {
      markTestSkipped('no python3 on this machine');
      return;
    }
    final output = '${result.stdout}\n${result.stderr}';
    if (result.exitCode != 0 && !output.contains('Ran ')) {
      markTestSkipped('python3 could not run the script tests here: $output');
      return;
    }
    final commands = [for (final line in output.split('\n')) if (RegExp(r'^::[a-z-]+::').hasMatch(line)) line];
    expect(commands, isEmpty, reason: 'GitHub shows each of these as an error or warning of the run, whatever the tests found');
  });
}
