// test/unit/guard_servers_test.dart - stock's guard.sh keeping the router's own VPN servers' clients reachable (ID-815).
//
// Runs the real script under a POSIX shell against the fake router in guard_harness.dart. What it models was measured on
// stock 3.0.0.4.388_24386 on 2026-12-03: with wgc5 the default connection, its table held no route to the WireGuard
// server's peers after a boot or a server restart, so the LAN's replies to a phone on the server went into the tunnel; a
// rule `to <range> lookup main suppress_prefixlength 0` ahead of the tunnel's put them back through wgs1. The settings'
// formats were read from the same router: wgs1_addr and wgs1_cN_addr, vpn_server_sn and _nm, pptpd_clients, and the
// IPSec pool at index 14 of ipsec_profile_N (stock's own IPSec page). Addresses here are documentation ranges or
// stock's own defaults, never real ones.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'guard_harness.dart';

void main() {
  final g = GuardRouter();
  final shell = g.shell;

  setUp(() {
    g.setUp();
    g.mainTable();
    g.set('wan0_ifname', 'eth0');
  });
  tearDown(g.tearDown);

  List<String> serverRules() => g.rules().where((r) => r.startsWith('80:')).toList();
  String rule(String range) => '80: from all to $range lookup main suppress_prefixlength 0';

  void wireGuard() {
    g.set('wgs1_addr', '10.6.0.1/32');
    g.set('wgs1_c1_addr', '10.6.0.2/32');
    g.set('wgs1_c2_addr', '10.6.0.3/32');
  }

  group('guard.sh: the router\'s own VPN servers\' clients (ID-815)', () {
    test('a WireGuard server\'s range goes through main ahead of every tunnel rule, with nothing pinned', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      wireGuard();
      g.set('vpnc_default_wan', '5');
      final r = await g.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(serverRules(), [rule('10.6.0.0/24')], reason: 'one /24 for the server and its peers, so a peer added later is covered');
      expect('${r.stdout}', contains('servers 1'));
      expect('${r.stdout}', contains('default vpn'));
      expect(g.log(), contains('VPN server clients: 10.6.0.0/24 through the main table, ahead of every tunnel'));
      expect(g.errorFiles(), isEmpty);
    });

    test('every kind of server the firmware offers: OpenVPN, PPTP and IPSec beside WireGuard, each at its own range', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      wireGuard();
      g.set('vpn_server_sn', '10.8.0.0');
      g.set('vpn_server_nm', '255.255.255.0');
      g.set('vpn_server2_sn', '10.9.0.0');
      g.set('vpn_server2_nm', '255.255.0.0');
      g.set('pptpd_clients', '192.168.10.2-11');
      g.set('ipsec_profile_1', '4>Host-to-Net>null>null>wan>>0>null>null>null>null>null>null>1>10.10.11>null>2>null');
      await g.run();
      expect(
          serverRules(),
          unorderedEquals([
            rule('10.6.0.0/24'),
            rule('10.8.0.0/24'),
            rule('10.9.0.0/16'),
            rule('192.168.10.0/24'),
            rule('10.10.11.0/24'),
          ]),
          reason: 'a range wider than /24 is kept as configured');
    });

    test('a user\'s own addresses, not the defaults: a peer outside the server\'s /24 gets its own range', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('wgs1_addr', '172.20.30.1/32');
      g.set('wgs1_c1_addr', '172.20.30.7/32,fd00::7/128');
      g.set('wgs1_c2_addr', '172.21.0.9/32');
      await g.run();
      expect(serverRules(), unorderedEquals([rule('172.20.30.0/24'), rule('172.21.0.0/24')]), reason: 'IPv6 is left out');
    });

    test('a range overlapping a route out of the WAN is left out and said, as the rule would send it out of the WAN', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('wgs1_addr', '198.51.100.200/32');
      g.set('vpn_server_sn', '10.8.0.0');
      g.set('vpn_server_nm', '255.255.255.0');
      final r = await g.run();
      expect(serverRules(), [rule('10.8.0.0/24')]);
      expect('${r.stdout}', contains('servers skipped 198.51.100.0/24'));
    });

    test('nonsense is ignored: an empty, malformed or too-wide setting makes no rule', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('wgs1_addr', 'garbage');
      g.set('vpn_server_sn', '0.0.0.0');
      g.set('vpn_server_nm', '0.0.0.0');
      g.set('pptpd_clients', '');
      g.set('ipsec_profile_1', '');
      final r = await g.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(serverRules(), isEmpty);
      expect('${r.stdout}', contains('servers 0'));
    });

    test('a run twice adds nothing twice; a changed range moves the rule; a duplicate is cut to one; clear takes them out', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      wireGuard();
      await g.run();
      await g.run();
      expect(serverRules(), [rule('10.6.0.0/24')]);
      g.set('wgs1_addr', '10.7.0.1/32');
      g.set('wgs1_c1_addr', '10.7.0.2/32');
      g.set('wgs1_c2_addr', '10.7.0.3/32');
      await g.run();
      expect(serverRules(), [rule('10.7.0.0/24')]);
      await g.run([], {'GUARD_SERVER_RANGES': ''});
      expect(serverRules(), [rule('10.7.0.0/24')], reason: 'an empty override reads the settings');
      // A copy added by something else.
      await g.run([], {'GUARD_SERVER_RANGES': '10.7.0.0/24'});
      final f = File('${g.state.path}/rules');
      f.writeAsStringSync('${f.readAsStringSync()}80:\tfrom all to 10.7.0.0/24 lookup main suppress_prefixlength 0\n');
      expect(serverRules(), hasLength(2));
      await g.run();
      expect(serverRules(), [rule('10.7.0.0/24')]);
      await g.run(['clear']);
      expect(g.rules(), isEmpty);
    });

    test('the server rule sits ahead of a pinned device\'s and the firmware\'s, and leaves them alone', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      wireGuard();
      g.set('vpnc_dev_policy_list', '1>192.0.2.60>>5>');
      g.up('wgc5');
      final r = await g.run();
      expect('${r.stdout}', contains('guarded 1 of 1'));
      // In the kernel's order, by priority, as `ip rule show` lists them; the fake's file keeps them as added.
      final byPriority = [...g.rules()]..sort((a, b) => int.parse(a.split(':').first).compareTo(int.parse(b.split(':').first)));
      expect(byPriority.first, rule('10.6.0.0/24'));
      expect(g.rules(), containsAll(['90: from 192.0.2.60 lookup 205', '91: from 192.0.2.60 blackhole']));
    });

    test('GUARD_SERVER_RANGES manages exactly those ranges, for a check on the router', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      wireGuard();
      await g.run([], {'GUARD_SERVER_RANGES': '203.0.113.0/24'});
      expect(serverRules(), [rule('203.0.113.0/24')]);
    });
  });

  group('serversNeedHook (ID-815)', () {
    test('a held range with a tunnel as the default needs the boot hook', () {
      expect(serversNeedHook('servers 1\ndefault vpn\nguarded 0 of 0'), isTrue);
    });
    test('no range, or the internet as the default, does not', () {
      expect(serversNeedHook('servers 0\ndefault vpn\n'), isFalse);
      expect(serversNeedHook('servers 2\nguarded 0 of 0'), isFalse);
      expect(serversNeedHook('guarded 0 of 0'), isFalse);
    });
  });
}
