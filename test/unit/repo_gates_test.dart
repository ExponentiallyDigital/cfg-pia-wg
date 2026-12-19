// test/unit/repo_gates_test.dart - scripts/check-repo-gates.sh notices when a rule on GitHub is gone (ID-919).
//
// The rules are settings on GitHub, so nothing in the repository can hold them. A stand-in `gh` gives the
// script what GitHub would after `--jq`, whole and then with one thing missing at a time.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

const _whole = {
  'rules/branches/main': 'deletion\nnon_fast_forward\npull_request\nrequired_status_checks',
  'rules/branches/dev': 'deletion\nnon_fast_forward',
  'rulesets': '11\n12',
  'rulesets/11': 'creation',
  'rulesets/12': 'update\ndeletion',
  'environments/store-upload': 'true',
  'environments/store-production': 'true',
};

void main() {
  final shell = findShell();
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('gates_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(int, String)> check(Map<String, String> answers) async {
    Directory('${dir.path}/bin').createSync();
    final cases = [for (final e in answers.entries) '  repos/o/r/${e.key}) printf "%s\\n" "${e.value}" ;;'].join('\n');
    File('${dir.path}/bin/gh').writeAsStringSync('#!/bin/sh\ncase "\$2" in\n$cases\n  *) exit 1 ;;\nesac\n');
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', '${dir.path}/bin/gh']);
    final script = File('${dir.path}/c.sh')..writeAsStringSync(File('scripts/check-repo-gates.sh').readAsStringSync());
    final sep = Platform.isWindows ? ';' : ':';
    final r = await runSh(
        shell!, ['-c', r'P="${PATH%%:*}"; PATH="$P:/usr/bin:/bin:$PATH"; export PATH; exec sh "$1"', 'sh', script.path],
        environment: {'PATH': '${dir.path}/bin$sep${Platform.environment['PATH']}', 'GITHUB_REPOSITORY': 'o/r'});
    return (r.exitCode, '${r.stdout}${r.stderr}');
  }

  test('passes with every rule in place', () async {
    if (shell == null) return markTestSkipped('no POSIX shell');
    final (code, out) = await check(_whole);
    expect(code, 0, reason: out);
  });

  final broken = {
    'main can be force-pushed': ('rules/branches/main', 'deletion\npull_request\nrequired_status_checks', 'main has no "non_fast_forward"'),
    'the checks on main are not required': ('rules/branches/main', 'deletion\nnon_fast_forward\npull_request', 'required_status_checks'),
    'dev has no rules': ('rules/branches/dev', '', 'dev has no "deletion"'),
    'a release tag can be moved': ('rulesets/12', 'deletion', 'v* tags has no "update"'),
    'an environment is open to every branch': ('environments/store-upload', 'null', 'the store-upload environment is missing, or open'),
    'production waits for nobody': ('environments/store-production', 'false', 'store-production has no required reviewer'),
  };
  broken.forEach((what, b) {
    test('fails when $what', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final (code, out) = await check({..._whole, b.$1: b.$2});
      expect(code, 1, reason: out);
      expect(out, contains(b.$3));
    });
  });

  test('fails when an environment is not there at all', () async {
    if (shell == null) return markTestSkipped('no POSIX shell');
    final (code, out) = await check({..._whole}..remove('environments/store-production'));
    expect(code, 1, reason: out);
  });

  test('the weekly workflow runs it', () {
    expect(File('.github/workflows/weekly_updates.yml').readAsStringSync(), contains('run: sh scripts/check-repo-gates.sh'));
  });
}
