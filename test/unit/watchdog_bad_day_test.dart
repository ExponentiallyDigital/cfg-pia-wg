// The watchdog script on a bad day, run for real against the fake stock router (ID-1155): PIA answers rubbish, nothing can
// be written, a run is killed partway, the clock has jumped, and a save arrives while a rebuild is under way. In each, a
// pinned device's guard rules are left alone and the tunnel ends up working, at once or at the next run.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

/// The guard's two rules for a device pinned to the tunnel, which a watchdog run has no business touching.
const _pinned = ['90: from 192.0.2.50 lookup 201', '91: from 192.0.2.50 blackhole'];

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  setUp(() {
    if (shell == null) return;
    h = WatchdogHarness.create(shell: shell)!;
    for (final r in ['90:\tfrom 192.0.2.50 lookup 201', '91:\tfrom 192.0.2.50 blackhole']) {
      h.addRule(r);
    }
    h.tunnelUp(handshakeAgo: null); // broken, so a run has a rebuild to do
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  void expectGuardUntouched() => expect(h.rules, containsAll(_pinned), reason: h.rules.join('\n'));

  void expectWorking() {
    expect(h.log.last, startsWith('Reconfig SUCCESS'), reason: h.log.join('\n'));
    expect(h.get('wgc1_ppub'), 'NEWSERVERKEY');
  }

  /// The next run, long enough after for any wait to be over.
  Future<void> later() async {
    if (h.backoffFile.isNotEmpty) h.backoff(1, 86400);
    await h.run();
  }

  group('PIA answers rubbish', () {
    for (final (what, broken) in [('the login', r'*generateToken*)'), ('the key registration', r'*addKey*)'), ('the server list', r'*serverlist*)')]) {
      test('to $what: nothing is changed, and the next run with a good answer rebuilds', () async {
        final curl = File('${h.root.path}/bin/curl');
        final good = curl.readAsStringSync();
        expect(good, contains(broken));
        curl.writeAsStringSync(good.replaceFirst(broken,
            '$broken\n    if [ -n "\$out" ]; then echo "<html>502 Bad Gateway</html>" > "\$out"; else echo "<html>502 Bad Gateway</html>"; fi; [ -n "\$fmt" ] && printf \'200 exit=0 connects=1 err=\'; exit 0 ;;\n  never-$broken'));
        if (what == 'the server list') {
          for (final saved in [h.savedServerList, h.savedServerListDate]) {
            if (saved.existsSync()) saved.deleteSync();
          }
        }
        // The stand-in jq answers from canned text whatever it is given; the real one refuses what isn't JSON.
        final jq = File('${h.root.path}/jffs/cfg-pia-wg/jq');
        jq.writeAsStringSync(jq.readAsStringSync().replaceFirst(r'IN="$(cat)"', 'IN="\$(cat)"\ncase "\$IN" in "<html"*) exit 4 ;; esac'));
        await h.run();
        expect(h.get('wgc1_ppub'), 'OLDSERVERKEY', reason: h.log.join('\n'));
        expectGuardUntouched();
        curl.writeAsStringSync(good);
        await later();
        expectWorking();
        expectGuardUntouched();
      }, skip: skip);
    }
  });

  group('nothing can be written', () {
    test('every file write failing, as a full disk does: the run ends and the guard stands', () async {
      final r = await h.run(edit: (s) => s.replaceFirst('\n', "\ntrap '' XFSZ 2>/dev/null; ulimit -f 0\n"));
      expect(r.exitCode, isNot(124), reason: 'it hung');
      expectGuardUntouched();
      await later();
      expectWorking();
    }, skip: skip);

    test('the router refusing NVRAM writes: no restart onto half a configuration goes unreported', () async {
      final nvram = File('${h.root.path}/bin/nvram');
      final good = nvram.readAsStringSync();
      expect(good, contains('  set) '));
      nvram.writeAsStringSync(good.replaceFirst('  set) ', '  set) echo "nvram: no space" >&2; exit 1 ;;\n  never) '));
      await h.run();
      expect(h.log.last, isNot(startsWith('Reconfig SUCCESS')), reason: h.log.join('\n'));
      expectGuardUntouched();
      nvram.writeAsStringSync(good);
      await later();
      expect(h.isUp, isTrue, reason: h.log.join('\n'));
    }, skip: skip);
  });

  test('a run killed just after it asks for the restart: the next run finishes the job', () async {
    final service = File('${h.root.path}/bin/service');
    final good = service.readAsStringSync();
    service.writeAsStringSync('#!/bin/sh\necho "\$*" >> "\$STATE/services"\nkill -9 \$PPID\n');
    final r = await h.run();
    expect(r.exitCode, isNot(0));
    expectGuardUntouched();
    service.writeAsStringSync(good);
    await later();
    expect(h.isUp, isTrue, reason: h.log.join('\n'));
    expect(h.log.last, anyOf(startsWith('Reconfig SUCCESS'), contains('OK')), reason: h.log.join('\n'));
    expectGuardUntouched();
  }, skip: skip);

  test('the clock jumped back a day since the last attempt: the watchdog does not wait for it to catch up', () async {
    h.backoff(3, -86400);
    await h.run();
    expectWorking();
  }, skip: skip);

  test('the clock jumped back a day since the last handshake: a dead tunnel is not read as alive', () async {
    h.tunnelUp(handshakeAgo: -86400);
    await h.run();
    expectWorking();
  }, skip: skip);

  test('a save while a rebuild is under way: the tunnel ends up working and the guard stands', () async {
    h.realSleep(true);
    final first = await h.start();
    final firstOut = first.stdout.drain<void>(), firstErr = first.stderr.drain<void>();
    // As deployWatchdog does: forget the backoff, and run at once.
    final backoff = h.tmp('watchdog_backoff_wgc1');
    if (backoff.existsSync()) backoff.deleteSync();
    await h.run(mode: 'deploy');
    await Future.wait([first.exitCode, firstOut, firstErr]);
    expect(h.isUp, isTrue, reason: h.log.join('\n'));
    expect(h.get('wgc1_ppub'), 'NEWSERVERKEY');
    expect(h.get('wgc1_enable'), '1');
    expectGuardUntouched();
    // Reported with the item: whether the two runs each rebuilt the tunnel.
    // ignore: avoid_print
    print('restarts asked for by the two runs: ${h.services.where((s) => s == 'restart_vpnc').length}');
  }, skip: skip);
}
