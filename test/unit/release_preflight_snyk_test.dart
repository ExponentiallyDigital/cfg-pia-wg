// test/unit/release_preflight_snyk_test.dart - the preflight's Snyk scan (ID-1010).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../release_scripts_harness.dart';

void main() {
  releaseTests('release-preflight.sh, the Snyk scan (ID-1010)', () {
    Future<String> check({String extraEnv = ''}) => run(preflight, '110 dev', extraEnv: extraEnv);
    int scans() => File(state('snyk_calls')).existsSync() ? File(state('snyk_calls')).readAsLinesSync().length : 0;

    /// Puts [text] in the work tree at [path] and commits it as part of the release.
    Future<void> commitFile(String path, String text) async {
      File('${root.path}/work/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      await commitRelease();
    }

    test('a release that changes no code is not scanned', () async {
      await commitRelease();
      final out = await check();
      expect(out, contains('ok:   no code changed since v0.8.1, so no Snyk scan was run'), reason: out);
      expect(scans(), 0);
    });

    test('the known findings pass, and only the committed files are scanned', () async {
      await commitFile('lib/a.dart', 'void a() {}\n');
      File('${root.path}/work/private.md').writeAsStringSync('never uploaded\n');
      setState('snyk_out', sarif([('python/PT', 'scripts/a.py')]));
      setState('snyk_exit', '1');
      final out = await check();
      expect(out, contains('ok:   Snyk found nothing new'), reason: out);
      expect(out, contains('PREFLIGHT PASSED'), reason: out);
      expect(scans(), 1);
      final saw = File(state('snyk_saw')).readAsLinesSync();
      expect(saw, contains('lib/a.dart'));
      expect(saw, isNot(contains('private.md')));
    });

    test('a finding that is not known fails it, naming the type and file', () async {
      await commitFile('lib/a.dart', 'void a() {}\n');
      setState('snyk_out', sarif([('dart/PT', 'lib/a.dart')]));
      setState('snyk_exit', '1');
      final out = await check();
      expect(out, contains('FAIL: Snyk found something new: 1 dart/PT lib/a.dart'), reason: out);
      expect(out, contains('exit=1'));
    });

    test('one more of a known type in a known file fails it', () async {
      await commitFile('scripts/a.py', 'x = 1\n');
      setState('snyk_out', sarif([('python/PT', 'scripts/a.py'), ('python/PT', 'scripts/a.py')]));
      setState('snyk_exit', '1');
      expect(await check(), contains('FAIL: Snyk found something new: 1 python/PT scripts/a.py'));
    });

    test('the same code is scanned once, however often the preflight runs', () async {
      await commitFile('lib/a.dart', 'void a() {}\n');
      await check();
      await commitFile('notes.md', 'a later commit that changes no code\n');
      final out = await check();
      expect(out, contains('ok:   Snyk found nothing new'), reason: out);
      expect(out, contains('saved result'), reason: out);
      expect(scans(), 1);
      await commitFile('lib/a.dart', 'void a() { a(); }\n');
      await check();
      expect(scans(), 2);
    });

    test('a scan that cannot run is skipped with its reason, and is tried again next time', () async {
      await commitFile('lib/a.dart', 'void a() {}\n');
      setState('snyk_out', 'ERROR Authentication error (SNYK-0005)\n');
      setState('snyk_exit', '2');
      final out = await check();
      expect(out, contains('skip: Snyk could not scan (exit 2): ERROR Authentication error'), reason: out);
      expect(out, contains('PREFLIGHT PASSED'), reason: out);
      await check();
      expect(scans(), 2, reason: 'a failure is not saved as a result');
    });

    test('no Snyk tool is a skip, not a failure', () async {
      await commitFile('lib/a.dart', 'void a() {}\n');
      final out = await check(extraEnv: 'SNYK_BIN=/nowhere/snyk; export SNYK_BIN');
      expect(out, contains('skip: the Snyk tool was not found'), reason: out);
      expect(out, contains('PREFLIGHT PASSED'), reason: out);
    });

    test('the known list in the repository names files that exist, and holds 35 findings', () {
      final entries = File('scripts/snyk-known.txt')
          .readAsLinesSync()
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .map((l) => l.split(RegExp(r'\s+')))
          .toList();
      for (final e in entries) {
        expect(File(e[2]).existsSync(), isTrue, reason: e[2]);
        expect(e, contains('#'), reason: 'each entry says why it is a false alarm: ${e[2]}');
      }
      expect(entries.fold<int>(0, (n, e) => n + int.parse(e[0])), 35);
    });
  });
}
