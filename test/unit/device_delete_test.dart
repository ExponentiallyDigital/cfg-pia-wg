// test/unit/device_delete_test.dart - deleting a stale device record over SSH (ID-971).
//
// The command is run against fixture files under the project's shell harness, with `pidof`, `kill` and `sleep` as shell functions that
// model a scanner that stops on SIGTERM, one that needs SIGKILL, and one that never stops. That is GNU `sed` in dash or bash, not the
// router's BusyBox: only the router run of 2026-12-20 (ARCHITECTURE 6.11) proves BusyBox, and TESTING.md's DEV-29 repeats it.
//
// MACs are invented - see test/unit/no_lan_identifiers_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/device_delete.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

const _a = '11:22:33:44:55:01', _b = '11:22:33:44:55:02', _c = '11:22:33:44:55:03', _d = '11:22:33:44:55:04';

String _record(String mac, String name) => '"$mac":{"mac":"$mac","name":"$name","vendor":"v","type":9,"online":0,"wireless":2}';

final String _inventory = '{${[_record(_a, 'one'), _record(_b, 'two'), _record(_c, 'three'), _record(_d, 'four')].join(',')}}';

// The cache has its own fields, a ClientAPILevel, and a maclist of the devices that are on, which holds _a and _c here.
final String _cache = '{"maclist":["$_a","$_b","$_c"],"ClientAPILevel":"5",'
    '${[_record(_a, 'one'), _record(_b, 'two'), _record(_c, 'three'), _record(_d, 'four')].join(',')}}';

