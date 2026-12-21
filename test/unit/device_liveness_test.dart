// test/unit/device_liveness_test.dart - which devices are online now, from the router's live tables (ID-965).
//
// The shapes are those read from stock 3.0.0.4.388_24386 on 2026-12-20 (`ip neigh show`, `wl assoclist`, `/tmp/clientlist.json`,
// BusyBox arping's exit status), with invented addresses and MACs: see test/unit/no_lan_identifiers_test.dart.
import 'package:cfg_pia_wg/device_assignment.dart' show LanDevice, LiveDeviceSource, buildDeviceList, kSourceSeparator;
import 'package:cfg_pia_wg/device_liveness.dart';
import 'package:flutter_test/flutter_test.dart';

const _now = 1000000;

const _neighbours = '''
192.168.1.20 dev br0 lladdr 11:22:33:44:55:01 REACHABLE
192.168.1.21 dev br0 lladdr 11:22:33:44:55:02 STALE
192.168.1.22 dev br0 lladdr 11:22:33:44:55:03 STALE
192.168.1.23 dev br0 lladdr 11:22:33:44:55:04 DELAY
192.168.1.26 dev br0 lladdr 11:22:33:44:55:0D PROBE
192.168.1.24 dev br0  FAILED
192.168.1.25 dev br2  FAILED
203.0.113.1 dev eth0 lladdr 11:22:33:44:55:99 REACHABLE
fe80::1 dev br0 lladdr 11:22:33:44:55:05 STALE
''';

const _stations = 'assoclist 11:22:33:44:55:06\nassoclist 11:22:33:44:55:07';

const _mesh = '{"22:00:00:00:00:01":{"2G":{"11:22:33:44:55:08":{"ip":"192.168.1.30","rssi":"-40"}},'
    '"5G":{"11:22:33:44:55:09":{"ip":"","rssi":"-60"}},'
    '"wired_mac":{"11:22:33:44:55:0A":{"ip":"192.168.1.31"}}}}';

const _cache = '{"maclist":["11:22:33:44:55:0B"],"ClientAPILevel":"5",'
    '"11:22:33:44:55:0B":{"ip":"192.168.1.40","isOnline":"1"},'
    '"11:22:33:44:55:0C":{"ip":"192.168.1.41","isOnline":"0"}}';

/// The command's six parts, as the router prints them, with each part overridable.
List<String> _parts({
  String clock = '$_now\n${_now - 30}',
  String mesh = _mesh,
  String stations = _stations,
  String neighbours = _neighbours,
  String probes = 'ok 192.168.1.21\nno 192.168.1.22',
  String cache = _cache,
}) =>
    [clock, mesh, stations, neighbours, probes, cache];

LivenessEvidence _evidence({String clock = '$_now\n${_now - 30}', String probes = 'ok 192.168.1.21\nno 192.168.1.22'}) =>
    LivenessEvidence.fromParts(_parts(clock: clock, probes: probes))!;

bool _on(String mac, LivenessEvidence e, {String? ip, LivenessMemory? memory}) => deviceOnlineNow(mac, ip, e, memory: memory);

