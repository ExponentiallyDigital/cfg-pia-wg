// test/unit/check_claims_verdicts_test.dart - check-claims.sh's verdicts name the safe answer exactly
// (ID-580).
//
// CONTEXT.md section 1: a check names what is safe by matching it exactly, and "anything but the bad
// value" is never safe. check-reboot.sh broke that rule and an 8-second leak passed (ID-578). The audit
// of check-claims.sh found five checks with the same shape; their judgements now live in one block of
// small functions, which these run on their own, each with the input that used to pass wrongly.
@Timeout(Duration(minutes: 1))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

const _noShell = 'no POSIX shell';

/// The verdict functions, as check-claims.sh defines them.
String _verdicts() {
  final s = File('scripts/check-claims.sh').readAsStringSync();
  final m = RegExp(r'^# ---- verdicts[\s\S]*?^# ---- end of verdicts', multiLine: true).firstMatch(s);
  expect(m, isNotNull, reason: 'check-claims.sh has a verdicts block');
  return m!.group(0)!;
}

void main() {
  final shell = findShell();

  Future<String> verdict(String call) async {
    final r = await runSh(shell!, ['-c', '${_verdicts()}\n$call']);
    return '${r.stdout}${r.stderr}'.trim();
  }

  test("DNS-pinned: a pinned device's DNS through its own tunnel, or refused; another tunnel is a leak", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('dns_verdict 1 "9.9.9.9 from 192.168.1.55 dev wgc1 table 9 uid 0"'), 'ok');
    expect(await verdict('dns_verdict 1 "RTNETLINK answers: Network is unreachable"'), 'ok');
    expect(await verdict('dns_verdict 1 "9.9.9.9 from 192.168.1.55 dev wgc5 table 5 uid 0"'), 'leak',
        reason: 'another tunnel used to count as safe');
    expect(await verdict('dns_verdict 1 "9.9.9.9 from 192.168.1.55 dev wgc10"'), 'leak', reason: 'wgc1 is not wgc10');
    expect(await verdict('dns_verdict gone "9.9.9.9 from 192.168.1.55 dev wgc1"'), 'leak', reason: 'a deleted profile has no tunnel');
  });

  // ID-936: none of these may read "nothing seen" as "nothing wrong".
  test("PINNED: a pinned device's own tunnel or a refusal, or the WAN with both filter rules there; nothing else", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('pin_verdict wgc1 1 0'), 'held');
    expect(await verdict('pin_verdict BLOCKED 1 0'), 'held');
    expect(await verdict('pin_verdict WAN 1 2'), 'filtered');
    expect(await verdict('pin_verdict WAN 1 1'), 'open', reason: 'TCP or UDP has no rule');
    expect(await verdict('pin_verdict WAN 1 0'), 'open');
    expect(await verdict('pin_verdict wgc5 1 2'), 'open', reason: 'the filter drops what leaves by the WAN, and no more');
    expect(await verdict('pin_verdict "" 1 2'), 'unread');
  });

  test('SETUP: no packet counted while a counting rule was wiped is not settled, never a pass', () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('doh_count_verdict 24 0'), 'counted');
    expect(await verdict('doh_count_verdict 24 2'), 'counted');
    expect(await verdict('doh_count_verdict 0 0'), 'none');
    expect(await verdict('doh_count_verdict 0 1'), 'unsettled');
    expect(await verdict('doh_count_verdict "" ""'), 'unread');
  });

  // The counting itself, on a fake firewall whose rules are wiped partway, as a DHCP lease did on 2026-12-19.
  test('SETUP: the count of encrypted lookups survives a firewall rebuild', () async {
    if (shell == null) return markTestSkipped(_noShell);
    final s = File('scripts/check-claims.sh').readAsStringSync().replaceAll('\r', '');
    final functions = RegExp(r'^doh_rules\(\)[\s\S]*?(?=^rebuild\(\))', multiLine: true).firstMatch(s)!.group(0)!;
    final dir = Directory.systemTemp.createTempSync('doh_watch_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // `rules` holds one packet count per rule. Each reading adds a step; step 3 wipes them, and step 6 ends the run.
    final script = '''
cd "\$1" || exit 1
iptables() {
  case "\$1" in
    -vxnL)
      N=\$((\$(cat step) + 1)); echo \$N > step
      [ \$N = 3 ] && : > rules
      [ \$N = 6 ] && : > stop
      sed 's/.*/& 0 RETURN tcp -- * * 0.0.0.0\\/0 192.0.2.10 tcp dpt:443/' rules
      sed 's/.*/echo \$((& + 5))/' rules > next; /bin/sh ./next > rules ;;
    -I) echo 0 >> rules ;;
    -D) [ -s rules ] && : > rules ;;
  esac
}
usleep() { :; }
VIPS=192.0.2.10; echo 0 > step; echo 0 > rules
${functions.replaceAll('/tmp/check-claims.stop', 'stop').replaceAll('/tmp/check-claims.doh', 'doh')}
doh_watch
cat doh
''';
    final r = await runSh(shell, ['-c', script, 'sh', shPath(dir.path)]);
    // Readings: 0, 5, (wiped; 5 carried), 0, 5, 10: fifteen in all, put back once.
    expect('${r.stdout}${r.stderr}'.trim(), '15 1');
  });

  // SRV-* (ID-815): a LAN device's reply to a VPN server's client goes by that server's own device, and nothing else.
  test("SRV: the server's own device only; a tunnel, the WAN, another server's device or a refusal is wrong", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('srv_verdict "10.6.0.2 from 192.168.1.20 dev wgs1" wgs1'), 'server');
    expect(await verdict('srv_verdict "10.6.0.2 from 192.168.1.20 dev wgs1 table 5" wgs1'), 'server');
    expect(await verdict('srv_verdict "10.6.0.2 from 192.168.1.20 dev wgc5" wgs1'), 'other', reason: 'the bug: into the tunnel');
    expect(await verdict('srv_verdict "10.6.0.2 from 192.168.1.20 via 198.51.100.1 dev eth0" wgs1'), 'other');
    expect(await verdict('srv_verdict "10.6.0.2 from 192.168.1.20 dev wgs10" wgs1'), 'other', reason: 'wgs1 is not wgs10');
    expect(await verdict('srv_verdict "RTNETLINK answers: Network is unreachable" wgs1'), 'other');
    expect(await verdict('srv_verdict "10.8.0.6 from 192.168.1.20 dev tun21" tun21'), 'server');
  });

  // CARRIER-* (ID-594): where a stand-in address goes under the user's choice of what carries the router's lookups.
  test('CARRIER: carried is exactly the chosen tunnel; refused is the kernel\'s own refusal; any other interface is a leak', () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('carrier_via_verdict "203.0.113.9 dev wgc5 src 10.116.1.223" wgc5'), 'carried');
    expect(await verdict('carrier_via_verdict "203.0.113.9 dev wgc5" wgc5'), 'carried');
    expect(await verdict('carrier_via_verdict "203.0.113.9 dev wgc1 src 10.1.1.1" wgc5'), 'other');
    expect(await verdict('carrier_via_verdict "203.0.113.9 dev wgc50 src 10.1.1.1" wgc5'), 'other', reason: 'wgc5 is not wgc50');
    expect(await verdict('carrier_via_verdict "203.0.113.9 via 198.51.100.1 dev eth0 src 198.51.100.36" wgc5'), 'other');
    expect(await verdict('carrier_down_verdict "RTNETLINK answers: Network is unreachable"'), 'refused');
    expect(await verdict('carrier_down_verdict "RTNETLINK answers: Permission denied"'), 'refused');
    expect(await verdict('carrier_down_verdict "prohibit 203.0.113.9"'), 'refused');
    expect(await verdict('carrier_down_verdict "203.0.113.9 via 198.51.100.1 dev eth0 src 198.51.100.36"'), 'leaked',
        reason: 'the WAN is the leak the refusing rule stops');
    expect(await verdict('carrier_down_verdict "203.0.113.9 dev wgc2 src 10.10.1.204"'), 'tunnel');
    expect(await verdict('carrier_down_verdict ""'), 'other');
  });

  test("TLS: only curl's certificate refusals pass; 35 is a handshake that failed before the certificate", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('tls_verdict 60; tls_verdict 51'), 'refused\nrefused');
    expect(await verdict('tls_verdict 35; tls_verdict 7; tls_verdict 28'), 'unanswered\nunanswered\nunanswered');
    expect(await verdict('tls_verdict 0; tls_verdict 6'), 'other\nother');
  });

  // HOLD-*: a connection from the router to the held address counts as a leak when its source is a WAN
  // address. Until ID-722 any `10.` source was read as a tunnel's, so behind a phone's carrier NAT, where
  // the WAN address is 10.x too, every leak counted as none and HOLD-control called the check blind
  // (measured 2026-11-25, the phone as the WAN).
  test('HOLD: a source is a tunnel\'s only when it is a wgc interface\'s address; a 10.x WAN address is the WAN', () async {
    if (shell == null) return markTestSkipped(_noShell);
    const tun = '"10.15.2.208 10.92.10.114"';
    expect(await verdict('hold_source_verdict 10.15.2.208 $tun'), 'tunnel');
    expect(await verdict('hold_source_verdict 10.92.10.114 $tun'), 'tunnel');
    expect(await verdict('hold_source_verdict 10.193.184.21 $tun'), 'wan', reason: 'a carrier-NAT WAN address used to count as a tunnel');
    expect(await verdict('hold_source_verdict 203.0.113.50 $tun'), 'wan');
    expect(await verdict('hold_source_verdict 192.168.1.60 $tun'), 'lan');
    expect(await verdict('hold_source_verdict 10.15.2.20 $tun'), 'wan', reason: 'a prefix of a tunnel address is not that address');
    expect(await verdict('hold_source_verdict 10.15.2.208 ""'), 'wan', reason: 'with no tunnel up, nothing is a tunnel');
  });

  test("ENABLE-broken: the app's ping must say FAIL; NOROUTE couldn't be aimed, and nothing isn't a failure", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('enable_broken_verdict FAIL'), 'pass');
    expect(await verdict('enable_broken_verdict NOROUTE'), 'unchecked', reason: 'used to pass');
    expect(await verdict('enable_broken_verdict ""'), 'fail', reason: 'used to pass');
    expect(await verdict('enable_broken_verdict OK'), 'fail');
  });

  test("GUARD-planted: gone only when the table was read and holds its tunnel", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('planted_verdict "default dev wgc1 scope link" 1 eth0'), 'gone');
    expect(await verdict('planted_verdict "default dev wgc1 scope link\n1.1.1.2 via 203.0.113.1 dev eth0" 1 eth0'), 'still');
    expect(await verdict('planted_verdict "" 1 eth0'), 'unread', reason: 'an unread table used to pass');
    expect(await verdict('planted_verdict "Error: ipv4: FIB table does not exist." 1 eth0'), 'unread');
  });

  test("GUARD-no91: with rule 91 gone, the device must be seen going out, by the WAN or a tunnel", () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('no91_verdict WAN; no91_verdict wgc5'), 'out\nout');
    expect(await verdict('no91_verdict BLOCKED'), 'refused');
    expect(await verdict('no91_verdict "1.1.1.1_from_192.168.1.55_garbage"'), 'other', reason: 'anything else used to pass');
  });

  // ID-585: the block sat after the TLS checks that call tls_verdict, so on the router each said
  // "tls_verdict: not found" and failed (2026-11-14). The functions above pass on their own either way.
  test('each verdict is defined before the script first calls it', () {
    final lines = File('scripts/check-claims.sh').readAsLinesSync();
    final defined = <String, int>{};
    for (var i = 0; i < lines.length; i++) {
      final m = RegExp(r'^(\w+_verdict)\(\)').firstMatch(lines[i]);
      if (m != null) defined[m.group(1)!] = i;
    }
    expect(defined, isNotEmpty);
    for (final MapEntry(key: name, value: at) in defined.entries) {
      final first = lines.indexWhere((l) => l.contains('$name ') && !l.startsWith('$name()') && !l.trimLeft().startsWith('#'));
      expect(first, greaterThan(at), reason: '$name is called on line ${first + 1}, before it is defined on line ${at + 1}');
    }
  });

  test("GUARD-merlin-start (ID-582): exactly the guard's rules back after a tunnel start; one short is missing", () async {
    if (shell == null) return markTestSkipped(_noShell);
    const before = '11409: from 192.168.1.55 prohibit\n9990: from 192.168.1.254 lookup main';
    expect(await verdict('merlin_back_verdict "$before" "$before"'), 'back');
    expect(await verdict('merlin_back_verdict "$before" "9990: from 192.168.1.254 lookup main"'), 'missing');
    expect(await verdict('merlin_back_verdict "$before" ""'), 'missing', reason: 'as the old wgclient-start left them');
    expect(await verdict('merlin_back_verdict "" ""'), 'unchecked', reason: 'nothing to check is not a pass');
  });

  test('HOLD-refuses (ID-636): held only with the rule in place and no connection out; a count that is not a number is not zero', () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('hold_verdict present 0'), 'held');
    expect(await verdict('hold_verdict present 8'), 'leaked', reason: 'the rule was there and 8 connections still left, as the filter table\'s did at a firewall rebuild');
    expect(await verdict('hold_verdict absent 0'), 'norule', reason: 'no connection with no rule is not a hold');
    expect(await verdict('hold_verdict absent 31'), 'norule');
    expect(await verdict('hold_verdict present ""'), 'unread', reason: 'a conntrack that printed nothing is not zero');
    expect(await verdict('hold_verdict present none'), 'unread');
    expect(await verdict('hold_verdict "" 0'), 'unread');
  });

  test('HOLD-control (ID-636): the control must see a leak with the rule off, or the check is blind', () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('hold_seen_verdict 16'), 'leak');
    expect(await verdict('hold_seen_verdict 0'), 'blind');
    expect(await verdict('hold_seen_verdict ""'), 'blind');
    expect(await verdict('hold_seen_verdict none'), 'blind');
  });

  test('TAKEOVER-merlin (ID-652): only the slot expected is right; the WAN, another tunnel and a refusal are each named', () async {
    if (shell == null) return markTestSkipped(_noShell);
    expect(await verdict('takeover_verdict "203.0.113.9 dev wgc4" wgc4'), 'right');
    expect(await verdict('takeover_verdict "203.0.113.9 dev wgc4 table 4" wgc4'), 'right');
    expect(await verdict('takeover_verdict "203.0.113.9 dev wgc3" wgc4'), 'other', reason: 'the first slot to start still holding the route is not the takeover');
    expect(await verdict('takeover_verdict "203.0.113.9 dev wgc40" wgc4'), 'other', reason: 'wgc4 is not wgc40');
    expect(await verdict('takeover_verdict "203.0.113.9 via 198.51.100.1 dev eth0" wgc4'), 'wan');
    expect(await verdict('takeover_verdict "RTNETLINK answers: Network is unreachable" wgc4'), 'refused');
    expect(await verdict('takeover_verdict "" wgc4'), 'wan', reason: 'nothing read is not the right slot');
  });

  test('the takeover check is for full mode only, uses two throwaway slots, and cleans them up whichever way it ends', () {
    final s = File('scripts/check-claims.sh').readAsStringSync();
    final quickExit = s.indexOf('[ "\$MODE" = quick ] && { summary');
    expect(quickExit, greaterThan(0));
    expect(s.indexOf('# ---- 7m.'), greaterThan(quickExit), reason: 'after quick has exited, so it runs only in full');
    expect(s, contains('takeover_clean\n  curllst_clear'), reason: 'the restore trap removes the slots if the run is stopped');
    expect(s, contains('TAKEOVER-first'));
  });

  test('the hold check places the rule through the guard, with the stand-in named outright, and cleans up after itself', () {
    final s = File('scripts/check-claims.sh').readAsStringSync();
    expect(s, contains('GUARD_HOLD_ADDRS=\$HA "\$HG" hold'));
    expect(s, contains('iptables -t raw -D OUTPUT -d 203.0.113.9 ! -o wgc+ -j DROP'), reason: 'the restore takes it out if the run is stopped');
    expect(s, contains('HOLD-control'), reason: 'a check that finds nothing is seen able to find a leak first');
  });
}
