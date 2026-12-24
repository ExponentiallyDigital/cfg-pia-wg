// A watchdog run whose `nvram get` never answers is ended, and says so in the router's log (ID-1095). On stock
// the 14:05 run of 2026-12-23 was still waiting on `nvram get wgc1_dns` 11 hours later, with nothing logged or
// emailed. The script is run for real against the fake router, whose `nvram` stops dead on one key.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  setUp(() {
    if (shell == null) return;
    h = WatchdogHarness.create(shell: shell)!;
    h.environment['CFG_NVRAM_WAIT'] = '4';
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  void hang(String key) => File('${h.state.path}/nvram_hang').writeAsStringSync(key);
  Iterable<String> ended() => h.syslog.where((l) => l.contains("did not answer 'nvram get' within 4 seconds"));

  // `wgc1_enable` is read on the script's own line, and `wgc1_dns` inside a command substitution: the two ways
  // a run can be left waiting.
  for (final key in ['wgc1_enable', 'wgc1_dns']) {
    test('a run whose nvram get $key never answers ends, and says so', () async {
      hang(key);
      final r = await h.run().timeout(const Duration(seconds: 90), onTimeout: () => fail('the run never ended'));
      expect(ended(), hasLength(1), reason: '${h.syslog}\n${r.stdout}${r.stderr}');
      expect(r.exitCode, isNot(0));
      expect(h.log.any((l) => l.contains("did not answer 'nvram get'")), isTrue);
      expect(h.nvramWrites, isEmpty, reason: 'nothing is changed on an answer that never came');
    }, skip: skip);
  }

  test('a run that is answered says nothing of it', () async {
    final r = await h.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(ended(), isEmpty);
  }, skip: skip);
}
