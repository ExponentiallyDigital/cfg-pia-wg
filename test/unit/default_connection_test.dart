// test/unit/default_connection_test.dart - which tunnel is the router's default connection, and whether it is
// answering, on stock and on Merlin (ID-844).
import 'package:cfg_pia_wg/default_connection.dart';
import 'package:cfg_pia_wg/router_slot_service.dart' show buildVpncRecord, serialiseVpncClientlist;
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

const _m = '@@CFGPIAWG-DEFAULT@@';

/// wgc1 and wgc5 on stock; slot N's index 6 is 10 - N, as buildVpncRecord gives it on hardware.
final _clientlist = serialiseVpncClientlist([
  buildVpncRecord(slot: 1, desc: 'pia-nz', active: true),
  buildVpncRecord(slot: 5, desc: 'pia-aus_melbourne', active: true),
]);

/// The parts of [kDefaultConnectionCommand]'s output, in its order.
String reply({
  String firmware = '',
  String defaultWan = '0',
  String? clientlist,
  String rulelist = '',
  String merlinSlots = '',
  String up = '12: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>\n13: wgc5: <POINTOPOINT,NOARP,UP,LOWER_UP>',
  String handshakes = 'wgc1\tkey1=\t999990\nwgc5\tkey5=\t999990\n---\n1000000',
}) =>
    [firmware, defaultWan, clientlist ?? _clientlist, rulelist, '192.168.1.1', '255.255.255.0', merlinSlots, up, handshakes]
        .map((p) => '$_m\n$p\n')
        .join() +
    _m;

void main() {
  test('the command reads both firmwares and the tunnels in one round trip', () {
    for (final part in ['nvram get vpnc_default_wan', 'nvram get vpnc_clientlist', 'vpndirector_rulelist', 'nvram get lan_ipaddr',
      'nvram get lan_netmask', 'wg show all latest-handshakes', 'ip -o link show up']) {
      expect(kDefaultConnectionCommand, contains(part));
    }
  });

  group('stock: vpnc_default_wan names a profile by its index 6', () {
    test('wgc5 as the default, up and answering', () {
      final d = parseDefaultConnection(reply(defaultWan: '5'))!;
      expect(d.slot, 5);
      expect(d.label, 'wgc5:pia-aus_melbourne');
      expect(d.answering, isTrue);
      expect(d.problem, isNull);
    });

    // 2026-12-12: up, and no handshake for over five minutes, after PIA rotated its credentials.
    test("up and not answering: every unpinned device's dead end, said as such", () {
      final d = parseDefaultConnection(reply(defaultWan: '5', handshakes: 'wgc1\tk=\t999990\nwgc5\tk=\t999000\n---\n1000000'))!;
      expect(d.up, isTrue);
      expect(d.deadEnd, isTrue);
      expect(d.problem, "wgc5:pia-aus_melbourne, the router's default connection, isn't answering");
      final never = parseDefaultConnection(reply(defaultWan: '5', handshakes: 'wgc5\tk=\t0\n---\n1000000'))!;
      expect(never.deadEnd, isTrue, reason: 'a handshake time of 0 is none at all');
    });

    test('switched off is not a dead end: its rule goes with it, and unpinned devices use the internet connection', () {
      final d = parseDefaultConnection(reply(defaultWan: '9', up: '12: wgc5: <UP>'))!;
      expect(d.slot, 1);
      expect(d.up, isFalse);
      expect(d.deadEnd, isFalse);
      expect(d.problem, isNull);
    });

    test('the internet as the default, or an index no profile has, is no tunnel', () {
      expect(parseDefaultConnection(reply(defaultWan: '0')), isNull);
      expect(parseDefaultConnection(reply(defaultWan: '7')), isNull);
      expect(parseDefaultConnection(''), isNull);
    });
  });

  group("Merlin: the whole-network VPN Director rule", () {
    const slots = '1>pia-nz>1\n2>>0\n3>>0\n4>>0\n5>pia-aus_melbourne>1';

    test('an enabled rule for the LAN to WGC5 makes wgc5 the default, with its name from wgc5_desc', () {
      final d = parseDefaultConnection(
          reply(firmware: 'merlin', defaultWan: '', clientlist: '', rulelist: '<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5', merlinSlots: slots))!;
      expect(d.label, 'wgc5:pia-aus_melbourne');
      expect(d.answering, isTrue);
    });

    test("a rule for one device, or a disabled one, isn't the default", () {
      expect(parseDefaultConnection(reply(firmware: 'merlin', rulelist: '<1>tablet>192.168.1.22>>WGC5', merlinSlots: slots)), isNull);
      expect(parseDefaultConnection(reply(firmware: 'merlin', rulelist: '<0>default>192.168.1.0/24>>WGC5', merlinSlots: slots)), isNull);
    });
  });

  // ID-1302: this decides a warning, so what can't be read is null, never "the internet connection".
  group('whether a slot is the default connection', () {
    test('stock: the slot vpnc_default_wan names, by its index 6, and no other', () {
      expect(parseIsDefault(reply(defaultWan: '9'), 1), isTrue);
      expect(parseIsDefault(reply(defaultWan: '9'), 5), isFalse);
      expect(parseIsDefault(reply(defaultWan: '5'), 5), isTrue);
    });

    test('stock: the internet connection, set or never set', () {
      expect(parseIsDefault(reply(defaultWan: '0'), 1), isFalse);
      expect(parseIsDefault(reply(defaultWan: ''), 1), isFalse);
    });

    test('Merlin: the enabled whole-network rule, and nothing else', () {
      bool? merlin(String rules, int slot) => parseIsDefault(reply(firmware: 'merlin', defaultWan: '', rulelist: rules), slot);
      expect(merlin('<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5', 5), isTrue);
      expect(merlin('<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5', 1), isFalse);
      expect(merlin('<0>default>192.168.1.0/24>>WGC5', 5), isFalse);
      expect(merlin('<1>tablet>192.168.1.22>>WGC5', 5), isFalse);
      expect(merlin('', 5), isFalse);
    });

    test("null when it can't be told: no reply, one cut short, a value that is no number, rules with no LAN address", () {
      expect(parseIsDefault('', 5), isNull);
      final whole = reply(defaultWan: '5');
      expect(parseIsDefault(whole.substring(0, whole.lastIndexOf(_m)), 5), isNull);
      expect(parseIsDefault(reply(defaultWan: 'x'), 5), isNull);
      final noLan = reply(firmware: 'merlin', rulelist: '<1>default>192.168.1.0/24>>WGC5').replaceFirst('192.168.1.1\n', '\n');
      expect(parseIsDefault(noLan, 5), isNull);
    });

    test('over SSH: one command, and a failure or a silence is null', () async {
      final c = RecordingSSHClient(responder: (_) => reply(defaultWan: '9'));
      expect(await isDefaultConnection(c, 1), isTrue);
      expect(c.commands, [kDefaultConnectionCommand]);
      final broken = RecordingSSHClient(responder: (_) => throw StateError('connection closed'));
      expect(await isDefaultConnection(broken, 1), isNull);
    });
  });
}
