// lib/router_script_integrity.dart: the write beside, then rename (ID-482); what the app reads of the
// scripts on the router (ID-486); and the check at the first connection that replaces what is
// damaged or older (ID-487).

import 'dart:async';
import 'dart:math';

import 'package:cfg_pia_wg/fail_closed_guard.dart' show kGuardFingerprint;
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/script_fingerprint.dart';
import 'package:cfg_pia_wg/merlin_guard.dart' show kMerlinGuardScript;
import 'package:cfg_pia_wg/router_log_paging.dart';
import 'package:cfg_pia_wg/router_script_integrity.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

const String kPath = '/jffs/cfg-pia-wg/watchdog_wgc5.sh';

/// About 12 KB: three pieces, with MARK-C3 in the third.
final String kBody = [
  for (var i = 0; i < 300; i++) i == 220 ? 'echo MARK-C3' : 'echo line $i ${'x' * 30}',
  '# end of watchdog_wgc5.sh',
].join('\n');

Future<String> _read(RecordingSSHClient c, String cmd) async => String.fromCharCodes(await c.run(cmd)).trim();

Future<int> write(RecordingSSHClient c, {String body = '', int seed = 1}) => writeRouterFile(
      path: kPath,
      body: body.isEmpty ? kBody : body,
      what: 'watchdog script',
      mode: '700',
      run: (cmd) async {
        final r = await c.runWithResult(cmd);
        if (r.exitCode != 0) throw Exception(String.fromCharCodes(r.stderr));
        return String.fromCharCodes(r.stdout).trim();
      },
      read: (cmd) => _read(c, cmd),
      options: WriteOptions(random: Random(seed)),
    );

