// test/unit/device_refresh_test.dart - the service side of DEVICES' online now and REFRESH, over a fake SSH client (ID-965).
//
// The shapes are those read from stock 3.0.0.4.388_24386 on 2026-12-20, with invented addresses and MACs: see
// test/unit/no_lan_identifiers_test.dart. The router's own behaviour (a scan once in ten minutes, `networkmap_fullscan` going
// 2, 1, 2) is what ARCHITECTURE 6.11 measured; the fake only repeats it.
import 'package:cfg_pia_wg/device_assignment_service.dart';
import 'package:cfg_pia_wg/device_liveness.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

const _sep = '@@CFGPIAWG@@';

const _clientlist = 'pia-aus_melbourne>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg';
const _staticlist = '<11:22:33:44:55:66>192.168.1.20>>Box<22:33:44:55:66:77>192.168.1.50>>Laptop';
const _clJson = '{"11:22:33:44:55:66":{"name":"box","online":1},"22:33:44:55:66:77":{"name":"laptop","online":1}}';

// The cache says both devices are on: it is the file that goes stale.
const _cache = '{"11:22:33:44:55:66":{"nickName":"Box","ip":"192.168.1.20","isOnline":"1"},'
    '"22:33:44:55:66:77":{"nickName":"Laptop","ip":"192.168.1.50","isOnline":"1"}}';

const _now = 1000000;

/// The router's answer to the full read: its 13 old parts, then the six of the liveness command.
String _readOutput({List<String>? live}) => [
      '',
      // vpnc_clientlist, policy list, default, reservations, names, cfg_device_list, inventory, cache, then five more.
      _clientlist, '', '9', _staticlist, '', '', _clJson, _cache, '', '', '', '', '',
      ...(live ?? _liveParts()),
      '',
    ].join('\n$_sep\n');

/// Box is in a station list, Laptop in nothing and long out of the cache's time.
List<String> _liveParts({int at = _now, String stations = 'assoclist 11:22:33:44:55:66', String neighbours = ''}) =>
    ['$at\n${_now - 3000}', '', stations, neighbours, '', _cache];

DeviceAssignmentService _svc(RecordingSSHClient c, [List<String>? log]) => DeviceAssignmentService(
      c,
      pollInterval: Duration.zero,
      scanPollInterval: Duration.zero,
      onLog: log == null ? null : (m, {isError = false, isSuccess = false, isWarning = false}) => log.add(m),
    );

