// Behaviour that a fault put into the watchdog script changed and no test noticed (ID-1154): each test here fails with
// its fault in.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  setUp(() {
    if (shell != null) h = WatchdogHarness.create(shell: shell)!;
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  /// Makes the mailer fail, as an SMTP server that refuses the message does.
  void mailerFails() => File('${h.root.path}$kStockMailsendPath').writeAsStringSync('#!/bin/sh\necho refused >&2\nexit 1\n');

  test('a failed rebuild\'s email says when the next attempt is', () async {
    h.captureMail();
    h.tunnelUp(handshakeAgo: null);
    h.piaRejects();
    await h.run();
    expect(h.mails, hasLength(1), reason: h.log.join('\n'));
    expect(h.mails.single, contains('next attempt at approximately'));
  }, skip: skip);

  test('an alert that cannot be sent leaves no temporary file behind', () async {
    h.captureMail();
    mailerFails();
    h.tunnelUp(handshakeAgo: null);
    await h.run();
    await h.run(mode: 'fault', args: ['guard.sh is damaged']);
    // curl's own error file is kept from run to run; the mailer's and the SMTP probe's are not.
    expect(h.tmpFiles.where((f) => f.startsWith('wd_smtp') || (f.startsWith('mail_fault') && f.endsWith('.err'))), isEmpty,
        reason: h.tmpFiles.join(' '));
  }, skip: skip);

  test('a login that answers with no status at all is reported as answering nothing', () async {
    h.tunnelUp(handshakeAgo: null);
    final curl = File('${h.root.path}/bin/curl');
    final good = curl.readAsStringSync();
    const login = r'*generateToken*)';
    expect(good, contains(login));
    curl.writeAsStringSync(good.replaceFirst(login, '$login\n    echo "curl: a warning" >&2; [ -n "\$fmt" ] && printf \' exit=0 connects=1 err=\'; exit 0 ;;\n  never-$login'));
    await h.run();
    expect(h.log.join('\n'), contains('answered HTTP with nothing'), reason: h.log.join('\n'));
  }, skip: skip);

  test('a mail server that cannot be looked up over encrypted DNS is named in the log', () async {
    h.captureMail();
    h.tunnelUp(handshakeAgo: null);
    h.dohDown();
    await h.run(
        config: WatchdogConfig(
            slotIndex: 1,
            cronIntervalMinutes: 5,
            primaryIp: '8.8.8.8',
            secondaryIp: '1.1.1.1',
            piaUsername: 'p123456789',
            piaPassword: 'secret',
            dohUrl: 'https://freedns.controld.com/p1',
            dohIp: '76.76.2.1'));
    expect(h.log.join('\n'), contains('Could not resolve smtp.example.com over encrypted DNS'), reason: h.log.join('\n'));
  }, skip: skip);

  test('a time of day worked out across midnight is not negative', () async {
    final script = h.script();
    final body = RegExp(r'^tod_secs\(\) \{\n.*?^\}\n', multiLine: true, dotAll: true).firstMatch(script)![0]!;
    // A moment 100 seconds before today's midnight, however late in the day this runs.
    final r = await h.runSnippet('$body'
        'set -- \$(date \'+%H %M %S\'); S=\$(( \${1#0} * 3600 + \${2#0} * 60 + \${3#0} ))\n'
        'tod_secs \$(( \$(date +%s) - S - 100 ))\n');
    final secs = int.parse('${r.stdout}'.trim());
    expect(secs, inInclusiveRange(86400 - 103, 86400 - 97), reason: '${r.stdout}${r.stderr}');
  }, skip: skip);
}
