// test/unit/full_test_stop_test.dart - stopping the full test stops the Flutter run underneath it (ID-1250).
//
// On 2026-12-26 a stopped full test left Flutter writing the log beside the next run. These run scripts/full-test.sh in a
// throwaway repository with a stand-in `flutter` that beats until it is ended, and stop the script as Claude Code does on
// Windows: the process and the children Windows ties to it, with no signal a trap could see.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart' show findShell;

/// Forward slashes: this runs in Git Bash and never in WSL, since Git Bash is where a full test is run and stopped.
String _slashed(String path) => path.replaceAll(r'\', '/');

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late Directory repo;

  setUp(() {
    repo = Directory.systemTemp.createTempSync('full_test_stop_');
    if (shell == null) return;
    Process.runSync('git', ['init', '-q'], workingDirectory: repo.path);
    // `beat` adds a line to its file until it is ended, and ends by itself after 40 seconds whatever happens.
    File('${repo.path}/bin/beat')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\nn=0\nwhile [ \$n -lt 200 ]; do echo \$n >> "\$1"; n=\$((n+1)); sleep 0.2; done\n');
    File('${repo.path}/bin/flutter').writeAsStringSync('#!/bin/sh\n[ "\$1" = analyze ] && echo "No issues found!"\n[ "\$1" = test ] || exit 0\nsh "\$BEAT" "\$STATE/ours"\n');
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', '${repo.path}/bin/flutter']);
  });
  tearDown(() async {
    // A program just ended can hold the folder for a moment on Windows.
    for (var i = 0; i < 20 && repo.existsSync(); i++) {
      try {
        repo.deleteSync(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  });

  int beats(String name) {
    final f = File('${repo.path}/$name');
    return f.existsSync() ? f.readAsLinesSync().length : 0;
  }

  Future<void> until(bool Function() done, String what) async {
    for (var i = 0; i < 100; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    fail('waited 20 seconds for $what');
  }

  Future<Process> start(String script, List<String> args) => Process.start(
        shell!,
        ['-c', r'b=$(cd "$BIN" && pwd); PATH="$b:$PATH"; export PATH; exec sh "$@"', 'sh', script, ...args],
        workingDirectory: repo.path,
        environment: {
          'BIN': _slashed('${repo.path}/bin'),
          'BEAT': _slashed('${repo.path}/bin/beat'),
          'STATE': _slashed(repo.path),
        },
      );

  void stop(Process p) {
    if (Platform.isWindows) {
      Process.runSync('taskkill', ['/T', '/F', '/PID', '${p.pid}']);
    } else {
      p.kill(ProcessSignal.sigkill);
    }
  }

  test('a full test stopped part way ends its own Flutter, records nothing, and leaves another run alone', () async {
    final other = await start(_slashed('${repo.path}/bin/beat'), [_slashed('${repo.path}/other')]);
    final full = await start(_slashed(File('scripts/full-test.sh').absolute.path), []);
    try {
      await until(() => beats('ours') > 3 && beats('other') > 3, 'both to be going');
      stop(full);
      var last = -1;
      await until(() {
        final now = beats('ours');
        final still = now == last;
        last = now;
        return still && Directory('${repo.path}/.claude').listSync().every((e) => !e.path.contains('full-test.run'));
      }, 'the Flutter run to end');
      final ours = beats('ours');
      final others = beats('other');
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(beats('ours'), ours, reason: 'Flutter went on after the full test was stopped');
      expect(beats('other'), greaterThan(others), reason: 'a run the full test did not start was ended');
      expect(File('${repo.path}/.claude/full-test-passed').existsSync(), isFalse);
      expect(Directory('${repo.path}/.claude').listSync().where((e) => e.path.contains('full-test-started')), isEmpty);
    } finally {
      stop(other);
    }
  }, skip: skip);
}
