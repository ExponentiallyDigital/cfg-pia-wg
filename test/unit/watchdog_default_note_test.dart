// The alert email's note about the default connection, run for real against a fake stock router
// (test/watchdog_harness.dart).
//
// Added to the kill switch line, straight after the pinned devices' names, "This tunnel is also the
// default connection, and devices that only follow the default are not covered by the guard" read as
// doubt about those devices, on a router where every device was pinned (Andrew, 2026-11-01). It is its
// own paragraph now, below the WHAT HAPPENED rows, and says who it is about.
//
// ID-844: it is said by tense. On 2026-12-12 PIA rotated the credentials of wgc5, the default connection, and the
// note said unpinned devices "can reach the internet without a VPN while this tunnel is down", which is true only of a
// tunnel switched off; up and not answering, they had no internet at all.

@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

const String kUse = "This tunnel is the router's default connection, used by every device not pinned to another tunnel.";
const String kUp = "$kUse If it stops answering, they have no internet until the watchdog rebuilds it. If it's switched off, "
    'they use your internet connection directly, without the VPN.';
const String kFixed = '$kUse While it was down, those devices had no internet, name lookups included, until it was working again.';
const String kDown = "$kUse While it isn't answering, those devices have no internet, name lookups included.";

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  setUp(() {
    if (shell != null) h = WatchdogHarness.create(shell: shell)!..captureMail();
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  /// The note's line in [mail], checked to be a paragraph of its own below the rows.
  int noteAt(String mail, String note) {
    final lines = mail.split('\n');
    final at = lines.indexOf(note);
    expect(at, greaterThan(0), reason: mail);
    expect(lines[at - 1], '', reason: 'a paragraph of its own');
    expect(lines.indexWhere((l) => l.startsWith('Interval: ')), lessThan(at), reason: 'below the rows, not among them');
    final killSwitch = lines.firstWhere((l) => l.startsWith('Kill switch: '));
    expect(killSwitch, isNot(contains('default connection')), reason: 'the kill switch line is about the pinned devices only');
    return at;
  }

  test('deployed: what happens to unpinned devices if it stops answering, and if it is switched off', () async {
    // wgc1's table in the harness's clientlist is 9.
    h.set('vpnc_default_wan', '9');
    final r = await h.run(mode: 'deploy');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    noteAt(h.mails.single, kUp);
  }, skip: skip);

  test('rebuilt: unpinned devices had no internet while it was down, name lookups included', () async {
    h.set('vpnc_default_wan', '9');
    h.tunnelUp(handshakeAgo: null);
    await h.run();
    expect(h.log, contains(startsWith('Reconfig SUCCESS')));
    noteAt(h.mails.single, kFixed);
  }, skip: skip);

  test('still down: unpinned devices have no internet, said in the present', () async {
    h.set('vpnc_default_wan', '9');
    h.tunnelUp(handshakeAgo: null);
    h.piaRejects();
    await h.run();
    final mail = h.mails.single;
    expect(mail, contains('could NOT be rebuilt'), reason: mail);
    noteAt(mail, kDown);
    expect(mail, isNot(contains('without a VPN while this tunnel is down')));
  }, skip: skip);

  // ID-844, E1 and E2: a rebuild that couldn't reach PIA's login blamed PIA ("This is usually at PIA's end") and put
  // curl's own output in the email ("failed to obtain PIA token (exit 6, HTTP 000, …)").
  group("a rebuild that can't reach PIA says why, in words", () {
    test("the router's own lookups down: not PIA's end, and no curl output in the email", () async {
      h.tunnelUp(handshakeAgo: null);
      h.systemDnsDown();
      h.routerResolverDown();
      await h.run();
      final error = h.log.lastWhere((l) => l.startsWith('ERROR: '));
      expect(error,
          "ERROR: Couldn't reach PIA's login service (couldn't look up the address). The router couldn't look up "
          "www.privateinternetaccess.com: its own name lookups aren't answering. The request never reached PIA, so this is "
          'not at PIA\'s end. The watchdog will try again.');
      expect(h.log, contains(startsWith('Token fetch: curl exit 6')), reason: "curl's own words stay in the router log");
      final mail = h.mails.single;
      expect(mail, contains("its own name lookups aren't answering"));
      expect(mail.split('\n').takeWhile((l) => !l.startsWith('ROUTER LOG')).join('\n'), isNot(contains('exit 6')),
          reason: "the email's own text, above the log it carries");
    }, skip: skip);

    test('control: with the router able to look PIA up, it stays at PIA\'s end', () async {
      h.tunnelUp(handshakeAgo: null);
      h.systemDnsDown();
      await h.run();
      expect(h.log.lastWhere((l) => l.startsWith('ERROR: ')), endsWith("This is usually at PIA's end; the watchdog will try again."));
    }, skip: skip);
  });

  // ID-844, E3: the event said only "devices pinned to it cannot look names up", when this tunnel's DNS is every unpinned
  // device's too.
  test("DNS still dead after a rebuild of the default connection: every unpinned device can't look names up", () async {
    h.set('vpnc_default_wan', '9');
    h.dns('fail');
    await h.run();
    await h.run();
    final event = h.mails.last.split('\n').firstWhere((l) => l.startsWith('Event: '));
    expect(event, endsWith('so devices pinned to it cannot look names up, and nor can any device not pinned to another tunnel, as '
        "this is the router's default connection"));
  }, skip: skip);

  test('control: a tunnel that is not the default says only its pinned devices', () async {
    h.set('vpnc_default_wan', '0');
    h.dns('fail');
    await h.run();
    await h.run();
    expect(h.mails.last.split('\n').firstWhere((l) => l.startsWith('Event: ')), endsWith('so devices pinned to it cannot look names up'));
  }, skip: skip);

  test('control: when it is not, there is no such paragraph', () async {
    h.set('vpnc_default_wan', '0');
    await h.run(mode: 'deploy');
    expect(h.mails.single, isNot(contains("default connection")));
  }, skip: skip);
}
