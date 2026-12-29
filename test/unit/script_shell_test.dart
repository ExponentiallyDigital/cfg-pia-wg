// test/unit/script_shell_test.dart - a test starts a shell only through test/posix_shell.dart (ID-1287).
//
// On 2026-12-28 seven tests failed from PowerShell, which finds Windows' `sort` first, and one file took five minutes: 14
// files started `sh` themselves, in Git Bash. The same fault had been put right in one place before (ID-216).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The files that may start a shell themselves, and why.
const Map<String, String> kMay = {
  'test/posix_shell.dart': 'the helper itself',
  'test/watchdog_harness.dart': 'findShell tries each shell to see which one runs',
  'test/unit/guard_harness.dart': 'findShell, the same',
  'test/unit/full_test_stop_test.dart': 'a full test is run and stopped in Git Bash, so it is stopped there',
  'test/unit/tunnel_status_test.dart': 'two short checks of a command, with nothing of the project in them',
  'test/unit/required_tools_test.dart': 'whether sh itself is on the PATH is what it asks',
  'test/unit/lint_tools_test.dart': 'ShellCheck and actionlint are in WSL only',
  'test/unit/action_cooldown_test.dart': 'it runs the PowerShell twin of a script too, which the helper has no way to',
  'test/unit/script_shell_test.dart': 'the ones planted below',
};

/// A program started straight from Dart whose name is a shell's, or a variable that holds one.
final RegExp _direct = RegExp(r'''Process\.(?:run|runSync|start)\(\s*(?:['"](?:sh|bash|wsl\.exe|pwsh|powershell)(?:\.exe)?['"]|(?:shell|_shell|sh|bash|candidate)\b)''');

/// The files under [folder] that start a shell themselves, with how often.
Map<String, int> direct(Directory folder) => {
      for (final f in folder.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
        if (_direct.allMatches(f.readAsStringSync()).length case final n when n > 0) f.path.replaceAll(r'\', '/'): n,
    };

void main() {
  test('no test starts a shell itself, but for the files that say why', () {
    final found = direct(Directory('test'));
    expect(found.keys.toSet().difference(kMay.keys.toSet()), isEmpty,
        reason: 'use runScript or runScriptAsync from test/posix_shell.dart, which runs it in WSL and finds the Unix tools');
    expect(found.keys, contains('test/posix_shell.dart'), reason: 'control: the pattern finds one');
    for (final file in kMay.keys) {
      expect(File(file).existsSync(), isTrue, reason: '$file is gone, so take it off the list');
    }
  });

  test('each way of starting one is found when planted, and what is not a shell is left alone', () {
    final dir = Directory.systemTemp.createTempSync('script_shell_');
    addTearDown(() => dir.deleteSync(recursive: true));
    int planted(String code) {
      File('${dir.path}/a.dart').writeAsStringSync(code);
      return direct(dir).values.fold(0, (a, b) => a + b);
    }

    for (final code in [
      "Process.runSync('sh', ['-c', 'x']);",
      "Process.run(\n      'sh',\n      ['-c', 'x']);",
      "await Process.start(shell!, ['-c', 'x']);",
      "Process.runSync(shell, ['-c', 'x']);",
      "Process.runSync('bash', []);",
      "Process.runSync('pwsh', []);",
      "Process.runSync('wsl.exe', []);",
    ]) {
      expect(planted(code), 1, reason: code);
    }
    for (final code in ["Process.runSync('git', ['init']);", "runScript(['-c', 'x']);", "Process.run('python3', []);"]) {
      expect(planted(code), 0, reason: code);
    }
  });
}
