// test/unit/email_script_test.dart - the router writes the same HTML email the app does (ID-885).
//
// The deployed script cannot run Dart, so the email's pieces are generated into shell functions from the builders `buildEmailHtml` uses
// (watchdog_email_html.dart). These tests run those functions in a real shell and hold the document they print to the one the app's
// builder prints for the same facts, so a piece that drifts, a value that is not escaped, or a line a mailer would cut cannot ship.
import 'dart:ui' show Locale;

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_log_paging.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

const String _preheader = 'Down 5m 06s, rebuilt on Server-11518-2a (8 ms). Nothing for you to do.';
const String _slotLabel = 'wgc1:pia-nz';

/// The document in English, the language these tests read.
String _html(AlertEmail e) => buildEmailHtml(e, englishL10n);

/// The same email twice: as the model the app builds, and as the calls the script makes.
({AlertEmail model, String calls}) _failedEmail({String detail = 'PIA login failed (HTTP 503)', String routerName = 'router (192.168.1.1)'}) {
  final model = AlertEmail(
    status: EmailStatus.failed,
    slot: 1,
    slotLabel: _slotLabel,
    preheader: _preheader,
    opening: 'Connectivity was lost and the tunnel could NOT be rebuilt.',
    likelyCause: englishL10n.mailCauseDown,
    tiles: const [
      EmailTile(label: 'Tunnel has been down for', figure: '10m 31s', figureColour: kError, bullets: ['last seen good 2026-12-18 05:01:09 +1100', 'tunnel was up for 6d 11h']),
      EmailTile(label: 'Attempt', figure: '#2', bullets: ['since the last success']),
    ],
    whatHappened: ['Event: $detail', 'Kill switch: none on this firmware', 'Attempt: 2 since the last success'],
    notes: const [EmailNote('Default connection.', "This tunnel is the router's default connection.")],
    whatToDo: emailWhatToDo(englishL10n),
    timeline: const [
      EmailTimelineEntry(time: '05:01:09', text: 'Last seen good', colour: kHighlight),
      EmailTimelineEntry(time: '05:11:16', text: 'Attempt #2 failed', colour: kError),
      EmailTimelineEntry(time: '05:16', text: 'Next attempt at approximately 05:16, in 5 minutes', colour: kWarn, pending: true),
    ],
    router: ['Name: $routerName', 'Time: 2026-12-18 05:11:18 +1100'],
    historyCounts: (ok: '15', failed: '6', since: '2026-11-30'),
    missedLine: '1 earlier alert(s) could not be sent, the most recent at 2026-12-18 04:00:00 - the router could not reach the mail server.',
    routerLog: '2026-12-18 05:11:14 wgc1: Connectivity lost; reconfiguring (attempt #2)\n'
        '2026-12-18 05:11:16 ERROR: PIA login failed\n'
        '2026-12-18 05:12:00 Reconfig SUCCESS: region pia-nz\n',
  );
  String q(String s) => shellSingleQuote(s);
  final calls = '''
h_open ${q(_preheader)} ${q(_slotLabel)}
h_banner_failed "\$HL_FAILED" ${q(_slotLabel)} ${q(model.opening)}
h_cause ${q(englishL10n.mailCauseDown)}
h_banner_end
h_tiles_open
h_tile 'Tunnel has been down for' '10m 31s' "\$C_ERR" "\$(h_ul "\$(h_li 'last seen good 2026-12-18 05:01:09 +1100')\$(h_li 'tunnel was up for 6d 11h')")" '50%'
h_tiles_gap
h_tile 'Attempt' '#2' "\$C_WARN" "\$(h_ul "\$(h_li 'since the last success')")" '50%'
h_tiles_close
h_sec_open 'WHAT HAPPENED'
h_lrow 'Event' ${q(detail)}
h_lrow 'Kill switch' 'none on this firmware'
h_lrow 'Attempt' '2 since the last success'
h_sec_close
h_note 'Default connection.' ${q("This tunnel is the router's default connection.")}
h_whattodo
h_sec_open 'TIMELINE'
h_tl_row '05:01:09' 'Last seen good' "\$C_OK" "\$DOT" "\$C_MUTED"
h_tl_rule
h_tl_row '05:11:16' 'Attempt #2 failed' "\$C_ERR" "\$DOT" "\$C_MUTED"
h_tl_rule
h_tl_row '05:16' 'Next attempt at approximately 05:16, in 5 minutes' "\$C_WARN" "\$DOTP" "\$C_WARN"
h_sec_close
h_sec_open 'ROUTER'
h_lrow 'Name' ${q(routerName)}
h_lrow 'Time' '2026-12-18 05:11:18 +1100'
h_sec_close
h_history 15 6 2026-11-30 "\$(h_missed ${q(model.missedLine)})"
h_log_open
h_log_error ${q('2026-12-18 05:11:14 wgc1: Connectivity lost; reconfiguring (attempt #2)')}
printf '\\n'
h_log_error ${q('2026-12-18 05:11:16 ERROR: PIA login failed')}
printf '\\n'
h_log_success ${q('2026-12-18 05:12:00 Reconfig SUCCESS: region pia-nz')}
h_log_close
h_ending_review
h_signoff
h_footer ${q(_slotLabel)}
h_close
''';
  return (model: model, calls: calls);
}

/// The document as the app writes it, in what the shell can match: ASCII, and no line broken before a `style=`.
String _asTheShellWritesIt(String html) => emailAscii(html);

String _unbroken(String s) => s.replaceAll('\n style="', ' style="');

