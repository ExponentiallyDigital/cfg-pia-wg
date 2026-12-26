// Runs the real guard script under a POSIX shell, against the fake router in guard_harness.dart:
// the guard's rules for pinned devices, and its script text.
//
// The first behavioural test of router-side shell in this repo (BACKLOG ID-205 is the wider
// harness). String checks alone would have passed a script that re-added its rules on every run,
// which is exactly the kind of fault only running it finds. Skipped where no `sh` is on the PATH.

// Two minutes a test, not the default 30 s: these run real router scripts under a POSIX shell, and on
// Windows, with the split files running side by side, one took up to 20 s and some passed 30 (2026-10-01).
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'guard_harness.dart';

void main() {
  final g = GuardRouter();
  final shell = g.shell;

  setUp(g.setUp);
  tearDown(g.tearDown);

  // ID-364: rule 90 looks the device up in the guard's own table for its tunnel, 200 + slot. One that
  // looks up anything else - the firmware's table, as builds before 491 did through
  // suppress_prefixlength 0, or without it (ID-320) - is replaced, and counts as not guarded until it is.
  for (final old in ['lookup 9 suppress_prefixlength 0', 'lookup 9']) {
    test('guard.sh replaces a 90 rule that reads "$old" with one into its own table', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      File('${g.state.path}/rules').writeAsStringSync('90:\tfrom 192.0.2.50 $old\n91:\tfrom 192.0.2.50 blackhole\n');
      final r = await g.run();
      expect('${r.stdout}', contains('guarded 1 of 1'));
      expect(g.rules(), unorderedEquals(['90: from 192.0.2.50 lookup 201', '91: from 192.0.2.50 blackhole']));
    }, skip: shell == null ? 'no POSIX shell on the PATH' : null);
  }

  group('guard.sh', () {
    test('a device pinned to a WireGuard tunnel gets both rules', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      final r = await g.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}', contains('guarded 1'));
      expect(g.rules(), unorderedEquals([
        '90: from 192.0.2.50 lookup 201',
        '91: from 192.0.2.50 blackhole',
      ]));
      expect(g.log(), ['Fail-closed guard on for 192.0.2.50 (wgc1)']);
    });

    // ID-262: ROUTER LOG gave the address alone, where DEVICE ASSIGNMENT shows a name.
    test('the log names the device, as DEVICE ASSIGNMENT does, before its address', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      g.set('dhcp_staticlist', '<aa:bb:cc:00:00:50>192.0.2.50>>');
      g.set('custom_clientlist', '<TABLET>AA:BB:CC:00:00:50>0>0>>>');
      await g.run();
      expect(g.log(), ['Fail-closed guard on for TABLET 192.0.2.50 (wgc1)']);
      g.set('vpnc_dev_policy_list', '0>192.0.2.50>>0>');
      await g.run();
      expect(g.log().last, 'Fail-closed guard removed for TABLET 192.0.2.50');
    });

    test('a device with a reservation but no name of its own is named by its address', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      g.set('dhcp_staticlist', '<AA:BB:CC:00:00:50>192.0.2.50>>');
      await g.run();
      expect(g.log(), ['Fail-closed guard on for 192.0.2.50 (wgc1)']);
    });

    test('a second run changes nothing and logs nothing', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      await g.run();
      final before = g.rules();
      final r = await g.run();
      expect(r.exitCode, 0);
      expect(g.rules(), before, reason: 'the guard must not re-add rules it already holds');
      expect(g.log(), hasLength(1));
    });

    test('a device that stops being pinned loses its guard', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      await g.run();
      g.set('vpnc_dev_policy_list', '0>192.0.2.50>>0>');
      final r = await g.run();
      expect(r.exitCode, 0);
      expect(g.rules(), isEmpty);
      expect(g.log().last, 'Fail-closed guard removed for 192.0.2.50');
    });

    test('a device moved between tunnels is guarded for the new one only', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      await g.run();
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>5>');
      await g.run();
      expect(g.rules(), unorderedEquals([
        '90: from 192.0.2.50 lookup 205',
        '91: from 192.0.2.50 blackhole',
      ]));
    });

    test('no guard for a device on Internet, on the default, or on a VPN the app does not manage', () async {
      // Pinned to Internet (index 0), following the default (enabled 0), pinned to OpenVPN (3).
      g.set('vpnc_dev_policy_list', '1>192.0.2.51>>0><0>192.0.2.52>>9><1>192.0.2.53>>3>');
      final r = await g.run();
      expect('${r.stdout}', contains('guarded 0'));
      expect(g.rules(), isEmpty);
    });

    test('duplicates are reduced to one of each', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      File('${g.state.path}/rules').writeAsStringSync(
        '90:\tfrom 192.0.2.50 lookup 201\n'
        '90:\tfrom 192.0.2.50 lookup 201\n'
        '91:\tfrom 192.0.2.50 blackhole\n'
        '91:\tfrom 192.0.2.50 blackhole\n',
      );
      await g.run();
      expect(g.rules(), unorderedEquals([
        '90: from 192.0.2.50 lookup 201',
        '91: from 192.0.2.50 blackhole',
      ]));
    });

    test("the firmware's own rules are never touched", () async {
      g.set('vpnc_dev_policy_list', '0>192.0.2.50>>0>');
      const firmware = [
        '100: from 192.0.2.50 lookup 9',
        '1016: from all to 9.9.9.9 iif lo lookup 5',
        '10000: from all iif br0 lookup 5',
      ];
      File('${g.state.path}/rules').writeAsStringSync(firmware.map((l) => l.replaceFirst(': ', ':\t')).join('\n'));
      await g.run();
      await g.run(['clear']);
      expect(g.rules(), firmware);
    });

    test('clear removes every guard rule', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9><1>192.0.2.60>>5>');
      await g.run();
      expect(g.rules(), hasLength(4));
      final r = await g.run(['clear']);
      expect(r.exitCode, 0);
      expect(g.rules(), isEmpty);
    });

    test('a rule the router refuses is reported, not hidden', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      File('${g.state.path}/fail_add').writeAsStringSync('');
      final r = await g.run();
      expect(r.exitCode, isNot(0));
      expect('${r.stdout}', contains('failed 2'));
    });

    // ID-823: a last run time was once given from the router log, which the guard writes only when it adds a rule.
    test('every run records when it ran, what asked for it, and what it held, including one that changes nothing', () async {
      final stamp = RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d ');
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      await g.run();
      expect(g.last(), matches(stamp));
      expect(g.last(), endsWith(' run: guarded 1 of 1, servers 0, failed 0'));
      File('${g.state.path}/guard.last').deleteSync();
      await g.run(['soon']);
      expect(g.log(), hasLength(1), reason: 'the second run added nothing, so the router log has nothing new');
      expect(g.last(), endsWith(' soon: guarded 1 of 1, servers 0, failed 0'));
      await g.run(['clear']);
      expect(g.last(), endsWith(' clear: guarded 0 of 0, servers 0, failed 0'));
    });

    test('a run that fails still records itself, with what failed', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
      File('${g.state.path}/fail_add').writeAsStringSync('');
      await g.run();
      expect(g.last(), endsWith(' run: guarded 0 of 1, servers 0, failed 2'));
    });
  }, skip: shell == null ? 'no POSIX shell on the PATH' : null);

  group('the script text', () {
    // Measured free on a stock router 2026-09-30: the firmware uses 0, 100, 1016-1029, 32766 and 32767.
    // 88 and 89 were the guard's too until build 491 (ID-347); now it only takes them out (ID-364).
    test('adds rules only at 80, 90 and 91, which nothing else on the router uses; 80 only for the VPN servers\' ranges (ID-815)', () {
      final prios = RegExp(r'priority (\d+)').allMatches(kGuardScript).map((m) => m.group(1)).toSet();
      expect(prios, {'80', '90', '91'});
      final at80 = RegExp(r'^.*priority 80.*$', multiLine: true).allMatches(kGuardScript).map((m) => m.group(0)!.trim()).toList();
      expect(at80.every((l) => l.contains(r'to "$C"')), isTrue, reason: at80.join('\n'));
    });

    test('adds the drop rule before the tunnel rule, so a half-added guard fails closed', () {
      expect(kGuardScript.indexOf('blackhole priority 91 ||'), lessThan(kGuardScript.indexOf(r'lookup "$T" priority 90; then')));
    });

    // The whole point of the guard's own table (ID-364): nothing in it may leave by the WAN.
    test('copies only local routes into its tables, never one via the WAN, and keeps it that way', () {
      expect(kGuardScript, contains(r"KEEP=' dev (br|lo|wgs|tun)[0-9.]*( |$)'"));
      expect(kGuardScript, contains(r'LOCAL="$(ip route show table main | grep -E "$KEEP" | grep -vE "$WIDE")"'));
      expect(kGuardScript, contains(r'2>/dev/null | grep -vE "$KEEP"; ip route show table $T 2>/dev/null | grep -E "$WIDE"; }'));
      // Builds 460 to 490 looked the firmware's own table up through suppress_prefixlength 0, which let its WAN host routes
      // through (ID-347). The one suppress now is the VPN servers' rule (ID-815): main, only to their client ranges, and
      // only a range that overlaps no route out of the WAN.
      final suppress = RegExp(r'^.*suppress_prefixlength 0 priority.*$', multiLine: true).allMatches(kGuardScript).toList();
      expect(suppress, isNotEmpty);
      for (final m in suppress) {
        expect(m.group(0), contains(r'ip rule add from all to "$C" lookup main suppress_prefixlength 0 priority 80'));
      }
      expect(kGuardScript, contains(r'if echo "$SOVER" | grep -qxF "$C"; then echo "servers skipped $C"; continue; fi'));
    });

    test('numbers its tables as the app does', () {
      expect(kGuardScript, contains('200 + f[3]'));
      expect(guardTableForSlot(5), 205);
    });

    test('has LF line endings only', () => expect(kGuardScript.contains('\r'), isFalse));
  });
}
