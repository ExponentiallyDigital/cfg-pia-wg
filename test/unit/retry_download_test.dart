// scripts/retry-download.sh retries a build once when a download failed, and nothing else (ID-1152).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import 'guard_harness.dart' show findGuardShell;

void main() {
  final shell = findGuardShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('retry_download_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Runs the script on a stand-in build that prints the lines of [outputs] in turn and ends with [codes].
  Future<(int, int, String)> run(List<String> outputs, List<int> codes) async {
    final d = shPath(dir.path);
    for (var i = 0; i < outputs.length; i++) {
      File('${dir.path}/out$i').writeAsStringSync('${outputs[i]}\n');
      File('${dir.path}/code$i').writeAsStringSync('${codes[i]}\n');
    }
    File('${dir.path}/build.sh').writeAsStringSync('n=\$(cat $d/n 2>/dev/null || echo 0); echo \$((n + 1)) > $d/n\n'
        'cat $d/out\$n; exit \$(cat $d/code\$n)\n');
    final r = await runSh(shell!, ['-c', 'RETRY_WAIT=0; export RETRY_WAIT; sh "\$1" sh $d/build.sh', 'x', shPath(File('scripts/retry-download.sh').absolute.path)]);
    final tries = int.parse(File('${dir.path}/n').readAsStringSync().trim());
    return (r.exitCode, tries, '${r.stdout}');
  }

  test('a build that passes runs once', () async {
    final (code, tries, out) = await run(['BUILD SUCCESSFUL'], [0]);
    expect((code, tries), (0, 1), reason: out);
  }, skip: skip);

  test('a failed download is tried once more, and the second result is the answer', () async {
    var (code, tries, out) = await run(['> Could not resolve io.flutter:flutter_embedding_release:1.0.0.', 'BUILD SUCCESSFUL'], [1, 0]);
    expect((code, tries), (0, 2), reason: out);
    File('${dir.path}/n').deleteSync();
    (code, tries, out) = await run(['Could not GET https://repo.example/x. Received status code 503', 'Could not GET again'], [1, 7]);
    expect((code, tries), (7, 2), reason: out);
  }, skip: skip);

  test('any other failure is not tried again, and keeps its status', () async {
    final (code, tries, out) = await run(['e: Unresolved reference: foo'], [3]);
    expect((code, tries), (3, 1), reason: out);
    expect(out, contains('Unresolved reference'));
  }, skip: skip);

  test('the pull request\'s two Android builds and CodeQL\'s use it', () {
    final workflow = File('.github/workflows/quality_and_security.yml').readAsStringSync();
    expect(RegExp(r'run: sh scripts/retry-download\.sh flutter build ').allMatches(workflow), hasLength(3));
  });
}