void main() {
  group('the answer', () {
    test('is read from the last RESULT line', () {
      final done = parseDeleteResult('noise\nRESULT done inv=2 cache=1 stopped=term\n');
      expect(done.outcome, DeleteOutcome.done);
      expect((done.inInventory, done.inCache, done.stopped, done.scannerStopped), (2, 1, 'term', true));
      expect(parseDeleteResult('RESULT done inv=0 cache=0 stopped=none').scannerStopped, isFalse);
      expect(parseDeleteResult('RESULT nofile').outcome, DeleteOutcome.nofile);
      expect(parseDeleteResult('RESULT stuck').outcome, DeleteOutcome.stuck);
    });

    test('a refusal, or no answer at all, is a refusal that says what came back', () {
      final refused = parseDeleteResult('RESULT refused inventory before=4 after=4 present=1');
      expect(refused.outcome, DeleteOutcome.refused);
      expect(refused.detail, contains('before=4'));
      expect(parseDeleteResult('sh: bad\n').outcome, DeleteOutcome.refused);
      expect(parseDeleteResult('').detail, contains('no answer'));
    });
  });

  group('the command is built only from MACs', () {
    test('a MAC that is not one, or none at all, is refused before anything is sent', () {
      expect(() => buildDeleteRecordsCommand(['11:22:33:44:55:01; rm -rf /']), throwsArgumentError);
      expect(() => buildDeleteRecordsCommand(['not a mac']), throwsArgumentError);
      expect(() => buildDeleteRecordsCommand([]), throwsArgumentError);
    });

    test('a MAC is taken in any case, and written in the sed program in upper case', () {
      final lines = deleteSedLines(['AA:BB:CC:DD:EE:FF'], inventory: true);
      expect(lines, hasLength(3));
      expect(lines.first, 's/"AA:BB:CC:DD:EE:FF":{[^}]*},//');
      expect(deleteSedLines(['AA:BB:CC:DD:EE:FF'], inventory: false), hasLength(6), reason: 'the cache has its maclist as well');
      expect(buildDeleteRecordsCommand(['aa:bb:cc:dd:ee:ff']), contains('MACS="AA:BB:CC:DD:EE:FF"'));
    });

    test('stops the scanner with SIGTERM first, and swaps the file only after it has gone', () {
      final c = buildDeleteRecordsCommand([_a]);
      expect(c.indexOf('kill \$P;'), lessThan(c.indexOf('kill -9 \$P')));
      expect(c.indexOf('kill -9 \$P'), lessThan(c.indexOf('mv "\$D/nmp_cl_json.js.new" "\$INV"')));
      expect(c, contains('chmod 644'));
      expect(c, isNot(contains('networkmap >')), reason: 'nothing starts the scanner by hand');
    });
  });

  group('run on fixture files', () {
    final shell = findShell();
    late Directory dir;
    late String r, inv, cache, work;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('devdel_');
      r = shPath(dir.path);
      inv = '$r/nmp_cl_json.js';
      cache = '$r/nmp_cache.js';
      work = '$r/work';
      Directory('${dir.path}/state').createSync();
      File('${dir.path}/nmp_cl_json.js').writeAsStringSync(_inventory);
      File('${dir.path}/nmp_cache.js').writeAsStringSync(_cache);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// Runs the command with [scanner] one of `term` (any signal stops it), `ignore` (only SIGKILL does), `never` or `absent`.
    Future<String> run(List<String> macs, {String scanner = 'term', String? command}) async {
      // `kill`, `pidof` and `sleep` are functions, which beat the shell's builtins and the PATH. `kill` writes how many records the
      // inventory held at that moment, so the test can see the file was still the old one when the scanner was stopped.
      final preamble = 'S=$r/state; SCANNER=$scanner; [ "\$SCANNER" = absent ] || echo 4242 > "\$S/pid"\n'
          'pidof() { [ -f "\$S/pid" ] && cat "\$S/pid"; return 0; }\n'
          'kill() { echo "kill \$* inv=\$(grep -o \'"mac":"\' $inv | wc -l)" >> "\$S/calls";\n'
          '  case "\$SCANNER" in term) rm -f "\$S/pid";; ignore) [ "\$1" = -9 ] && rm -f "\$S/pid";; esac; return 0; }\n'
          'sleep() { return 0; }\n';
      final script = '$preamble${command ?? buildDeleteRecordsCommand(macs, inventory: inv, cache: cache, workDir: work)}\n';
      File('${dir.path}/t.sh').writeAsStringSync(script);
      final res = await runSh(shell!, ['${dir.path}/t.sh']);
      return '${res.stdout}${res.stderr}';
    }

    Map<String, dynamic> inventoryNow() => jsonDecode(File('${dir.path}/nmp_cl_json.js').readAsStringSync()) as Map<String, dynamic>;
    Map<String, dynamic> cacheNow() => jsonDecode(File('${dir.path}/nmp_cache.js').readAsStringSync()) as Map<String, dynamic>;
    List<String> calls() {
      final f = File('${dir.path}/state/calls');
      return f.existsSync() ? f.readAsLinesSync() : [];
    }

    test('removes a record from both files and leaves every other record, the maclist and the level untouched', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final out = await run([_b]);
      expect(out, contains('RESULT done inv=1 cache=1 stopped=term'));
      expect(inventoryNow().keys, [_a, _c, _d]);
      final cache = cacheNow();
      expect(cache.keys, ['maclist', 'ClientAPILevel', _a, _c, _d]);
      expect(cache['maclist'], [_a, _c]);
      expect(cache['ClientAPILevel'], '5');
      expect((inventoryNow()[_c] as Map)['name'], 'three');
    });

    test('works for the first record, the last, and one that is in the maclist at its end', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      await run([_a, _d, _c]);
      expect(inventoryNow().keys, [_b]);
      expect(cacheNow()['maclist'], [_b]);
      expect(cacheNow().keys, ['maclist', 'ClientAPILevel', _b]);
    });

    test('deletes the only record left, leaving an empty object and an empty list', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      File('${dir.path}/nmp_cl_json.js').writeAsStringSync('{${_record(_a, 'one')}}');
      File('${dir.path}/nmp_cache.js').writeAsStringSync('{"maclist":["$_a"],"ClientAPILevel":"5",${_record(_a, 'one')}}');
      await run([_a]);
      expect(inventoryNow(), isEmpty);
      expect(cacheNow()['maclist'], isEmpty);
    });

    test('stops the scanner with SIGTERM while the file is still the old one, and swaps it only afterwards', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      await run([_b]);
      expect(calls(), ['kill 4242 inv=4'], reason: 'one SIGTERM, and the inventory still held its 4 records at that moment');
      expect(inventoryNow(), hasLength(3));
    });

    test('a scanner that ignores SIGTERM is stopped with SIGKILL after the wait, and says so', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final out = await run([_b], scanner: 'ignore');
      expect(out, contains('stopped=kill'));
      expect(calls(), ['kill 4242 inv=4', 'kill -9 4242 inv=4']);
      expect(inventoryNow(), hasLength(3));
    });

    test('a scanner that will not stop changes nothing and says stuck', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final out = await run([_b], scanner: 'never');
      expect(out, contains('RESULT stuck'));
      expect(inventoryNow(), hasLength(4), reason: 'the file was never swapped');
      expect(cacheNow().keys, contains(_b));
      expect(Directory('${dir.path}/work').listSync().where((f) => f.path.endsWith('.new') || f.path.endsWith('.sed')), isEmpty,
          reason: 'its working files are cleaned up');
    });

    test('no scanner running: the files are changed and nothing is killed', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final out = await run([_b], scanner: 'absent');
      expect(out, contains('RESULT done inv=1 cache=1 stopped=none'));
      expect(calls(), isEmpty);
      expect(inventoryNow(), hasLength(3));
    });

    test('a record in neither file, a name only, restarts nothing and changes neither file', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final before = (File('${dir.path}/nmp_cl_json.js').readAsStringSync(), File('${dir.path}/nmp_cache.js').readAsStringSync());
      final out = await run(['11:22:33:44:55:99']);
      expect(out, contains('RESULT done inv=0 cache=0 stopped=none'));
      expect(calls(), isEmpty, reason: 'a record the scanner does not hold costs no restart');
      expect((File('${dir.path}/nmp_cl_json.js').readAsStringSync(), File('${dir.path}/nmp_cache.js').readAsStringSync()), before);
    });

    test('a record only the cache holds is taken from the cache and the scanner is left alone', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      File('${dir.path}/nmp_cl_json.js').writeAsStringSync('{${_record(_a, 'one')}}');
      final out = await run([_b]);
      expect(out, contains('RESULT done inv=0 cache=1 stopped=none'));
      expect(calls(), isEmpty);
      expect(cacheNow().keys, isNot(contains(_b)));
    });

    test('with no inventory file there is nothing to do and the answer says so', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      File('${dir.path}/nmp_cl_json.js').deleteSync();
      expect(await run([_b]), contains('RESULT nofile'));
      expect(calls(), isEmpty);
    });

    test('a file the sed cannot read as flat records is refused, and neither file nor the scanner is touched', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      // A value holding a brace and the text "mac":" ends the sed's match early, so the count after is wrong.
      final odd = '{"$_a":{"mac":"$_a","name":"x}\\"mac\\":\\"y"},${_record(_b, 'two')}}';
      File('${dir.path}/nmp_cl_json.js').writeAsStringSync(odd);
      final out = await run([_a]);
      expect(out, contains('RESULT refused'));
      expect(File('${dir.path}/nmp_cl_json.js').readAsStringSync(), odd);
      expect(calls(), isEmpty, reason: 'refused before the scanner was stopped');
    });

    test('the swapped file is mode 644 and the work folder is left with nothing in it', () async {
      if (shell == null || Platform.isWindows) return markTestSkipped('file modes are the router\'s, not this machine\'s');
      await run([_b]);
      final mode = Process.runSync('stat', ['-c', '%a', '${dir.path}/nmp_cl_json.js']).stdout.toString().trim();
      expect(mode, '644');
      expect(Directory('${dir.path}/work').listSync(), isEmpty);
    });
  });
}
