// test/unit/read_back_hook_test.dart - the hook that refuses a script reporting a write it never read back (ID-1129).
//
// On 2026-12-24 a key was reported "saved" without reading the file, and several editing scripts printed "updated" for
// having reached that line. scripts/check-read-back.sh is what the PreToolUse hook runs. These run it in a throwaway git
// repository, as the hook does. Each denial has its control: the same script with a read after the write is allowed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

const String kScript = 'scripts/check-read-back.sh';
const String kDenied = '"permissionDecision":"deny"';

/// The script's stdout for [command] run by [tool] in [repo].
String _run(Directory repo, String command, {String tool = 'Bash'}) {
  final stdinFile = File('${repo.path}.stdin');
  try {
    stdinFile.writeAsStringSync(jsonEncode({
      'tool_name': tool,
      'tool_input': {'command': command},
    }));
    final script = scriptPath(File(kScript).absolute.path);
    // Process.runSync has no stdin, and JSON with backslashes does not survive a Windows command line: redirect a file.
    final r = runScript(['-c', 'sh "\$1" pre < "\$2"', 'x', script, scriptPath(stdinFile.path)],
        workingDirectory: repo.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  } finally {
    if (stdinFile.existsSync()) stdinFile.deleteSync();
  }
}

const String kPyWrite = "s = 'x'\nopen('a.txt', 'w', encoding='utf-8').write(s)\n";
const String kPyClaim = "print('updated a.txt')\n";
const String kPyRead = "print('a.txt now holds', open('a.txt', encoding='utf-8').read())\nprint('updated')\n";

void main() {
  final ok = scriptToolsPresent(const ['git', 'jq']);
  final skip = ok ? false : 'needs git, jq and sh';
  late Directory repo;

  void script(String name, String body) => File('${repo.path}/$name').writeAsStringSync(body);

  setUp(() {
    if (!ok) return;
    repo = Directory(Directory.systemTemp.createTempSync('read_back_').resolveSymbolicLinksSync());
    final r = Process.runSync('git', ['init', '-q'], workingDirectory: repo.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
  tearDown(() {
    if (ok) repo.deleteSync(recursive: true);
  });

  test('a throwaway Python script that claims a write it never read is refused', () {
    script('edit.py', '$kPyWrite$kPyClaim');
    expect(_run(repo, 'python -X utf8 edit.py'), contains(kDenied));
  }, skip: skip);

  test('the same script is allowed once it reads the file after writing it', () {
    script('edit.py', '$kPyWrite$kPyRead');
    expect(_run(repo, 'python -X utf8 edit.py'), isEmpty);
  }, skip: skip);

  test('a read before the write does not count', () {
    script('edit.py', "s = open('a.txt').read()\nopen('a.txt', 'w').write(s)\nprint('saved')\n");
    expect(_run(repo, 'python edit.py'), contains(kDenied));
  }, skip: skip);

  test('write_text and json.dump are writes too', () {
    for (final write in ["p.write_text('x')\n", "json.dump(d, open('a.json', 'w'))\n"]) {
      script('edit.py', "${write}print('written')\n");
      expect(_run(repo, 'python edit.py'), contains(kDenied), reason: write);
    }
  }, skip: skip);

  test('a script that writes without claiming, or claims without writing, is allowed', () {
    script('quiet.py', "open('a.txt', 'w').write('x')\nprint('1 file')\n");
    script('claim.py', "print('saved earlier')\n");
    expect(_run(repo, 'python quiet.py && python claim.py'), isEmpty);
  }, skip: skip);

  test('a shell command that echoes a claim after a redirect is refused, and one that reads it back is not', () {
    expect(_run(repo, 'printf x > key.txt && echo "key saved"'), contains(kDenied));
    expect(_run(repo, 'printf x > key.txt && echo "key saved: \$(wc -c < key.txt) bytes"'), isEmpty);
    expect(_run(repo, 'printf x > key.txt; grep -c x key.txt; echo updated'), isEmpty);
  }, skip: skip);

  test('discarded output and arrows in text are not writes', () {
    expect(_run(repo, 'git fetch >/dev/null 2>&1 && echo "branch updated"'), isEmpty);
    expect(_run(repo, 'echo "updated: a -> b"'), isEmpty);
  }, skip: skip);

  test('PowerShell is checked as well', () {
    expect(_run(repo, "Set-Content a.txt x; Write-Output 'saved'", tool: 'PowerShell'), contains(kDenied));
    expect(_run(repo, "Set-Content a.txt x; Get-Content a.txt; Write-Output 'saved'", tool: 'PowerShell'), isEmpty);
  }, skip: skip);

  test('a script that is only displayed, searched or copied is allowed, and the same one run is not (ID-1310)', () {
    script('edit.py', '$kPyWrite$kPyClaim');
    for (final shown in [
      'cat edit.py',
      "sed -n '1,20p' edit.py",
      'wc -l edit.py; head -5 edit.py | grep open',
      'grep -n "it; or" edit.py && ls -l edit.py',
      'cp edit.py other.py # it\'s a copy',
    ]) {
      expect(_run(repo, shown), isEmpty, reason: shown);
    }
    expect(_run(repo, 'Get-Content edit.py', tool: 'PowerShell'), isEmpty);
    for (final ran in [
      'cat edit.py && python edit.py',
      'cat edit.py | python -',
      'echo "\$(python edit.py)"',
      'cat edit.py; X=1 python -X utf8 edit.py 2>&1 | tail -3',
      'grep x "edit.py; python edit.py',
    ]) {
      expect(_run(repo, ran), contains(kDenied), reason: ran);
    }
  }, skip: skip);

  test('a script git tracks is not read: it is reviewed and tested as code', () {
    script('tool.py', '$kPyWrite$kPyClaim');
    final r = Process.runSync('git', ['add', 'tool.py'], workingDirectory: repo.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(_run(repo, 'python tool.py'), isEmpty);
  }, skip: skip);
}