void main() {
  setUp(useStock);

  group('the full read says who is online from the live tables', () {
    RecordingSSHClient router({List<String>? live}) =>
        RecordingSSHClient(responder: (cmd) => cmd.contains('cfg_device_list') ? _readOutput(live: live) : '');

    test('still one round trip, and it carries the live reads', () async {
      final c = router();
      await _svc(c).read();
      expect(c.commands.where((cmd) => cmd.contains('nvram get')).length, 1);
      expect(c.commands.single, contains(kLivenessCommand));
    });

    test('a device the cache calls online but no live table holds is off, and one in a station list is on', () async {
      final s = await _svc(router()).read();
      expect(s.devices.firstWhere((d) => d.mac == '11:22:33:44:55:66').online, isTrue);
      expect(s.devices.firstWhere((d) => d.mac == '22:33:44:55:66:77').online, isFalse,
          reason: 'the cache is 3000 seconds old, and nothing else lists it');
      expect(s.liveness, isNotNull);
    });

    test('offline devices sort below online ones', () async {
      final s = await _svc(router()).read();
      expect(s.devices.map((d) => d.online), [true, false]);
    });

    test('a read whose live part failed falls back to the cache and the inventory, as before', () async {
      final s = await _svc(router(live: ['', '', '', '', '', ''])).read();
      expect(s.liveness, isNull);
      expect(s.devices.every((d) => d.online), isTrue, reason: 'the cache says both are on');
    });

    test('what an earlier read saw on Wi-Fi is kept: a device that has left stays off while its neighbour entry fades', () async {
      final memory = LivenessMemory()
        ..observe(LivenessEvidence.fromParts(_liveParts(at: _now - 15, stations: 'assoclist 22:33:44:55:66:77'))!);
      final fading = _liveParts(neighbours: '192.168.1.50 dev br0 lladdr 22:33:44:55:66:77 REACHABLE');
      final s = await _svc(router(live: fading)).read(memory: memory);
      expect(s.devices.firstWhere((d) => d.mac == '22:33:44:55:66:77').online, isFalse);
    });
  });

  group('the quiet read', () {
    String answer(String cmd) => [
          '',
          '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>',
          '$_now',
          'peerkey=\t${_now - 50}',
          ..._liveParts(),
          '',
        ].join('\n$_sep\n');

    test('is one round trip with the tunnel check and the live tables, and says what is up and who is online', () async {
      final c = RecordingSSHClient(responder: answer);
      final r = await _svc(c).quietRead({1});
      expect(c.commands, hasLength(1));
      expect(c.commands.single, allOf(contains('wg show wgc1 latest-handshakes'), contains(kLivenessCommand)));
      expect(r.health[1]!.up, isTrue);
      expect(r.evidence!.wifi, {'11:22:33:44:55:66'});
    });

    test('with no tunnels it still reads the live tables, and with no live tables on Merlin it reads the tunnels only', () async {
      final stock = RecordingSSHClient(responder: (cmd) => ['', ..._liveParts(), ''].join('\n$_sep\n'));
      final r = await _svc(stock).quietRead({});
      expect(stock.commands.single, isNot(contains('latest-handshakes')));
      expect(r.health, isEmpty);
      expect(r.evidence, isNotNull);

      final merlin = RecordingSSHClient(responder: answer);
      final m = await DeviceAssignmentService(merlin, merlin: true).quietRead({1});
      expect(merlin.commands.single, isNot(contains('arping')));
      expect(m.evidence, isNull);
      expect(m.health[1]!.up, isTrue);
    });

    test('writes nothing to either log', () async {
      final log = <String>[];
      final c = RecordingSSHClient(responder: answer);
      await _svc(c, log).quietRead({1});
      expect(log, isEmpty);
      expect(c.commands.any((cmd) => cmd.contains('logger')), isFalse);
    });
  });

  group('REFRESH asks the scanner, and says what the router did', () {
    /// A router whose scanner answers `networkmap_fullscan` from [scan] in turn (the last value repeats) and
    /// `refresh_networkmap` from [flag].
    RecordingSSHClient router({bool running = true, List<String> scan = const ['2', '1', '2'], List<String> flag = const ['']}) {
      var s = 0, f = 0;
      return RecordingSSHClient(responder: (cmd) {
        if (cmd == 'pidof networkmap') return running ? '1234' : '';
        if (cmd == 'nvram get networkmap_fullscan') return scan[s < scan.length - 1 ? s++ : s];
        if (cmd == 'nvram get refresh_networkmap') return flag[f < flag.length - 1 ? f++ : f];
        return '';
      });
    }

    bool signalled(RecordingSSHClient c) => c.commands.contains('nvram set refresh_networkmap=1; killall -USR1 networkmap');
    int routerLogLines(RecordingSSHClient c) =>
        c.commands.where((cmd) => cmd.contains('logger') && cmd.contains('DEVICES REFRESH')).length;

    test('accepted: the state goes off 2 and back, and both logs say the router scanned', () async {
      final c = router();
      final log = <String>[];
      expect(await _svc(c, log).refreshScan(), ScanOutcome.scanned);
      expect(signalled(c), isTrue);
      expect(log, ['DEVICES REFRESH: the router scanned its network']);
      expect(routerLogLines(c), 1);
      expect(c.commands.any((cmd) => cmd.contains('nvram unset')), isFalse, reason: 'the scanner cleared the flag itself');
    });

    test('declined: the state never leaves 2, and both logs say so', () async {
      final c = router(scan: const ['2'], flag: const ['1', '']);
      final log = <String>[];
      expect(await _svc(c, log).refreshScan(), ScanOutcome.declined);
      expect(signalled(c), isTrue);
      expect(log.single, contains('declined'));
      expect(log.single, contains('its firmware allows one only once every ten minutes'));
      expect(routerLogLines(c), 1);
    });

    test('a flag the scanner leaves set is unset after the wait, and the log line says so', () async {
      final c = router(flag: const ['1']);
      final log = <String>[];
      expect(await _svc(c, log).refreshScan(), ScanOutcome.scanned);
      expect(c.commands.where((cmd) => cmd == 'nvram unset refresh_networkmap').length, 1);
      expect(log.single, contains('unset the flag it left set'));
      expect(routerLogLines(c), 1);
    });

    test('no scanner running: nothing is sent, and both logs still say so', () async {
      final c = router(running: false);
      final log = <String>[];
      expect(await _svc(c, log).refreshScan(), ScanOutcome.notRunning);
      expect(signalled(c), isFalse);
      expect(c.commands.any((cmd) => cmd.contains('nvram set') || cmd.contains('killall')), isFalse);
      expect(log.single, contains('not running'));
      expect(routerLogLines(c), 1);
    });

    test('a signal that fails after the flag was set: the flag is unset, both logs say so, and the failure is passed on', () async {
      // The scanner exits between `pidof` and `killall`: the one command sets the flag, then fails.
      final c = router(flag: const ['1']);
      c.failExactly['nvram set refresh_networkmap=1; killall -USR1 networkmap'] = 'killall: networkmap: no process killed';
      final log = <String>[];
      await expectLater(_svc(c, log).refreshScan(), throwsA(anything));
      expect(c.commands.where((cmd) => cmd == 'nvram unset refresh_networkmap').length, 1,
          reason: 'the web server answers from the old file while the flag is set');
      // The command runner writes its own failure line to the app log; REFRESH adds the one that says what it was for.
      expect(log.where((l) => l.startsWith('DEVICES REFRESH: could not ask the router to scan')), hasLength(1));
      expect(log.where((l) => l.contains('unset the flag it had set')), hasLength(1));
      expect(routerLogLines(c), 1);
    });

    test('a log line names no address, MAC or secret', () async {
      final c = router();
      final log = <String>[];
      await _svc(c, log).refreshScan();
      expect(log.single, isNot(matches(RegExp(r'\d+\.\d+\.\d+\.\d+|([0-9A-Fa-f]{2}:){5}'))));
    });
  });
}
