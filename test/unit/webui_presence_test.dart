// test/unit/webui_presence_test.dart - scripts/webui-presence.ps1 gives the router's login only to the
// router whose certificate it was told (ID-945).
//
// It used to log in with certificate checks switched off. What the script does was run by hand on
// 2026-12-19 against a stand-in router: with no fingerprint and with a wrong one it stopped before the
// login, and the stand-in saw no request. This keeps the shape that run depended on.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final script = File('scripts/webui-presence.ps1').readAsStringSync();

  test('no request is made with certificate checks switched off', () {
    expect(script, isNot(contains('SkipCertificateCheck')));
    expect(script, isNot(contains('Invoke-WebRequest')));
    expect('HttpClientHandler()'.allMatches(script), hasLength(1), reason: 'one client, so one comparison for every connection');
  });

  test('the certificate is compared before the login is even asked for', () {
    final compared = script.indexOf('No login was asked for or sent."');
    expect(compared, isPositive);
    expect(script.indexOf('Read-Host'), greaterThan(compared));
  });

  test('a plain http address is refused', () {
    expect(script, contains(r"if ($Router -notmatch '^https://') { throw"));
  });
}
