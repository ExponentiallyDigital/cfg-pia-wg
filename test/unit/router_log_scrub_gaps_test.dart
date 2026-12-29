// What the security review of build 632 found getting past the redaction (ID-1170): names a device no longer has, the
// mail server, a name split across two router-log lines, and a different letter case. Names here are invented.
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_log_scrub.dart';
import 'package:cfg_pia_wg/router_watchdog.dart' show splitForSyslog;
import 'package:flutter_test/flutter_test.dart';

const NetworkNames _none = (devices: {}, hosts: {});

String _scrub(String text, [NetworkNames names = _none]) => scrubRouterLog(text, names: names).text;

String _syslog(String message) => 'Dec 26 14:02:11 cfg-pia-wg: $message';

void main() {
  group('a name a device no longer has', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l = lookupAppLocalizations(locale);
      test('is taken out of a rename, a cleared name and a delete (${locale.languageCode})', () {
        final log = [
          _syslog(l.devRenamed('Lounge Tablet', 'Study Tablet')),
          '[14:02:11] ${l.devNameCleared('Old Speaker', 'ESP_1234')}',
          _syslog(l.deletedRecord('Spare Phone')),
          _syslog(l.reservationsRemoved(2, 'Hall Camera, Porch Camera')),
          _syslog(l.devInternetAccess('Games Box', 'x')),
          // The same names again, in a line of the firmware's.
          'Dec 26 14:03:00 kernel: Lounge Tablet and Spare Phone left',
        ].join('\n');
        final out = _scrub(log);
        for (final name in ['Lounge Tablet', 'Study Tablet', 'Old Speaker', 'ESP_1234', 'Spare Phone', 'Hall Camera', 'Porch Camera', 'Games Box']) {
          expect(out, isNot(contains(name)), reason: name);
        }
        expect(out.split('\n'), hasLength(6));
      });
    }

    // Arabic and Russian word it by the number's last digits, so each ending is tried (ID-1261).
    test('is taken out when three or more reservations go, whatever the count', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l = lookupAppLocalizations(locale);
        for (final count in [for (var n = 1; n <= 26; n++) n, 100, 101, 102, 103, 111]) {
          final out = _scrub(_syslog(l.reservationsRemoved(count, 'Hall Camera, Porch Camera, Gate Camera')));
          for (final name in ['Hall Camera', 'Porch Camera', 'Gate Camera']) {
            expect(out, isNot(contains(name)), reason: '${locale.languageCode} $count $name');
          }
        }
      }
    });

    test('is taken out of a move, in either log', () {
      final out = _scrub('${_syslog('Lounge Tablet: Internet -> wgc1 reassigned')}\n[14:02:11]   Spare Phone: wgc1 -> Internet');
      expect(out, isNot(contains('Lounge Tablet')));
      expect(out, isNot(contains('Spare Phone')));
      expect(out, contains('wgc1'));
    });
  });

  test('an arrow in another line makes no name of what is before it', () {
    final log = '${_syslog('wgc1: handshake -> stale')}\n${_syslog('DNS: wan0_dns1_x -> 9.9.9.9')}\n[14:02:11] Region: a -> b';
    final out = _scrub(log);
    expect(out, isNot(contains('<device-')));
  });

  test('the mail server is taken out of the probe, certificate and diagnostic lines', () {
    final out = _scrub([
      _syslog('SMTP probe mail.example.org:465: depth=0 O = Example Household, CN = *.example.org|verify ok'),
      _syslog('SMTP certificate mail.example.org:465: CN=mail.example.org'),
      _syslog('wgc1: Email diag: resolv.conf [none] via unknown; mail.example.org resolves to [nothing]'),
      _syslog('wgc1: Fault email not sent: could not reach mail.example.org'),
    ].join('\n'));
    expect(out, isNot(contains('example.org')));
    expect(out, isNot(contains('Example Household')));
    expect(out, contains('verify ok'));
  });

  test('a name split across two router-log lines is taken out of both', () {
    const name = 'Kitchen Display Panel';
    // Long enough that the split falls inside the name.
    final pieces = splitForSyslog('${'x ' * 30}$name and more', max: 70);
    expect(pieces, hasLength(2));
    expect(pieces.first, isNot(contains(name)), reason: 'the name really is split');
    final out = _scrub(pieces.map(_syslog).join('\n'), (devices: {name}, hosts: {}));
    for (final part in ['Kitchen', 'Display', 'Panel']) {
      expect(out, isNot(contains(part)), reason: part);
    }
    expect(out.split('\n'), hasLength(2));
  });

  test('an old name is taken out of the guard\'s own lines and of the not-held lines', () {
    final log = [
      _syslog(englishL10n.writtenNotHeldNames('the guard misses 1 device', 'Attic Camera').replaceAll('the Internet', 'the internet')),
      _syslog('Fail-closed guard: Den Speaker 192.168.1.23 is assigned to a VPN profile that no longer exists, so it is kept off the Internet'),
      _syslog('Fail-closed guard on for Lounge Tablet 192.168.1.20 (wgc1)'),
      _syslog('Fail-closed guard removed for Spare Phone 192.168.1.21'),
      _syslog('Fail-closed guard: Old Speaker 192.168.1.22 is pinned to a VPN profile that no longer exists, so it is kept off the internet'),
      _syslog(englishL10n.writtenNotHeldNames('the guard misses 1 device', 'Hall Camera, Porch Camera')),
      _syslog(englishL10n.stoppedOffTailNames('Not stopped.', 'Gate Camera')),
      'Dec 26 14:03:00 kernel: Lounge Tablet, Spare Phone, Old Speaker left',
    ].join('\n');
    final out = _scrub(log);
    for (final name in ['Attic Camera', 'Den Speaker', 'Lounge Tablet', 'Spare Phone', 'Old Speaker', 'Hall Camera', 'Porch Camera', 'Gate Camera']) {
      expect(out, isNot(contains(name)), reason: name);
    }
  });

  test('a certificate\'s owner is taken out of the later parts of a split line', () {
    final out = _scrub([
      _syslog('(1/2) SMTP probe mail.example.org:465: depth=1 verify ok'),
      _syslog('(2/2) depth=0 O = Example Household, L = Anytown, CN = mail.example.org'),
    ].join('\n'));
    expect(out, isNot(contains('Example Household')));
    expect(out, isNot(contains('Anytown')));
  });

  test('a name in another letter case is taken out', () {
    final out = _scrub('ddns: update ok myhome.example.net for LOUNGE TABLET', (devices: {'Lounge Tablet'}, hosts: {'MyHome.example.net'}));
    expect(out.toLowerCase(), isNot(contains('myhome')));
    expect(out.toLowerCase(), isNot(contains('lounge tablet')));
  });
}
