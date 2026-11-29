// test/unit/guard_carrier_test.dart - stock's guard.sh keeping the choice of what carries the router's own lookups (ID-753).
//
// Runs the real script under a POSIX shell against the fake router in guard_harness.dart. What it asserts was measured on stock
// 3.0.0.4.388_24386 on 2026-11-29 with the pair made by hand: the rules at 1010 and 1011 for each address in the DNS Server
// setting, into the chosen tunnel's guard table (201 to 205, which never holds a route out of the WAN), so that a stopped
// tunnel is refused; and ID-769's lesson from Merlin, that a tunnel carries nothing before the clock is set.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'guard_harness.dart';

void main() {
  final g = GuardRouter();
  final shell = g.shell;

  setUp(() {
    g.setUp();
    g.mainTable();
    g.set('wan0_dns', '1.1.1.2 1.0.0.2');
    g.set('ntp_ready', '1');
  });
  tearDown(g.tearDown);

  void choose(String choice) {
    final f = File('${g.state.path}/dns-carrier');
    if (choice.isEmpty) {
      if (f.existsSync()) f.deleteSync();
    } else {
      f.writeAsStringSync('$choice\n');
    }
  }

  List<String> carrierRules() => g.rules().where((r) => RegExp(r'^101[01]:').hasMatch(r)).toList();
  void up(List<String> links) => File('${g.state.path}/up').writeAsStringSync('${links.join('\n')}\n');

  group('guard.sh: what carries the router\'s own lookups (ID-753)', () {
    test('a tunnel: each DNS Server address goes into its guard table at 1010 and is refused at 1011, with no device pinned', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      choose('wgc5');
      up(['wgc5']);
      final r = await g.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(
          carrierRules(),
          unorderedEquals([
            '1010: from all to 1.1.1.2 iif lo lookup 205',
            '1010: from all to 1.0.0.2 iif lo lookup 205',
            '1011: from all to 1.1.1.2 iif lo prohibit',
            '1011: from all to 1.0.0.2 iif lo prohibit',
          ]));
      expect(g.table(205), contains('default dev wgc5 scope link'), reason: 'the table is kept for the carrier, as it is for a pinned device');
      expect(g.table(205).where((l) => l.contains('eth0')), isEmpty, reason: 'and never holds a route out of the WAN');
      expect(g.table(201), isEmpty, reason: 'the other tunnels\' tables are still emptied');
    });

    test('a stopped tunnel leaves its table with no default, so the pair refuses the lookup', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      choose('wgc5');
      await g.run();
      expect(carrierRules(), hasLength(4), reason: 'the rules stay while the tunnel is down');
      expect(g.table(205).any((l) => l.startsWith('default')), isFalse);
    });

    test('before the clock is set a tunnel carries nothing, and once it is the rules come (ID-769)', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('ntp_ready', '0');
      choose('wgc5');
      up(['wgc5']);
      await g.run();
      expect(carrierRules(), isEmpty, reason: 'the time lookup would be refused, and no tunnel starts without the clock');
      g.set('ntp_ready', '1');
      await g.run();
      expect(carrierRules(), hasLength(4));
    });

    test('the internet connection goes to the main table, which holds the WAN default, with no wait for the clock', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('ntp_ready', '0');
      choose('wan');
      await g.run();
      expect(carrierRules().where((r) => r.endsWith('lookup main')), hasLength(2));
    });

    test('the firmware\'s choice puts nothing in and takes out what a choice put in; a changed choice moves the rules; a run twice adds nothing twice', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      choose('wgc5');
      up(['wgc1', 'wgc5']);
      await g.run();
      await g.run();
      expect(carrierRules(), hasLength(4));
      choose('wgc1');
      await g.run();
      expect(carrierRules().where((r) => r.endsWith('lookup 201')), hasLength(2));
      expect(carrierRules().where((r) => r.endsWith('lookup 205')), isEmpty);
      choose('');
      await g.run();
      expect(carrierRules(), isEmpty);
    });

    test('with a second WAN in use the addresses are its DNS Server setting, not the first\'s (ID-721)', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('wan1_primary', '1');
      g.set('wan1_dns', '9.9.9.9');
      choose('wgc5');
      up(['wgc5']);
      await g.run();
      expect(carrierRules().every((r) => r.contains(' to 9.9.9.9 ')), isTrue);
      expect(carrierRules(), hasLength(2));
    });

    test('a device pinned to the same tunnel keeps its own rules, and `clear` takes out every rule and table', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      g.set('vpnc_dev_policy_list', '1>192.0.2.60>>5>');
      choose('wgc5');
      up(['wgc5']);
      final r = await g.run();
      expect('${r.stdout}', contains('guarded 1 of 1'));
      expect(g.rules(), containsAll(['90: from 192.0.2.60 lookup 205', '91: from 192.0.2.60 blackhole']));
      expect(carrierRules(), hasLength(4));
      await g.run(['clear']);
      expect(g.rules(), isEmpty);
      expect(g.table(205), isEmpty);
    });

    test('GUARD_CARRIER_ADDRS manages those addresses only, for a check on the router', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      choose('wgc5');
      up(['wgc5']);
      await g.run();
      final real = carrierRules();
      choose('wgc1');
      await g.run([], {'GUARD_CARRIER_ADDRS': '203.0.113.9'});
      expect(carrierRules().where((r) => r.contains('203.0.113.9')), hasLength(2));
      expect(carrierRules().where((r) => !r.contains('203.0.113.9')), unorderedEquals(real), reason: 'the router\'s own rules are not touched');
    });
  });
}
