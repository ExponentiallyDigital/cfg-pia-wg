// test/unit/guard_rules_test.dart - UNINSTALL's own list of the routing rules the guard scripts add (ID-935).
//
// The fallback UNINSTALL runs when a guard's script is missing had fallen behind the scripts: it knew nothing of the rules
// added by ID-753, ID-815, ID-636 and ID-652. So the list is read against the scripts here, and the commands are run.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:cfg_pia_wg/merlin_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import 'guard_harness.dart';

/// Every rule priority [script] uses, however it writes one: named outright, at the start of a "priority from action" line it
/// echoes, in a `for` list, or worked out from the slot number.
Set<int> prioritiesIn(String script) => {
      for (final m in RegExp(r'priority (\d+)').allMatches(script)) int.parse(m.group(1)!),
      for (final m in RegExp(r'echo "(\d{2,5}) \$').allMatches(script)) int.parse(m.group(1)!),
      for (final m in RegExp(r'for P in ([\d ]+); do').allMatches(script)) ...m.group(1)!.trim().split(' ').map(int.parse),
      for (final m in RegExp(r'\$\(\((\d+) \+ 200 \* N\)\)').allMatches(script))
        for (var n = 1; n <= 5; n++) int.parse(m.group(1)!) + 200 * n,
      for (final m in RegExp(r'\$\(\((\d+) - N\)\)').allMatches(script))
        for (var n = 1; n <= 5; n++) int.parse(m.group(1)!) - n,
    };

void main() {
  group('the list names every priority the script uses', () {
    test('stock', () {
      final used = prioritiesIn(kGuardScript);
      expect(used, containsAll([80, 88, 89, 90, 91, 1010, 1011]), reason: 'the scan reads the script');
      expect(used.difference(kStockGuardRules.keys.toSet()), isEmpty);
    });

    test('Merlin', () {
      final used = prioritiesIn(kMerlinGuardScript);
      expect(used, containsAll([1010, 1011, 1045, 1049, 9990, 11409, 12209]), reason: 'the scan reads the script');
      expect(used.difference(kMerlinGuardRules.keys.toSet()), isEmpty);
    });

    test('control: a priority added to a script and not to the list is found', () {
      final used = prioritiesIn('$kGuardScript\nip rule add from "\$IP" lookup 7 priority 77\n');
      expect(used.difference(kStockGuardRules.keys.toSet()), {77});
    });
  });

  group('on a router', () {
    final g = GuardRouter();
    final skip = g.shell == null ? 'no POSIX shell on the PATH' : null;
    setUp(g.setUp);
    tearDown(g.tearDown);

    Future<String> sh(String cmd) async {
      final f = File('${g.dir.path}/cmd.sh')..writeAsStringSync('PATH="${shPath('${g.dir.path}/bin')}:\$PATH"\n$cmd\n');
      final r = await runSh(g.shell!, [f.path], environment: {'STATE': g.state.path});
      return '${r.stdout}'.trim();
    }

    /// The rules of the user's own, at the app's priorities and beside them, that must be there afterwards.
    const theirs = [
      '90: from all fwmark 0x1 lookup 250',
      '1010: from 192.0.2.9 lookup main',
      '10000: from all iif br0 lookup 5',
      '11409: from 192.0.2.8 lookup wgc1',
    ];
    const ours = [
      '80: from all to 10.6.0.0/24 lookup main suppress_prefixlength 0',
      '88: from 192.0.2.50 lookup main',
      '90: from 192.0.2.50 lookup 201',
      '90: from 192.0.2.51 lookup 9 suppress_prefixlength 0',
      '91: from 192.0.2.50 blackhole',
      '1010: from all to 203.0.113.9 iif lo lookup 205',
      '1010: from all to 203.0.113.8 iif lo lookup main',
      '1011: from all to 203.0.113.9 iif lo prohibit',
      '1010: from all to 203.0.113.7 iif lo lookup wgc3',
      '1047: from all to 203.0.113.9 iif lo lookup wgc3',
      '9990: from 192.0.2.1 lookup main',
      '11409: from 192.0.2.50 prohibit',
    ];

    test("counts and removes the app's rules, and leaves the user's at the same priorities", () async {
      File('${g.state.path}/rules').writeAsStringSync([for (final r in [...ours, ...theirs]) '${r.replaceFirst(': ', ':\t')} \n'].join());
      expect(await sh(countGuardRulesCommand(kAllGuardRules)), '${ours.length}');
      // Each is removed by its own whole text: the stand-in takes out the first rule matching what it is told, and real `ip`
      // the first matching all of it.
      File('${g.dir.path}/bin/ip').writeAsStringSync('#!/bin/sh\n'
          'R="\$STATE/rules"\n'
          '[ "\$2" = show ] && { cat "\$R"; exit 0; }\n'
          'shift 3; P="\$1"; shift\n'
          'awk -v want="\$P: \$*" \'{ l = \$0; \$1 = \$1 } !d && \$0 == want { d = 1; next } { print l }\' "\$R" > "\$R.new" && mv "\$R.new" "\$R"\n');
      await sh(removeGuardRulesCommand(kAllGuardRules));
      expect([for (final r in g.rules()) r.trim()], theirs);
      expect(await sh(countGuardRulesCommand(kAllGuardRules)), '0');
    }, skip: skip);

    test("Merlin's holds in the raw table are counted and taken out, and nobody else's", () async {
      File('${g.state.path}/raw').writeAsStringSync('-P OUTPUT ACCEPT\n'
          '-A OUTPUT -d 203.0.113.9/32 ! -o wgc+ -j DROP\n'
          '-A OUTPUT -d 203.0.113.9/32 -p udp -j DROP\n');
      File('${g.dir.path}/bin/iptables').writeAsStringSync('#!/bin/sh\n'
          'shift 2; R="\$STATE/raw"\n'
          'if [ "\$1" = -S ]; then cat "\$R"; else shift; grep -vxF -- "-A \$*" "\$R" > "\$R.new"; mv "\$R.new" "\$R"; fi\n');
      expect(await sh(kCountRawHoldsCommand), '1');
      await sh(kRemoveRawHoldsCommand);
      expect(await sh(kCountRawHoldsCommand), '0');
      expect(File('${g.state.path}/raw').readAsStringSync(), contains('-p udp -j DROP'));
    }, skip: skip);
  });
}
