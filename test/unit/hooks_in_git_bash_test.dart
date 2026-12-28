// test/unit/hooks_in_git_bash_test.dart - Claude Code's hooks in Git Bash, where they really run on Windows (ID-1287).
//
// Every other test of them goes through WSL, which is about five times faster. These few hold what WSL can't show: a hook
// refuses and allows there too, it is handed Windows paths, and a PATH with Windows' own `sort` first doesn't let a commit
// through (ID-1288). On Linux and a Mac the other tests already run them in the only shell there is.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bash_rules_harness.dart' show hookCommand, hookRepo, kDeny;
import '../posix_shell.dart';

void main() {
  final skip = !Platform.isWindows
      ? 'Git Bash is the shell on Windows only'
      : runInGitBash(const ['-c', 'command -v git && command -v jq']).exitCode == 0
          ? null
          : 'needs Git Bash, git and jq';
  late Directory repo;

  setUp(() => repo = hookRepo());
  tearDown(() => repo.deleteSync(recursive: true));

  String slashed(String path) => path.replaceAll(r'\', '/');

  String hook(String name, String mode, Object input, {String path = '/usr/bin:/bin'}) {
    final stdin = File('${repo.path}/.git/stdin')..writeAsStringSync(input is String ? input : jsonEncode(input));
    final r = runInGitBash(['-c', 'sh "\$1" "\$2" < "\$3"', 'x', slashed(File('scripts/$name').absolute.path), mode, slashed(stdin.path)],
        workingDirectory: repo.path, path: path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  }

  test('a rule refuses one command and lets another through', () {
    expect(hook('check-bash-rules.sh', 'pre', hookCommand("python - <<'EOF'\nprint(1)\nEOF")), contains(kDeny));
    expect(hook('check-bash-rules.sh', 'pre', hookCommand('git status')), isEmpty);
  }, skip: skip);

  test('the edit hook reads a Windows path, backslashes and either case of the drive letter', () {
    final win = repo.path.replaceAll('/', r'\');
    for (final base in [win[0].toUpperCase() + win.substring(1), win[0].toLowerCase() + win.substring(1)]) {
      final input = {
        'tool_input': {'file_path': '$base\\lib\\a.dart'}
      };
      expect(hook('check-changelog-current.sh', 'edit', input), contains('CHANGE-PROCESS CHECK'), reason: base);
    }
  }, skip: skip);

  test("the iPhone record is worked out with the Unix sort, and with Windows' sort there is no answer", () {
    File('${repo.path}/ios/a.swift')
      ..createSync(recursive: true)
      ..writeAsStringSync('// a\n');
    const digest = r'. "$1"; d=$(ios_tests_digest); echo "status=$? digest=[$d]"';
    final lib = slashed(File('scripts/ios-record-lib.sh').absolute.path);
    String run(String path) => '${runInGitBash(['-c', digest, 'x', lib], workingDirectory: repo.path, path: path).stdout}'.trim();

    expect(run('/usr/bin:/bin'), matches(RegExp(r'^status=0 digest=\[[0-9a-f]{40}\]$')));
    expect(run('/c/WINDOWS/system32'), 'status=1 digest=[]');
  }, skip: skip);
}