void main() {
  group('writing a file beside the live one, then renaming it over (ID-482)', () {
    test('a write that works ends with the new file in place and nothing left beside it', () async {
      final c = RecordingSSHClient()..files[kPath] = StringBuffer('old\n');
      final size = await write(c);
      expect(c.files[kPath].toString(), '$kBody\n');
      expect(size, writtenByteCount(kBody));
      expect(c.files.keys.where((k) => k.contains('.new.')), isEmpty);
      final move = c.commands.firstWhere((x) => x.contains('mv -f'));
      expect(move, matches(RegExp(r"^chmod 700 '/jffs/cfg-pia-wg/watchdog_wgc5\.sh\.new\.[0-9a-f]{8}' && mv -f '\S+' '/jffs/cfg-pia-wg/watchdog_wgc5\.sh'$")));
      expect(c.commands.where((x) => x.startsWith('cat ')).every((x) => x.contains('.new.')), isTrue,
          reason: 'no piece is ever written to the live file');
      expect(c.commands.last, "rm -f '$kPath'.new.*", reason: 'leftovers of failed writes go once this one is in place');
    });

    test('a connection that fails part-way leaves the live file as it was, and says so', () async {
      final c = RecordingSSHClient(throwOn: ['MARK-C3'])..files[kPath] = StringBuffer('old\n');
      await expectLater(
          write(c),
          throwsA(predicate((e) =>
              e.toString().contains('failed part-way') && e.toString().contains('The router kept the watchdog script it had'))));
      expect(c.files[kPath].toString(), 'old\n', reason: 'the 2026-10-29 failure, now harmless');
      expect(c.commands.any((x) => x.contains('mv -f')), isFalse);
      expect(c.commands.any((x) => RegExp(r"^rm -f '\S+\.new\.[0-9a-f]{8}'$").hasMatch(x)), isTrue, reason: 'its pieces are removed');
    });

    test('a connection that is gone for good still gives the reason, not the failed tidy-up', () async {
      // MARK-C3 fails the third piece; every command after it fails as well, as a dropped router does.
      var gone = false;
      final c = RecordingSSHClient(responder: (cmd) {
        if (gone || cmd.contains('MARK-C3')) {
          gone = true;
          throw Exception('Connection closed');
        }
        return '';
      })
        ..files[kPath] = StringBuffer('old\n');
      await expectLater(
          write(c),
          throwsA(predicate((e) =>
              e.toString().contains('failed part-way') && e.toString().contains('The router kept the watchdog script it had'))));
      expect(c.files[kPath].toString(), 'old\n');
    });

    test('a connection that goes silent, as when Wi-Fi goes off, holds the write up for a bounded time', () async {
      // From the third piece on, nothing ever answers: no error, no reply.
      var silent = false;
      Future<String> hangOrAnswer(String cmd) {
        if (silent || cmd.contains('MARK-C3')) {
          silent = true;
          return Completer<String>().future;
        }
        return Future.value('');
      }

      final watch = Stopwatch()..start();
      await expectLater(
          writeRouterFile(
            path: kPath,
            body: kBody,
            what: 'watchdog script',
            mode: '700',
            run: hangOrAnswer,
            read: hangOrAnswer,
            options: const WriteOptions(chunkTimeout: Duration(milliseconds: 300), tidyTimeout: Duration(milliseconds: 300)),
          ),
          throwsA(predicate((e) => e.toString().contains('longer than') && e.toString().contains('The router kept'))));
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('control: the old write, straight over the live file, left it cut short', () async {
      // What heredocWriteCommands alone did before ID-482, to show the test above can tell.
      final c = RecordingSSHClient(throwOn: ['MARK-C3'])..files[kPath] = StringBuffer('old\n');
      try {
        for (final cmd in heredocWriteCommands(kPath, kBody)) {
          await c.run(cmd);
        }
      } catch (_) {}
      expect(c.files[kPath].toString(), isNot('old\n'));
      expect(c.files[kPath].toString().length, lessThan(kBody.length));
    });

    test('a file that arrives short, long or with another last line is never put in place', () async {
      for (final answer in [
        (String cmd) => cmd.startsWith('wc -c') && cmd.contains('.new.') ? '7940' : null,
        (String cmd) => cmd.startsWith('wc -c') && cmd.contains('.new.') ? '99999' : null,
        (String cmd) => cmd.startsWith('tail -n 1') ? 'echo line 3' : null,
      ]) {
        final c = RecordingSSHClient(responder: (cmd) => answer(cmd) ?? '')..files[kPath] = StringBuffer('old\n');
        await expectLater(write(c), throwsA(predicate((e) => e.toString().contains('The router kept'))));
        expect(c.files[kPath].toString(), 'old\n');
        expect(c.commands.any((x) => x.contains('mv -f')), isFalse);
      }
    });

    test('two writes go to different temporary files', () {
      expect(tempWritePath(kPath, Random(1)), isNot(tempWritePath(kPath, Random(2))));
      expect(tempWritePath(kPath), matches(RegExp(r'\.new\.[0-9a-f]{8}$')));
    });
  });

  group('what the app reads of the scripts (ID-486)', () {
    final saved = appVersionLabel;
    setUp(() => appVersionLabel = 'v0.8.184 build 554');
    tearDown(() => appVersionLabel = saved);

    String header(String name, String version) => '# $name - auto-generated by cfg-pia-wg $version; *do* *not* edit.';

    test('a whole script, a damaged one, an older one and a missing one', () {
      final h = parseScriptHealth([
        'wgc1|1|1|49000|${header('watchdog_wgc1.sh', 'v0.8.184 build 554')}|# end of watchdog_wgc1.sh',
        'wgc2|1|1|7940|${header('watchdog_wgc2.sh', 'v0.8.184 build 554')}|else',
        'wgc3|1|1|48994|${header('watchdog_wgc3.sh', 'v0.8.183 build 553')}|exit 0',
        'wgc4|1|0|0||',
        'wgc5|1|1|49000|${header('watchdog_wgc5.sh', 'v0.8.190 build 560')}|# end of watchdog_wgc5.sh',
        'guard|0|1|16475|# guard.sh - auto-generated by cfg-pia-wg; *do* *not* edit.|exit 0',
        'fault|2|1793000000|watchdog_wgc2.sh is damaged (7940 bytes, and its last line is missing)',
      ].join('\n'));
      final by = {for (final s in h.watchdogs) s.slot: s};
      expect(by[1]!.damaged || by[1]!.needsUpdate, isFalse);
      expect(by[2]!.damaged, isTrue);
      expect(by[2]!.problem, 'ERROR: watchdog_wgc2.sh on the router is damaged (7940 bytes, and its last line is missing), so that watchdog is not running.');
      expect(by[3]!.damaged, isFalse, reason: 'build 553 had no end line: out of date, not damaged');
      expect(by[3]!.olderThanApp, isTrue);
      expect(by[4]!.missing && by[4]!.damaged, isTrue);
      expect(by[4]!.problem, contains("wgc4's watchdog is scheduled, but its script watchdog_wgc4.sh is missing"));
      expect(by[5]!.newerThanApp, isTrue);
      expect(by[5]!.needsUpdate, isFalse, reason: 'never replaced only for being newer');
      expect(h.guard!.version, isNull);
      expect(h.guard!.olderThanApp, isTrue, reason: 'a guard with no version is from before 554');
      expect(h.guard!.damaged, isFalse);
      expect(h.faults.single.slot, 2);
      expect(h.faults.single.message, startsWith('watchdog_wgc2.sh is damaged'));
      expect(h.damaged.map((s) => s.fileName), ['watchdog_wgc2.sh', 'watchdog_wgc4.sh']);
    });

    test('each problem is red in the router log as well as the app log', () {
      final s = parseScriptHealth('wgc2|1|1|7940|${header('watchdog_wgc2.sh', 'v0.8.184 build 554')}|else').watchdogs.single;
      expect(isRouterLogError('Oct 29 15:10:00 cfg-pia-wg: ${s.problem}'), isTrue);
    });

    test('the read is one round trip, and names every script and fault file', () {
      expect(kScriptHealthCommand, contains('/jffs/cfg-pia-wg/watchdog_wgc\$S.sh'));
      expect(kScriptHealthCommand, contains('/jffs/cfg-pia-wg/guard.sh'));
      expect(kScriptHealthCommand, contains('/tmp/watchdog_lastfault_wgc\$S'));
      expect(kScriptHealthCommand, contains('tail -n 1'));
    });
  });

  group("the widget's read (ID-488)", () {
    String head(int slot, int build) => '# watchdog_wgc$slot.sh - auto-generated by cfg-pia-wg v0.8.$build build $build; *do* *not* edit.';
    const cron = '*/5 * * * * /jffs/cfg-pia-wg/watchdog_wgc1.sh #watchdog_wgc1#\n'
        '*/5 * * * * /jffs/cfg-pia-wg/watchdog_wgc3.sh #watchdog_wgc3#\n'
        '*/5 * * * * /jffs/cfg-pia-wg/watchdog_wgc5.sh #watchdog_wgc5#\n'
        '0 0 * * * mv /tmp/watchdog_wgc5.log /tmp/watchdog_wgc5.log.old #watchdog_log_rotate_wgc5#';

    test('a damaged script and a missing one are broken; a whole one and an older one are not', () {
      final out = [
        head(1, 554), '# end of watchdog_wgc1.sh', // whole
        head(5, 554), 'else', // cut short
        head(2, 553), 'exit 0', // older, and not scheduled
      ].join('\n');
      expect(brokenWatchdogSlots(cronList: cron, headsAndTails: out), {5, 3}, reason: 'wgc3 is scheduled with no script');
    });

    test('a key made before this build reads nothing here, and nothing is called broken', () {
      expect(brokenWatchdogSlots(cronList: '', headsAndTails: ''), isEmpty);
    });

    test('the read needs no double quotes, for the key restriction it is part of', () {
      expect(kWatchdogHeadsAndTailsCommand, isNot(contains('"')));
    });
  });

  group('the check at the first connection (ID-487)', () {
    final saved = appVersionLabel;
    setUp(() {
      appVersionLabel = 'v0.8.184 build 554';
      clearKeptRouterLog();
    });
    tearDown(() => appVersionLabel = saved);

    RecordingSSHClient router(String health) => RecordingSSHClient(responder: (cmd) {
          if (cmd == 'nvram get 3rd-party') return '';
          if (cmd == kScriptHealthCommand) return health;
          return '';
        });

    final damaged = 'wgc5|1|1|7940|# watchdog_wgc5.sh - auto-generated by cfg-pia-wg v0.8.184 build 554; *do* *not* edit.|else';
    final older = 'wgc1|1|1|48994|# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.183 build 553; *do* *not* edit.|exit 0';
    final newer = 'wgc3|1|1|49000|# watchdog_wgc3.sh - auto-generated by cfg-pia-wg v0.8.190 build 560; *do* *not* edit.|# end of watchdog_wgc3.sh';

    test('a paid version replaces the damaged and the older, never the newer, and logs it', () async {
      useStock();
      final c = router([damaged, older, newer].join('\n'));
      final logs = <(String, bool)>[];
      final r = await checkRouterScripts(c, canUpdate: true, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logs.add((m, isError)));
      expect(r.updated, ['watchdog_wgc1.sh', 'watchdog_wgc5.sh']);
      expect(r.unfixed, isEmpty);
      expect(c.files.keys, containsAll([watchdogScriptPath(1), watchdogScriptPath(5)]));
      expect(c.files.containsKey(watchdogScriptPath(3)), isFalse);
      expect(logs.where((l) => l.$2).map((l) => l.$1), contains(startsWith('ERROR: watchdog_wgc5.sh on the router is damaged')));
      expect(c.commands.any((x) => x.startsWith('logger') && x.contains('ERROR: watchdog_wgc5.sh on the router is damaged')), isTrue);
      expect(c.commands.any((x) => x.startsWith('logger') && x.contains('Watchdog script updated automatically to v0.8.184 build 554')), isTrue);
    });

    test('an unpaid version reports, writes nothing, and leaves the damage for the banner', () async {
      useStock();
      final c = router([damaged, older].join('\n'));
      final r = await checkRouterScripts(c, canUpdate: false);
      expect(r.updated, isEmpty);
      expect(r.unfixed.single, startsWith('watchdog_wgc5.sh on the router is damaged'));
      expect(c.commands.any((x) => x.startsWith('cat ')), isFalse);
    });

    // ID-1170: a refunded purchase leaves a watchdog on the router that no fix reaches, and nothing said so.
    test('an unpaid version says in both logs what is out of date, and updates nothing', () async {
      useStock();
      final c = router([older, 'guard|0|1|16475|# guard.sh - auto-generated by cfg-pia-wg; *do* *not* edit.|exit 0'].join('\n'));
      final logs = <String>[];
      final r = await checkRouterScripts(c, canUpdate: false, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logs.add(m));
      const said = 'watchdog_wgc1.sh, guard.sh';
      expect(logs.where((l) => l.contains(said)), hasLength(1));
      expect(c.commands.any((x) => x.startsWith('logger') && x.contains(said)), isTrue);
      expect(r.updated, isEmpty);
      expect(r.unfixed, isEmpty, reason: 'the logs only: no banner');
      expect(c.files, isEmpty);
    });

    test('a guard from before this build is brought up to date on stock', () async {
      useStock();
      final c = router('guard|0|1|16475|# guard.sh - auto-generated by cfg-pia-wg; *do* *not* edit.|exit 0');
      final r = await checkRouterScripts(c, canUpdate: true);
      expect(r.updated, ['guard.sh']);
      expect(c.files.containsKey('/jffs/cfg-pia-wg/guard.sh'), isTrue);
    });

    // ID-930: cut short, guard.sh blocks the pinned devices after a reboot, and the app says so as it replaces it.
    group('a damaged guard.sh that is replaced (ID-930)', () {
      const cut = 'guard|0|1|7940|# guard.sh - auto-generated by cfg-pia-wg v0.8.184 build 554; *do* *not* edit.|else';
      Future<(List<String>, List<String>)> said(String rules, {String health = cut}) async {
        useStock();
        final base = router(health);
        final c = RecordingSSHClient(responder: (cmd) => cmd == 'ip rule show' ? rules : base.responder!(cmd))..guardHolds = false;
        final logs = <String>[];
        await checkRouterScripts(c, canUpdate: true, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logs.add(m));
        bool ours(String x) => x.contains('was damaged and has been replaced');
        return (logs.where(ours).toList(), c.commands.where((x) => x.startsWith('logger') && ours(x)).toList());
      }

      test('says the devices were blocked when they were, in both logs', () async {
        final (app, routerLog) = await said('91:\tfrom 192.0.2.50 blackhole');
        expect(app, ["The guard's script on the router was damaged and has been replaced. Assigned devices were blocked until now."]);
        expect(routerLog.single, contains('Assigned devices were blocked until now.'));
      });

      test('and does not when their tunnel rules were still there', () async {
        final (app, routerLog) = await said('90:\tfrom 192.0.2.50 lookup 201\n91:\tfrom 192.0.2.50 blackhole');
        expect(app, ["The guard's script on the router was damaged and has been replaced."]);
        expect(routerLog, hasLength(1));
      });

      test('a guard that is only old is not called damaged', () async {
        final (app, _) = await said('', health: 'guard|0|1|16475|# guard.sh - auto-generated by cfg-pia-wg; *do* *not* edit.|exit 0');
        expect(app, isEmpty);
      });
    });

    // ID-934: stock brings the app's scripts back after a restart only while Download Master is enabled.
    group('Download Master (ID-934)', () {
      Future<(List<String>, List<String>, List<String>)> check(String answer, {bool paid = true, bool merlin = false}) async {
        merlin ? useMerlin() : useStock();
        final c = RecordingSSHClient(responder: (cmd) {
          if (cmd == 'nvram get 3rd-party') return merlin ? 'merlin' : '';
          if (cmd == kDownloadMasterCommand) return answer;
          return '';
        });
        final logs = <String>[];
        final r = await checkRouterScripts(c,
            canUpdate: paid, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => isWarning ? logs.add(m) : null);
        return (r.unfixed, logs, c.commands.where((x) => x.startsWith('logger') && x.contains('Download Master')).toList());
      }

      const off = "Download Master is switched off on the router, so the guard and the watchdogs won't come back after a restart. "
          'Switch it on in USB Application.';

      for (final paid in [true, false]) {
        test('switched off is a warning on the menu and in both logs${paid ? '' : ', in a free version too'}', () async {
          final (banner, app, routerLog) = await check('@@DM no', paid: paid);
          expect(banner, [off]);
          expect(app, [off]);
          expect(routerLog, hasLength(1));
        });
      }

      test('enabled says nothing, and nor does a router where nothing depends on it', () async {
        for (final answer in ['@@DM yes', '']) {
          final (banner, app, routerLog) = await check(answer);
          expect([...banner, ...app, ...routerLog], isEmpty, reason: '"$answer"');
        }
      });

      // ID-1172: with the stick out the folder is gone, so the command printed nothing and the app said nothing.
      for (final paid in [true, false]) {
        test('a missing stick is said in red in both logs, and the guard is run again${paid ? '' : ', unpaid too'}', () async {
          useStock();
          final c = RecordingSSHClient(responder: (cmd) => cmd == kDownloadMasterCommand ? '@@DM missing' : '');
          final red = <String>[];
          await checkRouterScripts(c,
              canUpdate: paid, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => isError ? red.add(m) : null);
          expect(red.single, startsWith('The Download Master folder is missing.'));
          expect(c.commands.any((x) => x.startsWith('logger') && x.contains("ERROR: The Download Master folder")), isTrue);
          expect(c.commands, contains(kRunGuardCommand));
          expect(c.files, isEmpty, reason: 'the guard that is there is run, not replaced');
        });
      }

      test('the command asks whether the folder is there only when something depends on it', () {
        expect(kDownloadMasterCommand, contains('echo "@@DM missing"'));
        expect(kDownloadMasterCommand, startsWith('{ '));
      });

      test('anything but exactly yes is said as it was read', () async {
        for (final value in ['', 'YES please', 'unknown']) {
          final (banner, _, _) = await check('@@DM $value');
          expect(banner.single, startsWith("Download Master's setting on the router reads '$value' where 'yes' was expected"));
        }
      });

      test('Merlin has no need of it and is not asked', () async {
        final (banner, _, _) = await check('@@DM no', merlin: true);
        expect(banner, isEmpty);
      });
    });

    // ID-839: on 2026-12-11 the router kept the guard an earlier binary of build 607 wrote on 2026-12-03, without ID-823's
    // record, because the check read the build alone and both binaries were build 607.
    group('within this build, by the fingerprint of its code (ID-839)', () {
      String guardLine(String tail) =>
          'guard|0|1|26696|# guard.sh - auto-generated by cfg-pia-wg v0.8.184 build 554; *do* *not* edit.$tail|# end of guard.sh';
      String watchdogLine(int slot, String build, String tail) =>
          'wgc$slot|1|1|62047|# watchdog_wgc$slot.sh - auto-generated by cfg-pia-wg $build; *do* *not* edit.$tail|# end of watchdog_wgc$slot.sh';

      test("this build's guard with no fingerprint, or another one, is replaced; with this binary's it is left", () async {
        useStock();
        for (final tail in ['', ' [00000000]']) {
          final c = router(guardLine(tail));
          expect((await checkRouterScripts(c, canUpdate: true)).updated, ['guard.sh'], reason: 'tail "$tail"');
        }
        final current = router(guardLine(' [$kGuardFingerprint]'));
        expect((await checkRouterScripts(current, canUpdate: true)).updated, isEmpty);
        expect(current.files, isEmpty);
      });

      test("this build's watchdog with another fingerprint is replaced, a newer build's never", () async {
        useStock();
        final fp = watchdogFingerprint(RouterFirmware.stock);
        final c = router([
          watchdogLine(1, 'v0.8.184 build 554', ' [00000000]'),
          watchdogLine(2, 'v0.8.184 build 554', ' [$fp]'),
          watchdogLine(3, 'v0.8.190 build 560', ' [00000000]'),
        ].join('\n'));
        expect((await checkRouterScripts(c, canUpdate: true)).updated, ['watchdog_wgc1.sh']);
      });

      // ID-1051: a slot whose emails are in Spanish holds the Spanish script, and is compared with that one's code.
      test('a slot set to Spanish keeps a Spanish script, and has an English one replaced', () async {
        useStock();
        final en = watchdogFingerprint(RouterFirmware.stock);
        final es = watchdogFingerprint(RouterFirmware.stock, language: 'es');
        final health = [
          watchdogLine(1, 'v0.8.184 build 554', ' [$es]'),
          watchdogLine(2, 'v0.8.184 build 554', ' [$en]'),
          watchdogLine(3, 'v0.8.184 build 554', ' [$en]'),
        ].join('\n');
        final c = RecordingSSHClient(responder: (cmd) {
          if (cmd == kScriptHealthCommand) return health;
          if (cmd == kEmailLanguagesCommand) return '@@LANG 1 es\n@@LANG 2 es\n@@LANG 3 en\n';
          return '';
        });
        expect((await checkRouterScripts(c, canUpdate: true)).updated, ['watchdog_wgc2.sh']);
      });

      test("the fingerprint is the code's, the same for every slot and setting, and it differs by firmware", () {
        final a = buildWatchdogScript(const WatchdogConfig(slotIndex: 1, primaryIp: '1.1.1.1', secondaryIp: '8.8.8.8'),
            firmware: RouterFirmware.stock);
        final b = buildWatchdogScript(
            const WatchdogConfig(
                slotIndex: 4, primaryIp: '9.9.9.9', secondaryIp: '1.0.0.1', dohUrl: 'https://dns.example/q', dohIp: '192.0.2.9'),
            firmware: RouterFirmware.stock);
        final fp = watchdogFingerprint(RouterFirmware.stock);
        expect(parseScriptFingerprint(a.split('\n')[1]), fp);
        expect(parseScriptFingerprint(b.split('\n')[1]), fp);
        expect(parseScriptVersion(a.split('\n')[1]), 'v0.8.184 build 554', reason: 'the version reads as it did');
        expect(watchdogFingerprint(RouterFirmware.merlin), isNot(fp));
        expect(a, isNot(contains('[__FP__]')));
      });

      test('a fingerprint is eight hex digits, changes with the text, and an old header has none', () {
        expect(scriptFingerprint('a'), matches(RegExp(r'^[0-9a-f]{8}$')));
        expect(scriptFingerprint('a'), scriptFingerprint('a'));
        expect(scriptFingerprint('a'), isNot(scriptFingerprint('b')));
        expect(parseScriptFingerprint('# guard.sh - auto-generated by cfg-pia-wg v0.8.184 build 554; *do* *not* edit.'), isNull);
        expect(parseScriptFingerprint('# guard.sh - auto-generated by cfg-pia-wg; *do* *not* edit. [0a1b2c3d]'), '0a1b2c3d');
      });
    });

    // ID-668: the Merlin guard is the app's too, and an app update has to bring it up to date even where there is
    // no watchdog script to carry it. The check read watchdog scripts and stock's guard.sh, and nothing else.
    group('the Merlin guard on its own', () {
      const guardPath = '/jffs/cfg-pia-wg/merlin-guard.sh';
      const oldGuard = '#!/bin/sh\n# merlin-guard.sh - auto-generated by cfg-pia-wg: an older build\nexit 0\n';

      RecordingSSHClient merlin({required String guardOnRouter, String health = ''}) => RecordingSSHClient(responder: (cmd) {
            if (cmd == 'nvram get 3rd-party') return 'merlin';
            if (cmd == kScriptHealthCommand) return health;
            if (cmd.startsWith("cat '$guardPath'")) return guardOnRouter;
            return '';
          });

      test('an old guard, with no watchdog script, is replaced, and the log says so', () async {
        useMerlin();
        final c = merlin(guardOnRouter: oldGuard);
        final r = await checkRouterScripts(c, canUpdate: true);
        expect(r.updated, ['merlin-guard.sh']);
        expect(c.files.containsKey(guardPath), isTrue, reason: 'the script was written');
        expect(c.commands.any((x) => x.startsWith('logger') && x.contains('merlin-guard.sh updated to v0.8.184 build 554')), isTrue);
      });

      test('a guard that is already this build\'s is left alone, and nothing is written', () async {
        useMerlin();
        final c = merlin(guardOnRouter: kMerlinGuardScript);
        final r = await checkRouterScripts(c, canUpdate: true);
        expect(r.updated, isEmpty);
        expect(c.files.containsKey(guardPath), isFalse);
      });

      test('a router with no guard is not given one here', () async {
        useMerlin();
        final c = merlin(guardOnRouter: '');
        final r = await checkRouterScripts(c, canUpdate: true);
        expect(r.updated, isEmpty);
        expect(c.files.containsKey(guardPath), isFalse);
        expect(c.commands.any((x) => x.contains('jffs2_scripts')), isFalse, reason: 'no hooks either');
      });

      test('an unpaid version writes nothing, and says the guard is out of date (ID-1170)', () async {
        useMerlin();
        final c = merlin(guardOnRouter: oldGuard);
        final r = await checkRouterScripts(c, canUpdate: false);
        expect(r.updated, isEmpty);
        expect(c.files.containsKey(guardPath), isFalse);
        expect(c.commands.any((x) => x.startsWith('logger') && x.contains('ERROR: merlin-guard.sh is not the current app version')), isTrue);
      });

      test('stock never looks for it', () async {
        useStock();
        final c = RecordingSSHClient(responder: (cmd) => cmd == kScriptHealthCommand ? '' : '');
        await checkRouterScripts(c, canUpdate: true);
        expect(c.commands.any((x) => x.contains('merlin-guard.sh')), isFalse);
      });

      test('with a watchdog script to update, that update carries the guard, and it is not done twice', () async {
        useMerlin();
        final c = merlin(
            guardOnRouter: oldGuard,
            health: 'wgc1|1|1|48994|# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.183 build 553; *do* *not* edit.|exit 0');
        final r = await checkRouterScripts(c, canUpdate: true);
        expect(r.updated, ['watchdog_wgc1.sh']);
        expect(c.files.containsKey(guardPath), isTrue, reason: 'the redeploy refreshed it');
      });

      // ID-700: Andrew saw two watchdog scripts updated and no line for the guard, which was already this build's.
      test('a watchdog update that finds the guard already this build\'s says so in both logs', () async {
        useMerlin();
        final c = merlin(
            guardOnRouter: kMerlinGuardScript,
            health: 'wgc1|1|1|48994|# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.183 build 553; *do* *not* edit.|exit 0');
        final logs = <String>[];
        await checkRouterScripts(c, canUpdate: true, onLog: (m, {bool isError = false, bool isSuccess = false, bool isWarning = false}) => logs.add(m));
        expect(logs.any((l) => l.startsWith('merlin-guard.sh checked: already v0.8.184 build 554')), isTrue, reason: '$logs');
        expect(c.commands.any((x) => x.startsWith('logger') && x.contains('merlin-guard.sh checked: already')), isTrue);
        expect(c.files.containsKey(guardPath), isFalse, reason: 'nothing was written');
      });

      test('a guard that is replaced is not also said to be already current', () async {
        useMerlin();
        final c = merlin(
            guardOnRouter: oldGuard,
            health: 'wgc1|1|1|48994|# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.183 build 553; *do* *not* edit.|exit 0');
        final logs = <String>[];
        await checkRouterScripts(c, canUpdate: true, onLog: (m, {bool isError = false, bool isSuccess = false, bool isWarning = false}) => logs.add(m));
        expect(logs.any((l) => l.contains('merlin-guard.sh updated to')), isTrue, reason: '$logs');
        expect(logs.any((l) => l.contains('already')), isFalse);
      });
    });

    test('a fault from the last day is logged once a run of the app; an older one is not', () async {
      useStock();
      final now = DateTime(2026, 11, 1, 12);
      final recent = now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
      final old = now.subtract(const Duration(days: 3)).millisecondsSinceEpoch ~/ 1000;
      final c = router('fault|5|$recent|This watchdog\'s last run reported a script error: [boom]\nfault|1|$old|ancient');
      final seen = <String>{};
      final logs = <String>[];
      void log(String m, {bool isError = false, bool isSuccess = false, bool isWarning = false}) => logs.add(m);
      await checkRouterScripts(c, canUpdate: false, onLog: log, seenFaults: seen, clock: () => now);
      await checkRouterScripts(c, canUpdate: false, onLog: log, seenFaults: seen, clock: () => now);
      expect(logs.where((l) => l.contains('boom')), hasLength(1));
      expect(logs.single, startsWith("ERROR: wgc5's watchdog reported at 2026-11-01 10:00: "));
      expect(logs.any((l) => l.contains('ancient')), isFalse);
    });

    test('a router whose firmware is not supported is left alone', () async {
      final c = RecordingSSHClient(responder: (cmd) => cmd == 'nvram get 3rd-party' ? 'something-else' : damaged);
      final r = await checkRouterScripts(c, canUpdate: true);
      expect(r.updated, isEmpty);
      expect(c.commands, ['nvram get 3rd-party']);
    });
  });
}