void main() {
  group('the parsers read the shapes the router prints', () {
    test('ip neigh: IPv4 entries by MAC, FAILED ones on br0 by address, nothing from other bridges or IPv6', () {
      final n = parseNeighbours(_neighbours);
      expect(n.byMac.keys, {
        '11:22:33:44:55:01',
        '11:22:33:44:55:02',
        '11:22:33:44:55:03',
        '11:22:33:44:55:04',
        '11:22:33:44:55:0D',
        '11:22:33:44:55:99',
      });
      expect(n.byMac['11:22:33:44:55:01']!.state, NeighbourState.fresh, reason: 'only REACHABLE is a recent answer');
      expect(n.byMac['11:22:33:44:55:04']!.state, NeighbourState.stale, reason: 'DELAY is what a device that stopped answering passes through');
      expect(n.byMac['11:22:33:44:55:0D']!.state, NeighbourState.stale, reason: 'and so is PROBE');
      expect(n.byMac['11:22:33:44:55:02']!.state, NeighbourState.stale);
      expect(n.byMac['11:22:33:44:55:02']!.ip, '192.168.1.21');
      expect(n.failedIps, {'192.168.1.24'}, reason: 'br2 is the guest network, which is not read');
    });

    test('wl assoclist: every station of every radio', () {
      expect(parseStationList(_stations), {'11:22:33:44:55:06', '11:22:33:44:55:07'});
      expect(parseStationList(''), isEmpty);
    });

    test('the AiMesh list: the Wi-Fi bands only, including a device with no address, never wired_mac', () {
      expect(parseMeshWifiMacs(_mesh), {'11:22:33:44:55:08', '11:22:33:44:55:09'});
      expect(parseMeshWifiMacs('not json'), isEmpty);
      expect(parseMeshWifiMacs(''), isEmpty);
    });

    test('the probe lines: ok and no, by address', () {
      expect(parseProbes('ok 192.168.1.21\nno 192.168.1.22\nsomething else'), {'192.168.1.21': true, '192.168.1.22': false});
    });
  });

  group('a read that did not work is not evidence', () {
    test('no clock, a short list, or all three tables empty give null', () {
      expect(LivenessEvidence.fromParts(_parts(clock: '')), isNull);
      expect(LivenessEvidence.fromParts(_parts(clock: 'date: not found')), isNull);
      expect(LivenessEvidence.fromParts(_parts().sublist(0, 5)), isNull);
      expect(LivenessEvidence.fromParts(_parts(mesh: '', stations: '', neighbours: '')), isNull,
          reason: 'a command that failed is not a router with nobody on it');
      expect(LivenessEvidence.fromParts(_parts(mesh: '', stations: '')), isNotNull);
    });

    test('the cache file is fresh under 120 seconds, never when its time is missing', () {
      expect(_evidence(clock: '$_now\n${_now - 119}').cacheFresh, isTrue);
      expect(_evidence(clock: '$_now\n${_now - 120}').cacheFresh, isFalse);
      expect(_evidence(clock: '$_now\n${_now - 121}').cacheFresh, isFalse);
      expect(_evidence(clock: '$_now').cacheFresh, isFalse);
    });
  });

  group('the rule, first match wins', () {
    final e = _evidence();

    test('1. a Wi-Fi station list or an AiMesh Wi-Fi band: on', () {
      expect(_on('11:22:33:44:55:06', e), isTrue, reason: 'in a radio\'s station list');
      expect(_on('11:22:33:44:55:08', e), isTrue, reason: 'on an AiMesh 2G band');
      expect(_on('11:22:33:44:55:09', e), isTrue, reason: 'on an AiMesh 5G band, with no address');
    });

    test('1. the AiMesh wired list is not a Wi-Fi list: a wired device there is judged by its neighbour entry', () {
      expect(_on('11:22:33:44:55:0A', e, ip: '192.168.1.31'), isFalse, reason: 'no neighbour entry, and the cache has nothing');
    });

    test('1. a device seen in a Wi-Fi list that has left both is off at once, whatever its neighbour entry says', () {
      final memory = LivenessMemory()..observe(LivenessEvidence.fromParts(_parts(clock: '${_now - 15}'))!);
      expect(_on('11:22:33:44:55:06', e, memory: memory), isTrue, reason: 'still in the list');
      // The first device's neighbour entry is REACHABLE and it was in a Wi-Fi list a read ago: it has left.
      final seen = LivenessEvidence.fromParts(_parts(clock: '${_now - 15}', stations: 'assoclist 11:22:33:44:55:01'))!;
      final remembered = LivenessMemory()..observe(seen);
      expect(_on('11:22:33:44:55:01', e, memory: remembered), isFalse);
      expect(_on('11:22:33:44:55:01', e), isTrue, reason: 'with no memory the REACHABLE entry decides');
    });

    test('1. the memory runs out after ten minutes', () {
      final seen = LivenessEvidence.fromParts(_parts(clock: '${_now - kWifiMemorySeconds}', stations: 'assoclist 11:22:33:44:55:01'))!;
      final memory = LivenessMemory()..observe(seen);
      expect(_on('11:22:33:44:55:01', e, memory: memory), isFalse, reason: 'exactly ten minutes ago still counts');
      final older = LivenessEvidence.fromParts(_parts(clock: '${_now - kWifiMemorySeconds - 1}', stations: 'assoclist 11:22:33:44:55:01'))!;
      expect(_on('11:22:33:44:55:01', e, memory: LivenessMemory()..observe(older)), isTrue);
    });

    test('2. REACHABLE: on, with no ARP request needed', () {
      expect(_on('11:22:33:44:55:01', e), isTrue);
    });

    test('3. DELAY and PROBE are asked like STALE: an answer is on, none is off, and no request sent says nothing', () {
      final answered = _evidence(probes: 'ok 192.168.1.23\nok 192.168.1.26');
      expect(_on('11:22:33:44:55:04', answered), isTrue);
      expect(_on('11:22:33:44:55:0D', answered), isTrue);
      final silent = _evidence(probes: 'no 192.168.1.23\nno 192.168.1.26');
      expect(_on('11:22:33:44:55:04', silent), isFalse, reason: 'a device that has just stopped answering is not on for the seconds it spends in DELAY');
      expect(_on('11:22:33:44:55:0D', silent), isFalse);
      expect(_on('11:22:33:44:55:04', _evidence(probes: '')), isFalse, reason: 'unasked, it falls to the cache, which has nothing');
    });

    test('2. a FAILED entry for its address, with no entry of its own: off, whatever the cache says', () {
      final e2 = LivenessEvidence.fromParts(_parts(clock: '$_now\n${_now - 5}'))!;
      expect(_on('11:22:33:44:55:0B', e2, ip: '192.168.1.24'), isFalse);
      expect(_on('11:22:33:44:55:0B', e2, ip: '192.168.1.40'), isTrue, reason: 'at another address the fresh cache is all there is');
    });

    test('3. STALE: the ARP request decides, an answer is on and none is off', () {
      expect(_on('11:22:33:44:55:02', e), isTrue);
      expect(_on('11:22:33:44:55:03', e), isFalse);
    });

    test('3. STALE with no ARP request sent falls through to the cache, and to off', () {
      final noProbe = _evidence(probes: '');
      expect(_on('11:22:33:44:55:02', noProbe), isFalse, reason: 'the cache has no record of it');
    });

    test('4. the cache counts only while it is under 120 seconds old, and only for a device nothing else covers', () {
      final fresh = _evidence(clock: '$_now\n${_now - 119}');
      final stale = _evidence(clock: '$_now\n${_now - 121}');
      expect(_on('11:22:33:44:55:0B', fresh), isTrue);
      expect(_on('11:22:33:44:55:0B', stale), isFalse);
      expect(_on('11:22:33:44:55:0C', fresh), isFalse, reason: 'isOnline 0');
    });

    test('5. a device nothing mentions is off: the inventory is never asked', () {
      expect(_on('11:22:33:44:55:77', e), isFalse);
    });
  });

  group('an address from the neighbour table, for a device nothing else has one for', () {
    // Known to the inventory only: no cache record, no AiMesh entry, no reservation, so no address.
    List<LanDevice> build({LiveDeviceSource? source, String cache = '', String mesh = ''}) => buildDeviceList(
          nmpClJson: '{"11:22:33:44:55:01":{"name":"console","online":1}}',
          nmpCache: cache,
          customClientlist: '',
          dhcpStaticlist: '',
          cfgDeviceList: '',
          mesh: (clientlist: mesh, nodes: ''),
          liveSource: source,
        );

    final tables = LiveTables(_evidence());

    test('the neighbour entry gives it one, and it can then be assigned', () {
      expect(build().single.ip, isNull);
      expect(build().single.assignable, isFalse);
      final d = build(source: tables).single;
      expect(d.ip, '192.168.1.20');
      expect(d.assignable, isTrue);
    });

    test('it is preferred to a cache record, which can be hours old, and to the AiMesh list, which keeps an old address (ID-986)', () {
      const cache = '{"11:22:33:44:55:01":{"ip":"192.168.1.99","isOnline":"1"}}';
      expect(build(source: tables, cache: cache).single.ip, '192.168.1.20');
      const mesh = '{"22:00:00:00:00:01":{"5G":{"11:22:33:44:55:01":{"ip":"192.168.1.55"}}}}';
      expect(build(source: tables, cache: cache, mesh: mesh).single.ip, '192.168.1.20');
    });

    test('a device the table does not list keeps what it had, and a quiet read fills only a missing address', () {
      expect(tables.address('11:22:33:44:55:77'), isNull);
      const d = LanDevice(mac: '11:22:33:44:55:01');
      expect(d.withOnline(true, address: '192.168.1.20').ip, '192.168.1.20');
      const had = LanDevice(mac: '11:22:33:44:55:01', ip: '192.168.1.40');
      expect(had.withOnline(true, address: '192.168.1.20').ip, '192.168.1.40');
    });
  });

  group('the command', () {
    test('has six parts between seven separators, so the closing one carries on to the next read', () {
      expect('echo "$kSourceSeparator"'.allMatches(kLivenessCommand).length, 7);
      expect(kLivenessParts, 6);
    });

    test('reads the cache file\'s time with date -r, since stock\'s BusyBox has no stat', () {
      expect(kLivenessCommand, contains('date -r /tmp/nmp_cache.js +%s'));
      expect(kLivenessCommand, isNot(contains('stat ')));
    });

    test('asks only for the stale wired entries on br0 the station lists do not hold, in parallel, and waits', () {
      expect(kLivenessCommand, contains('arping -I br0 -c1 -f -w1'));
      expect(kLivenessCommand, contains(r'[ "$D" = br0 ] || continue; case "$S" in STALE|DELAY|PROBE) ;; *) continue;; esac;'));
      expect(kLivenessCommand, contains(r'echo "$W$K" | grep -qi "$M" && continue'), reason: 'the station lists and the AiMesh Wi-Fi bands');
      expect(kLivenessCommand, contains(r'"wired_mac":{'), reason: 'the AiMesh wired list is dropped from that, so a wired device is asked');
      expect(kLivenessCommand, contains(r'*:*) continue'), reason: 'IPv6 entries are left alone');
      expect(kLivenessCommand, contains('& done; wait;'));
    });

    test('changes nothing on the router and uses only what its BusyBox has', () {
      for (final word in ['nvram set', 'nvram unset', 'killall', ' rm ', ' mv ', 'seq ', 'tee ', 'uniq', 'timeout', 'diff ', 'logread', 'command -v']) {
        expect(kLivenessCommand, isNot(contains(word)), reason: word);
      }
    });
  });
}
