// test/unit/mail_eof_test.dart - a Merlin alert email that was accepted is not reported as failed (ID-758).
//
// Found 2026-11-29 by Andrew: the SUCCESS alert reached his inbox at 3:26 am and the router log said "Email FAILED (mailer exit=1)" at
// 3:26:21. Gmail closes the TLS connection after QUIT without a close_notify; OpenSSL 3 reports that as error 0A000126 and `s_client`
// exits 1, and BusyBox sendmail says "helper exited (1)". A real failure keeps its exit status.

import 'dart:io';

import 'package:cfg_pia_wg/router_watchdog.dart' show kMailCmdMerlinShell, mailAcceptedDespiteEof;
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

/// What the router's log kept of that mailer's stderr, lines joined by `|`.
const _logged = 'Connecting to 74.125.24.108|depth=2 C=US, O=Google Trust Services LLC, CN=GTS Root R4|verify return:1|'
    'depth=1 C=US, O=Google Trust Services, CN=WE2|verify return:1|depth=0 CN=smtp.gmail.com|verify return:1|'
    '107212F7:error:0A000126:lib(20)::reason(294):ssl/record/rec_layer_s3.c:703:|sendmail: helper exited (1)|';

void main() {
  group('mailAcceptedDespiteEof', () {
    test('the stderr of the 2026-11-29 alert, which was delivered, is accepted', () {
      expect(mailAcceptedDespiteEof(1, _logged), isTrue);
      expect(mailAcceptedDespiteEof(1, _logged.replaceAll('|', '\n')), isTrue, reason: 'as the file holds it');
    });

    test('anything else sendmail says is still a failure', () {
      expect(mailAcceptedDespiteEof(1, '${_logged}sendmail: unexpected reply: 535 5.7.8 Username and Password not accepted|'), isFalse);
      expect(mailAcceptedDespiteEof(1, 'sendmail: unexpected reply: 550 no such user\n$_logged'), isFalse);
    });

    test('the same error without the helper line, with another exit status, or with nothing, is a failure', () {
      expect(mailAcceptedDespiteEof(1, _logged.replaceAll('sendmail: helper exited (1)|', '')), isFalse);
      expect(mailAcceptedDespiteEof(2, _logged), isFalse);
      expect(mailAcceptedDespiteEof(0, _logged), isFalse, reason: 'there is nothing to excuse');
      expect(mailAcceptedDespiteEof(1, 'sendmail: helper exited (1)|'), isFalse, reason: 'a failure to connect');
      expect(mailAcceptedDespiteEof(1, ''), isFalse);
    });
  });

  group('the Merlin mail command, in a shell', () {
    final shell = findShell();
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('mailrc'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// Runs the command with a stand-in for sendmail that writes [stderr] and exits [rc], and returns the status it leaves.
    Future<String> run(String stderr, int rc) async {
      File('${dir.path}/fake_err').writeAsStringSync(stderr);
      final script = '''
fake_sendmail() { cat "\$FAKE_ERR" >&2; return $rc; }
SMTPCONN=x; SMTP_USER=u; SMTP_PASS=p; EMAIL_FROM=a; EMAIL_TO=b; TMPMAIL=/dev/null; TMPERR="\$DIR/err"
${kMailCmdMerlinShell.replaceFirst('/usr/sbin/sendmail', 'fake_sendmail')}
echo "EXIT=\$?"
''';
      final r = await runSh(shell!, ['-c', script], environment: {'FAKE_ERR': shPath('${dir.path}/fake_err'), 'DIR': shPath(dir.path)});
      return '${r.stdout}'.trim();
    }

    test('an accepted mail leaves status 0', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      expect(await run(_logged.replaceAll('|', '\n'), 1), 'EXIT=0');
    });

    test('a refused login, a mailer that never connected, and a plain failure keep their status', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      expect(await run('${_logged.replaceAll('|', '\n')}\nsendmail: unexpected reply: 535 refused\n', 1), 'EXIT=1');
      expect(await run('connect:errno=111\nsendmail: helper exited (1)\n', 1), 'EXIT=1');
      expect(await run(_logged.replaceAll('|', '\n'), 2), 'EXIT=2');
      expect(await run('', 0), 'EXIT=0');
    });
  });
}
