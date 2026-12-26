// test/unit/watchdog_alert_facts_test.dart - what the alert email says, from the real script against a fake stock router (ID-885 to ID-888).
//
// Every fact the email states is read back from the thing it comes from, and a fact the script could not read is not in the email: not
// a blank, not a guess. The script runs for real (test/watchdog_harness.dart); only the router's commands are stand-ins.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  /// A test that is skipped where there is no shell.
  void t(String name, Future<void> Function() body) => test(name, body, skip: skip);

  setUp(() {
    if (shell != null) h = WatchdogHarness.create(shell: shell)!..captureMail();
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  /// The status file as the last good check leaves it, [secondsAgo] ago.
  void lastGood(int secondsAgo) =>
      h.tmp('watchdog_last_ping_success_wgc1').writeAsStringSync('${_now() - secondsAgo} 2026-12-18 05:01:09\n');

  void upSince(int secondsAgo) => h.tmp('watchdog_up_since_wgc1').writeAsStringSync('${_now() - secondsAgo}\n');

  String tmpText(String name) => h.tmp(name).existsSync() ? h.tmp(name).readAsStringSync() : '';

  String tile(List<String> lines, String label) {
    final at = lines.indexOf(label);
    expect(at, isNonNegative, reason: lines.join('\n'));
    return lines.sublist(at + 1).takeWhile((l) => l != 'WHAT HAPPENED' && !l.startsWith('Reconnected') && !l.startsWith('Attempt')).join('\n');
  }

  group('a rebuild that worked (SUCCESS)', () {
    Future<List<String>> rebuilt() async {
      h.tunnelUp(handshakeAgo: null);
      lastGood(306);
      // A minute over 3d 4h: the two times are read from the clock apart, and a second between them showed 3d 3h.
      upSince(306 + 3 * 86400 + 4 * 3600 + 60);
      File('${h.root.path}/tmp/watchdog_last_server_wgc1').writeAsStringSync('Server-11502-1b 89.34.126.10:1337\n');
      final r = await h.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      return mailLines(h.mails.single);
    }

    t('says how long it was down, since when, and how long the tunnel had been up before', () async {
      final lines = await rebuilt();
      expect(lines, contains('Tunnel was down for'));
      final down = tile(lines, 'Tunnel was down for');
      expect(down, contains(RegExp(r'^\d+m \d\ds$', multiLine: true)));
      expect(down, contains('last seen good 2026-12-18 05:01:09'));
      expect(down, contains('tunnel was up for 3d 4h'));
    });

    t('names the server, its ping, the one before and where traffic now leaves from (ID-886)', () async {
      final lines = await rebuilt();
      final to = tile(lines, 'Reconnected to');
      expect(to, startsWith('server-51'));
      expect(to, contains('12 ms ping to the server'));
      expect(to, contains('192.0.2.51:1337'));
      expect(to, contains('was Server-11502-1b 89.34.126.10:1337'));
      expect(to, contains('traffic now exits from 203.0.113.27, Auckland, New Zealand'));
    });

    t('the checks it ran are ticked, and the timeline ends on the tunnel being back', () async {
      final lines = await rebuilt();
      final at = lines.indexOf('CHECKS AFTER THE REBUILD');
      expect(at, isNonNegative, reason: lines.join('\n'));
      final checks = lines.sublist(at + 1, at + 4);
      expect(checks[0], endsWith('Handshake with server-51 completed'));
      expect(checks[1], endsWith('Name lookups are answered through the tunnel'));
      expect(checks[2], endsWith('A request through the tunnel reached PIA and came back from 203.0.113.27'));
      for (final c in checks) {
        expect(c, startsWith('\u2713'), reason: 'a tick');
      }
      final timeline = lines.sublist(lines.indexOf('TIMELINE'), lines.indexOf('ROUTER')).join('\n');
      expect(timeline, contains('Last seen good'));
      expect(timeline, contains('Connectivity lost; reconfiguring (attempt #1)'));
      expect(timeline, contains(RegExp(r'VPN is now active and operating again on server-51\. This VPN was down for \d+m \d\ds')));
    });

    t('what it learned is kept for the next alert, and the outage is over', () async {
      await rebuilt();
      expect(tmpText('watchdog_last_server_wgc1').trim(), 'server-51 192.0.2.51:1337');
      expect(int.parse(tmpText('watchdog_up_since_wgc1').trim()), closeTo(_now(), 5), reason: 'up from now');
      expect(h.tmp('watchdog_first_fail_wgc1').existsSync(), isFalse);
      expect(h.tmp('watchdog_wan_down_wgc1').existsSync(), isFalse);
    });

    // A fact the script cannot read is left out, never filled in (ID-886).
    t('a failed exit lookup leaves the address out and says the request got no answer', () async {
      File('${h.state.path}/no_exit_lookup').writeAsStringSync('1');
      final lines = await rebuilt();
      expect(tile(lines, 'Reconnected to'), isNot(contains('traffic now exits')));
      expect(lines.join('\n'), contains('A request through the tunnel to PIA got no answer'));
    });

    t('with nothing recorded, no duration, no previous server and no uptime are made up', () async {
      h.tunnelUp(handshakeAgo: null);
      await h.run();
      final lines = mailLines(h.mails.single);
      final down = tile(lines, 'Tunnel was down for');
      expect(down, contains('unknown'));
      expect(down, contains('no successful check since the router last rebooted'));
      expect(down, isNot(contains('tunnel was up for')));
      expect(tile(lines, 'Reconnected to'), isNot(contains('was ')));
      expect(lines.join('\n'), isNot(contains('This VPN was down for')));
    });
  });

  group('a rebuild that failed (FAILED)', () {
    t('names a cause only when the failure names it, and says when the next attempt is', () async {
      h.tunnelUp(handshakeAgo: null);
      lastGood(125);
      h.piaDown();
      await h.run();
      final mail = h.mails.single;
      final text = mailPlain(mail);
      expect(text, contains('LIKELY CAUSE'));
      expect(text, contains("PIA's login service isn't answering. This is at PIA's end and usually fixes itself."));
      final rows = mailRows(mail);
      final next = rows.firstWhere((l) => l.startsWith('Next attempt: '));
      final m = RegExp(r'^Next attempt: approximately (\d\d):(\d\d), in (\d+) minutes$').firstMatch(next);
      expect(m, isNotNull, reason: next);
      expect(int.parse(m![2]!) % 5, 0, reason: 'a tick of */5');
      expect(int.parse(m[3]!), inInclusiveRange(5, 10));
      expect(rows, contains('Attempt: 1 since the last success'));
      final lines = mailLines(mail);
      expect(tile(lines, 'Attempt'), contains('since the last success'));
      final timeline = lines.sublist(lines.indexOf('TIMELINE'), lines.indexOf('ROUTER')).join('\n');
      expect(timeline, contains('Attempt #1 failed'));
      expect(timeline, contains(RegExp(r'Next attempt at approximately \d\d:\d\d, in \d+ minutes')));
    });

    t('a failure it cannot name has no likely cause', () async {
      h.tunnelUp(handshakeAgo: null);
      h.neverHandshakes();
      await h.run();
      final text = mailPlain(h.mails.single);
      expect(text, contains('could NOT be rebuilt'));
      expect(text, isNot(contains('LIKELY CAUSE')));
    });

    t('a refused login says so, and keeps the first failed check for the next alert', () async {
      h.tunnelUp(handshakeAgo: null);
      h.piaRejects();
      await h.run();
      expect(mailPlain(h.mails.single), contains('PIA turned the login down'));
      // A code, which the next email says in its own language (ID-1092).
      expect(tmpText('watchdog_first_fail_wgc1').trim().split('\n').last, 'silent');
      expect(mailPlain(h.mails.single), contains('no handshake, and both pings failed (8.8.8.8, 1.1.1.1)'));
    });
  });

  // ID-887: a WAN outage sends no email and is not the tunnel's fault; it is written down for the alert that follows.
  group('a WAN outage', () {
    t('is written down by each run that finds it, and sends nothing', () async {
      h.tunnelUp(handshakeAgo: null);
      h.wan(false);
      await h.run();
      final first = tmpText('watchdog_wan_down_wgc1').trim().split('\n');
      expect(first, hasLength(3));
      expect(first[2], '1');
      expect(h.mails, isEmpty);
      await h.run();
      final second = tmpText('watchdog_wan_down_wgc1').trim().split('\n');
      expect(second[0], first[0], reason: 'the outage began when the first run found it');
      expect(second[2], '2');
      expect(h.log, contains('no Internet on WAN interface, exiting.'));
    });

    t('is one entry in the next alert, which keeps it when the alert is a failure', () async {
      h.tunnelUp(handshakeAgo: null);
      h.wan(false);
      await h.run();
      await h.run();
      h.wan(true);
      h.piaDown();
      await h.run();
      final timeline = mailLines(h.mails.single);
      final entry = timeline.firstWhere((l) => l.contains('The router had no internet on its WAN'));
      expect(entry, contains('2 check(s) found it down'));
      expect(tmpText('watchdog_wan_down_wgc1'), isNotEmpty, reason: 'the next alert still belongs to the same outage');
    });

    t('is cleared by the SUCCESS that ends the outage', () async {
      h.tunnelUp(handshakeAgo: null);
      h.wan(false);
      await h.run();
      h.wan(true);
      await h.run();
      expect(mailLines(h.mails.single).join('\n'), contains('The router had no internet on its WAN'));
      expect(h.tmp('watchdog_wan_down_wgc1').existsSync(), isFalse);
    });

    t('is cleared by a healthy check, which has no outage to report', () async {
      h.tunnelUp(handshakeAgo: null);
      h.wan(false);
      await h.run();
      h.tunnelUp(handshakeAgo: 30);
      h.wan(true);
      await h.run();
      expect(h.tmp('watchdog_wan_down_wgc1').existsSync(), isFalse);
      expect(h.mails, isEmpty);
    });

    t('a deploy run does not write one', () async {
      h.tunnelUp(handshakeAgo: null);
      h.wan(false);
      await h.run(mode: 'deploy');
      expect(h.tmp('watchdog_wan_down_wgc1').existsSync(), isFalse);
    });
  });

  group('a tunnel that mended itself (RECOVERED)', () {
    t('has no rebuild to check, counts the failed attempts, and starts the uptime again', () async {
      h.backoff(2, 60);
      lastGood(700);
      await h.run();
      final lines = mailLines(h.mails.single);
      expect(mailPlain(h.mails.single), contains('RECOVERED'));
      expect(lines, isNot(contains('CHECKS AFTER THE REBUILD')));
      expect(tile(lines, 'Failed rebuilds'), startsWith('2'));
      expect(lines.join('\n'), contains('The tunnel passed its check again without a rebuild.'));
      expect(int.parse(tmpText('watchdog_up_since_wgc1').trim()), closeTo(_now(), 5));
    });
  });

  group('a healthy check', () {
    t('starts the clock on the uptime once, and leaves it alone after', () async {
      await h.run();
      final first = tmpText('watchdog_up_since_wgc1');
      expect(first, isNotEmpty);
      upSince(1000);
      final fixed = tmpText('watchdog_up_since_wgc1');
      await h.run();
      expect(tmpText('watchdog_up_since_wgc1'), fixed);
      expect(h.mails, isEmpty);
    });
  });

  // ID-888: the ending follows how this copy of the app was got, written to the router when the watchdog was deployed.
  group('the ending', () {
    t('a copy bought from a store asks for a review, and only that', () async {
      h.set('wgc1_wd_store_bought', '1');
      h.tunnelUp(handshakeAgo: null);
      await h.run();
      final mail = h.mails.single;
      expect(mail, contains('REVIEW ON PLAY STORE'));
      expect(mail, contains('REVIEW ON APP STORE'));
      expect(mail, isNot(contains('DONATE WITH PAYPAL')));
      expect(mail, isNot(contains('SUPPORT ON PATREON')));
    });

    t('a copy built without a store key asks for a donation, and only that', () async {
      h.set('wgc1_wd_store_bought', '0');
      h.tunnelUp(handshakeAgo: null);
      await h.run();
      final mail = h.mails.single;
      expect(mail, contains('DONATE WITH PAYPAL'));
      expect(mail, contains('SUPPORT ON PATREON'));
      expect(mail, isNot(contains('REVIEW ON PLAY STORE')));
    });

    t('a script that was never told asks for a donation, as a self-built copy does', () async {
      h.tunnelUp(handshakeAgo: null);
      await h.run();
      expect(h.mails.single, contains('DONATE WITH PAYPAL'));
      expect(h.mails.single, isNot(contains('REVIEW ON')));
    });

    t('control: a script with the flag test taken out is seen, so these checks can fail', () async {
      h.set('wgc1_wd_store_bought', '1');
      h.tunnelUp(handshakeAgo: null);
      await h.run(edit: (s) => s.replaceAll('if [ "\$STOREBOUGHT" = "1" ]; then h_ending_review; else h_ending_donation; fi', 'h_ending_donation'));
      expect(h.mails.single, contains('DONATE WITH PAYPAL'));
      expect(h.mails.single, isNot(contains('REVIEW ON PLAY STORE')));
    });
  });

  group('a deploy', () {
    t('that finds the tunnel up sends one tile, the server it is on, and no timeline', () async {
      await h.run(mode: 'deploy');
      final lines = mailLines(h.mails.single);
      expect(lines, contains('Connected to'));
      expect(lines, isNot(contains('TIMELINE')));
      expect(lines, isNot(contains('Tunnel was down for')));
      expect(mailPlain(h.mails.single), contains('WATCHDOG DEPLOYED'));
    });
  });
}
