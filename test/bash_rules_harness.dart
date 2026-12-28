// test/bash_rules_harness.dart - what the bash_rules_*_test.dart files share (ID-691, ID-1287): a throwaway repository, and
// scripts/check-bash-rules.sh and scripts/full-test.sh run in it. One file of 59 tests took five minutes, since a file's
// tests run one after another, so they are in four.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'posix_shell.dart';

const String kScript = 'scripts/check-bash-rules.sh';
const String kDeny = '"permissionDecision":"deny"';
const String kHeader = '2026-11-23 v0.8.221 build 591 - the guides are simpler';
const String kSubject = 'v0.8.221 build 591 - the guides are simpler';

String changelogText({String header = kHeader, bool play = true}) => '# CHANGELOG.md\n\n## 1. Implemented\n\n$header\n\n'
    '${play ? '```play\n• A thing.\n• Full changelog https://example.invalid\n```\n\n' : ''}- ID-1 DOC: x.\n\n'
    '2026-11-22 v0.8.220 build 590 - the older one\n\n```play\n• Old.\n```\n';

/// A repository with one commit and its CHANGELOG.md, the full tests recorded as passed afterwards.
Directory hookRepo({String? changelog}) {
  final dir = Directory(Directory.systemTemp.createTempSync('bash_rules_').resolveSymbolicLinksSync());
  void write(String path, String text) {
    final f = File('${dir.path}/$path')..createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  write('CHANGELOG.md', changelog ?? changelogText());
  write('lib/a.dart', '// a\n');
  for (final args in [
    ['init', '-q'],
    ['config', 'user.email', 'test@example.com'],
    ['config', 'user.name', 'Test'],
    ['add', '-A'],
    ['commit', '-q', '-m', 'first'],
  ]) {
    final r = Process.runSync('git', args, workingDirectory: dir.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }
  return dir;
}

/// The script's stdout for [mode] in [repo] with [stdin] on its standard input. [standIns] go first on the PATH.
String runHook(Directory repo, String mode, {String stdin = '{}', Map<String, String> standIns = const {}}) {
  final script = scriptPath(File(kScript).absolute.path);
  final input = File('${repo.parent.path}/${repo.uri.pathSegments.where((s) => s.isNotEmpty).last}.stdin')..writeAsStringSync(stdin);
  try {
    final inputPath = scriptPath(input.path);
    final r = withStandIns(standIns, (before) => runScript(['-c', '${before}sh "\$1" "\$2" < "\$3"', 'x', script, mode, inputPath], workingDirectory: repo.path));
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  } finally {
    input.deleteSync();
  }
}

/// Calls [run] with the shell line that puts a folder of [programs], each a name and its shell body, first on the PATH.
ProcessResult withStandIns(Map<String, String> programs, ProcessResult Function(String before) run) {
  if (programs.isEmpty) return run('');
  final bin = Directory(Directory.systemTemp.createTempSync('stand_ins_').resolveSymbolicLinksSync());
  try {
    programs.forEach((name, body) => File('${bin.path}/$name').writeAsStringSync('#!/bin/sh\n$body\n'));
    return run('chmod +x "${scriptPath(bin.path)}"/*; PATH="\$(cd "${scriptPath(bin.path)}" && pwd):\$PATH"; export PATH; ');
  } finally {
    bin.deleteSync(recursive: true);
  }
}

String hookCommand(String command) => jsonEncode({
      'tool_input': {'command': command}
    });

String hookResult(String command, String output) => jsonEncode({
      'tool_input': {'command': command},
      'tool_response': {'stdout': output, 'stderr': ''}
    });

String pre(Directory repo, String command, {Map<String, String> standIns = const {}}) =>
    runHook(repo, 'pre', stdin: hookCommand(command), standIns: standIns);

/// Runs scripts/full-test.sh in [repo] with a stand-in `flutter`, whose `test` prints [output] and ends with [code],
/// after running the shell line [during] as something done while the tests run.
ProcessResult fullTest(Directory repo,
    {List<String> args = const [],
    String output = '00:12 +2600: All tests passed!',
    int code = 0,
    String during = ':',
    String analysis = 'No issues found! (ran in 4.8s)'}) {
  final bin = Directory.systemTemp.createTempSync('stand_in_flutter_');
  try {
    File('${bin.path}/flutter').writeAsStringSync('#!/bin/sh\n[ "\$1" = analyze ] && echo \'$analysis\'\n[ "\$1" = test ] || exit 0\n$during\necho \'$output\'\nexit $code\n');
    final script = scriptPath(File('scripts/full-test.sh').absolute.path);
    final path = scriptPath(bin.path);
    const run = r'chmod +x "$1/flutter"; d=$(cd "$1" && pwd); s=$2; shift 2; PATH="$d:$PATH" sh "$s" "$@"';
    return runScript(['-c', run, 'x', path, script, ...args], workingDirectory: repo.path);
  } finally {
    bin.deleteSync(recursive: true);
  }
}

/// Records the full tests as passed, as a run of scripts/full-test.sh does, without the analysis it records with them.
void recordTestsOnly(Directory repo) {
  final r = fullTest(repo);
  expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  File('${repo.path}/.claude/analyze-passed').deleteSync();
}

/// Records the whole project's `flutter analyze --fatal-infos` as clean, as the `post` hook does.
void recordAnalyzePassed(Directory repo) {
  runHook(repo, 'post', stdin: hookResult('flutter analyze --fatal-infos', 'Analyzing cfg-pia-wg...\n\nNo issues found! (ran in 4.8s)'));
}

/// Both, the checks CI runs before a pull request can merge.
void recordTestsPassed(Directory repo) {
  recordTestsOnly(repo);
  recordAnalyzePassed(repo);
}

/// Changes a source file after the tests were recorded, in a later second.
Future<void> changeAfterTests(Directory repo) async {
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  File('${repo.path}/lib/a.dart').writeAsStringSync('// changed\n', mode: FileMode.append);
}