void main() {
  final h = WatchdogHarness.create();

  tearDownAll(() => h?.dispose());

  Future<String> run(String calls) async {
    final r = await h!.runSnippet('${emailShellFunctions(1, englishL10n)}\n$calls');
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  }

  group('the script writes the document the app writes', () {
    test('a FAILED alert, whole, piece for piece', () async {
      if (h == null) return markTestSkipped('no POSIX shell');
      final e = _failedEmail();
      final fromShell = _unbroken(await run(e.calls));
      expect(fromShell, _asTheShellWritesIt(_html(e.model)));
    });

    // A device is named by its owner, and the log is quoted: every value from outside is escaped on the router too (ID-885).
    test('a value that looks like markup is shown as text, and quotes and ampersands survive', () async {
      if (h == null) return markTestSkipped('no POSIX shell');
      final nasty = _failedEmail(detail: '<script>alert(1)</script> & "it\'s"', routerName: '<b>rt</b> & co');
      final out = await run(nasty.calls);
      expect(out, isNot(contains('<script')));
      expect(out, isNot(contains('<b>rt</b>')));
      expect(out, contains('&lt;script&gt;alert(1)&lt;/script&gt; &amp; &quot;it&#39;s&quot;'));
      expect(_unbroken(out), _asTheShellWritesIt(_html(nasty.model)));
    });

    // A mail line may hold 998 characters (RFC 5322) and Merlin's mailer sends the file as it is, so none may be longer.
    test('no line of the message is longer than 900 characters, even with the longest value the script writes (about 600 characters)', () async {
      if (h == null) return markTestSkipped('no POSIX shell');
      final long = _failedEmail(detail: List.filled(20, 'a long event, as PIA words it').join(' '));
      final out = await run(long.calls);
      for (final line in out.split('\n')) {
        expect(line.length, lessThan(900), reason: line.substring(0, line.length < 80 ? line.length : 80));
      }
    });

    test('each status\'s banner and the donation ending match the app\'s too', () async {
      if (h == null) return markTestSkipped('no POSIX shell');
      for (final (status, fn, headline) in [
        (EmailStatus.success, 'h_banner_success', 'HL_SUCCESS'),
        (EmailStatus.recovered, 'h_banner_recovered', 'HL_RECOVERED'),
        (EmailStatus.failed, 'h_banner_failed', 'HL_FAILED'),
      ]) {
        final dart = _html(AlertEmail(
          status: status,
          slot: 1,
          slotLabel: _slotLabel,
          preheader: 'p',
          opening: 'o',
          whatHappened: const [],
          router: const [],
          historyCounts: (ok: '0', failed: '0', since: 'today'),
          ending: EmailEnding.donation,
          howToDisable: false,
        ));
        final out = await run('h_open p $_slotLabel\n$fn "\$$headline" $_slotLabel o\nh_banner_end\n'
            'h_history 0 0 today ""\nh_ending_donation\nh_signoff\nh_close');
        expect(_unbroken(out), _asTheShellWritesIt(dart), reason: '$status');
        expect(out, contains('DONATE WITH PAYPAL'));
      }
    });

    test('the log box is coloured by the same rule the watchdog log screen uses', () async {
      if (h == null) return markTestSkipped('no POSIX shell');
      const lines = [
        '2026-12-18 05:11:00 Checking wgc1 pia-nz',
        '2026-12-18 05:11:08 No handshake and both pings failed (8.8.8.8, 1.1.1.1)',
        '2026-12-18 05:11:09 Connectivity lost; reconfiguring (attempt #1)',
        '2026-12-18 05:11:10 ERROR: PIA login failed',
        '2026-12-18 05:11:11 an error occurred',
        '2026-12-18 05:11:12 errors are not a word here',
        '2026-12-18 05:11:13 no Internet on WAN interface, exiting.',
        '2026-12-18 05:11:14 interface wgc1 is down or absent',
        '2026-12-18 05:11:15 PIA never answered it',
        '2026-12-18 05:12:00 Reconfig SUCCESS: region pia-nz',
        '2026-12-18 05:12:01 Deploy SUCCESS: region pia-nz',
        '2026-12-18 05:12:02 Alert email sent (SUCCESS)',
        '2026-12-18 05:12:03 Alert email sent (FAILED)',
        '2026-12-18 05:12:04 a prefailed word, and error_code too',
      ];
      final r = await h.runSnippet('${emailShellFunctions(1, englishL10n)}\n'
          'for L in "\$@"; do :; done\n'
          'while IFS= read -r LOGL; do\n'
          '  if echo "\$LOGL" | grep -qiE "\$LOGERR"; then echo "error"\n'
          '  elif echo "\$LOGL" | grep -qE "\$LOGOK"; then echo "success"\n'
          '  else echo "normal"; fi\n'
          'done <<\'EOF\'\n${lines.join('\n')}\nEOF\n');
      final tones = '${r.stdout}'.trim().split('\n');
      expect(tones.length, lines.length, reason: '${r.stderr}');
      for (var i = 0; i < lines.length; i++) {
        expect(tones[i], watchdogLogTone(lines[i]).name, reason: lines[i]);
      }
    });

    // ID-1050: the script's Arabic letters come between tildes, and a value with none is the router's own.
    test("in Arabic a row's value stays left to right only when it is the router's own", () async {
      final arabic = lookupAppLocalizations(const Locale('ar'));
      final r = await h!.runSnippet("${emailShellFunctions(1, arabic)}\nh_lrow 'x' '13:41:40 up 15 days'\nh_lrow 'x' '~1582~~1591~'\n");
      final out = '${r.stdout}';
      expect(out, contains('<bdi dir="ltr">13:41:40 up 15 days</bdi></td>'), reason: '${r.stderr}');
      expect(out, contains('>&#1582;&#1591;</td>'));
      expect('<bdi'.allMatches(out), hasLength(1));
    });
  });
}
