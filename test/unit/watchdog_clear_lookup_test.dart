// test/unit/watchdog_clear_lookup_test.dart - the watchdog says so whenever it looks a name up in
// ordinary DNS although the user chose encrypted lookups (ID-928).
//
// ID-307's lookup() has always said it. Three lookups added since said nothing: the address the tunnel
// leaves from, for the email; the one that finds out whose end a failure is at (ID-844); and the one that
// records why an email failed. Each is run here for real, with the DoH server pointed at nothing.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

const _pia = 'www.privateinternetaccess.com';

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  setUp(() {
    if (shell != null) {
      h = WatchdogHarness.create(shell: shell)!
        ..tunnelUp(handshakeAgo: null)
        ..dohDown();
    }
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  WatchdogConfig config({bool doh = true}) => WatchdogConfig(
        slotIndex: 1,
        cronIntervalMinutes: 5,
        primaryIp: '8.8.8.8',
        secondaryIp: '1.1.1.1',
        piaUsername: 'p123456789',
        piaPassword: 'secret',
        dohUrl: doh ? 'https://freedns.controld.com/p1' : '',
        dohIp: doh ? '76.76.2.1' : '',
      );

  List<String> about(String host) => [for (final l in h.log) if (l.contains(host) && l.contains('in ordinary DNS,')) l];

  test('the email goes without the exit address rather than look PIA up in the clear for it', () async {
    h.captureMail();
    await h.run(config: config());
    expect(h.log.where((l) => l.startsWith('Reconfig SUCCESS')), hasLength(1), reason: h.log.join('\n'));
    expect(h.log.where((l) => l.startsWith('Encrypted lookup of $_pia') && l.contains('the email leaves out the address')), hasLength(1));
    expect(h.curls.where((u) => u.contains('get-location-info')), isEmpty);
    expect(h.mails, hasLength(1), reason: 'the email itself still goes');
  }, skip: skip);

  test('the lookup that finds out whose end a failure is at is logged', () async {
    h.systemDnsDown();
    await h.run(config: config());
    expect(about(_pia), ["Looking up $_pia in ordinary DNS, to find out whether the router's own lookups work"], reason: h.log.join('\n'));
  }, skip: skip);

  test('the lookup that records why an email failed is logged', () async {
    h.captureMail();
    File('${h.root.path}$kStockMailsendPath').writeAsStringSync('#!/bin/sh\necho "ERROR: no" >&2\nexit 1\n');
    await h.run(config: config());
    expect(about('smtp.example.com'), ['Looking up smtp.example.com in ordinary DNS, to record why the email failed'],
        reason: h.log.join('\n'));
  }, skip: skip);

  test('with no DoH server chosen the run says it once, and not again for each name', () async {
    h
      ..captureMail()
      ..systemDnsDown();
    await h.run(config: config(doh: false));
    expect(h.log.where((l) => l.startsWith('Name lookups are NOT encrypted')), hasLength(1), reason: h.log.join('\n'));
    expect(h.log.where((l) => l.contains('in ordinary DNS,')), isEmpty);
  }, skip: skip);
}
