// test/unit/email_html_test.dart - the HTML version of the alert email (ID-884).
//
// Designed with Andrew on a mock-up on 2026-12-18; these tests hold what he decided, and the two risks of writing HTML by hand:
// a colour that drifts from the app's, and a value from outside that changes the card.
import 'dart:math' show pow;

import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';

/// The document in English, the language these tests read.
String _html(AlertEmail e) => buildEmailHtml(e, englishL10n);

AlertEmail _failed({
  String likelyCause = "PIA's login service isn't answering. This is at PIA's end and usually fixes itself.",
  String? log,
  EmailEnding ending = EmailEnding.review,
  List<String> router = const ['Name: r (192.168.1.1)'],
  List<String> whatHappened = const ['Event: PIA login failed (HTTP 503)', 'Interval: 5 minutes'],
}) =>
    AlertEmail(
      status: EmailStatus.failed,
      slot: 5,
      slotLabel: 'wgc5:pia-aus_melbourne',
      opening: 'Connectivity was lost and the tunnel could NOT be rebuilt.',
      preheader: 'Still down after 10m 31s, attempt 1.',
      likelyCause: likelyCause,
      tiles: const [
        EmailTile(label: 'TUNNEL HAS BEEN DOWN FOR', figure: '10m 31s', figureColour: kError, bullets: ['last seen good 2026-12-18 05:01:09 +1100', 'tunnel was up for 6d 11h']),
        EmailTile(label: 'ATTEMPT', figure: '1', bullets: ['since the last success']),
      ],
      whatHappened: whatHappened,
      notes: const [EmailNote('Default connection.', "This tunnel is the router's default connection.")],
      whatToDo: emailWhatToDo(englishL10n),
      timeline: const [
        EmailTimelineEntry(time: '05:01:09', text: 'Last seen good', colour: kHighlight),
        EmailTimelineEntry(time: '05:16:40', text: 'Next attempt at approximately 05:16:40, in 5 minutes', colour: kWarn, pending: true),
      ],
      router: router,
      historyCounts: (ok: '15', failed: '6', since: '2026-11-30'),
      missedLine: '1 earlier alert could not be sent.',
      routerLog: log ?? '2026-12-18 05:11:14 wgc5: Connectivity lost; reconfiguring (attempt #1)\n2026-12-18 05:11:00 Checking wgc5 pia-aus_melbourne\n',
      ending: ending,
    );

AlertEmail _success() => const AlertEmail(
      status: EmailStatus.success,
      slot: 5,
      slotLabel: 'wgc5:pia-aus_melbourne',
      opening: 'Connectivity was lost and the tunnel has been rebuilt.',
      whatHappened: ['Event: reconfigured successfully on attempt 1'],
      checks: [EmailCheck('Ping through the tunnel answered in 8 ms', ok: true), EmailCheck('Name lookups failed', ok: false)],
      router: ['Name: r'],
    );

void main() {
  group('the card', () {
    final html = _html(_failed());

    test('its sections come in the order the mock-up fixed', () {
      final order = [
        'LIKELY CAUSE',
        englishL10n.mailWhatHappened,
        'Default connection.',
        englishL10n.mailWhatToDo,
        englishL10n.mailTimeline,
        englishL10n.mailRouter,
        englishL10n.mailHistory,
        englishL10n.mailRouterLog,
        englishL10n.mailReviewAsk.split('.').first,
        'Thank you,',
        'You are receiving this email',
      ];
      var at = -1;
      for (final s in order) {
        final i = html.indexOf(s, at + 1);
        expect(i, greaterThan(at), reason: '$s is out of order or missing');
        at = i;
      }
    });

    test('a success has its checks and neither WHAT TO DO nor ROUTER LOG', () {
      final s = _html(_success());
      expect(s, contains(englishL10n.mailChecks));
      expect(s, contains('Name lookups failed'));
      expect(s, contains('✗'));
      expect(s, isNot(contains(englishL10n.mailWhatToDo)));
      expect(s, isNot(contains(englishL10n.mailRouterLog)));
      expect(html, isNot(contains(englishL10n.mailChecks)));
    });

    test('no image, no script, no tracking: nothing is fetched when it is opened', () {
      for (final s in [html, _html(_success())]) {
        expect(s, isNot(contains('<img')));
        expect(s, isNot(contains('<script')));
        expect(s, isNot(contains('<link')));
        expect(s, isNot(contains('url(')));
      }
    });

    test('the inbox line is hidden in the email and the banner carries the status', () {
      expect(html, contains('display:none'));
      expect(html, contains('Still down after 10m 31s, attempt 1.'));
      expect(html, contains('TUNNEL NOT REBUILT'));
      expect(_html(_success()), contains('TUNNEL REBUILT'));
    });

    test('the likely cause is shown only when the script could name one', () {
      expect(html, contains("PIA&#39;s login service isn&#39;t answering."));
      expect(_html(_failed(likelyCause: '')), isNot(contains('LIKELY CAUSE')));
    });

    test('the tiles carry their bullets as a list', () {
      expect(html, contains('<ul'));
      expect(html, contains('<li>last seen good 2026-12-18 05:01:09 +1100</li>'));
      expect(html, contains('<li>tunnel was up for 6d 11h</li>'));
      expect(html, contains('<li>since the last success</li>'));
    });

    test('the history says reconfigures, and carries the missed alerts', () {
      expect(html, contains('successful reconfigures'));
      expect(html, contains('failed reconfigures'));
      expect(html, isNot(contains('reconfigurations')));
      expect(html, contains('1 earlier alert could not be sent.'));
    });

    test('the next attempt is the last timeline entry, in amber', () {
      expect(html, contains('Next attempt at approximately 05:16:40, in 5 minutes'));
      expect(html.lastIndexOf('Next attempt at approximately'), greaterThan(html.indexOf('Last seen good')));
      expect(html, contains('○'));
    });
  });

  // The colours come from lib/app_colors.dart, so a change there changes the email; the palette guard of ID-881 holds the
  // document to the same file.
  group('colours', () {
    final html = _html(_failed());

    test('the card, tiles and text are the app\'s', () {
      for (final c in [kBg, kField, kBorder, kText, kMuted, kHighlight, kError, kWarn, kConfigBg, kWatchdogText]) {
        expect(html, contains(emailHex(c)), reason: emailHex(c));
      }
    });

    test('WATCHDOG and CREATE/EDIT are blue, VIEW ROUTER WATCHDOG LOG orange, and the slot is in its colour', () {
      expect(html, contains('color:${emailHex(kWatchdogColour)};font-weight:700;">WATCHDOG</span>'));
      expect(html, contains('color:${emailHex(kWatchdogColour)};font-weight:700;">CREATE/EDIT</span>'));
      expect(html, contains('color:${emailHex(kRouterLogColour)};font-weight:700;">VIEW ROUTER WATCHDOG LOG</span>'));
      expect(html, contains('color:${emailHex(slotColour(5)!)};font-family'));
    });

    test('the router log is coloured by the watchdog log screen\'s own rule', () {
      final s = _html(_failed(log: '2026-12-18 05:11:08 No handshake\n'
          '2026-12-18 05:11:16 ERROR: PIA login failed\n'
          '2026-12-18 05:12:00 Reconfig SUCCESS on attempt 1\n'));
      expect(s, contains('color:${emailHex(kError)};">2026-12-18 05:11:16 ERROR: PIA login failed</span>'));
      expect(s, contains('color:${emailHex(kHighlight)};">2026-12-18 05:12:00 Reconfig SUCCESS on attempt 1</span>'));
      // Neither: the block's own lavender, with no span of its own.
      expect(s, contains('>2026-12-18 05:11:08 No handshake\n'));
      expect(s, contains('color:${emailHex(kWatchdogText)};white-space:pre-wrap'));
    });

    test('a slot label inside a log line takes the slot\'s colour', () {
      expect(html, contains('color:${emailHex(slotColour(5)!)};">wgc5</span>: Connectivity lost'));
      expect(html, contains('color:${emailHex(slotColour(5)!)};">wgc5 pia-aus_melbourne</span>'));
    });
  });

  // An escaped value cannot become markup. A device is named by its owner, the log is quoted, and PIA's words are PIA's.
  group('escaping', () {
    test('a value that looks like markup is shown as text', () {
      final s = _html(_failed(
        router: ['Name: <b>rt</b> & "co"'],
        whatHappened: ['Event: <script>alert(1)</script>', 'Kill switch: the app\'s guard kept <i>Dad\'s phone</i> pinned'],
        log: '2026-12-18 05:11:16 ERROR: <img src=x onerror=1> & more\n',
      ));
      expect(s, isNot(contains('<script')));
      expect(s, isNot(contains('<img')));
      expect(s, isNot(contains('<b>rt</b>')));
      expect(s, isNot(contains('<i>Dad')));
      expect(s, contains('&lt;b&gt;rt&lt;/b&gt; &amp; &quot;co&quot;'));
      expect(s, contains('&lt;script&gt;alert(1)&lt;/script&gt;'));
      expect(s, contains('&lt;img src=x onerror=1&gt; &amp; more'));
    });

    test('escapeHtml covers the five characters', () {
      expect(escapeHtml('<a href="x">&\'</a>'), '&lt;a href=&quot;x&quot;&gt;&amp;&#39;&lt;/a&gt;');
    });
  });

  group('links', () {
    final html = _html(_failed());

    test('a text link is teal and underlined, and a button is filled with white text', () {
      expect(html, contains('<a href="$kWebsiteUrl" style="color:${emailHex(kHighlight)};text-decoration:underline;">Exponentially Digital</a>'));
      expect(html, contains('<a href="$kReportProblemUrl" style="color:${emailHex(kHighlight)};text-decoration:underline;">Report</a>'));
      expect(html, contains('text-decoration:none;">REVIEW ON PLAY STORE</a>'));
      expect(html, contains('color:#FFFFFF;text-decoration:none;">REVIEW ON APP STORE</a>'));
    });

    test('only the word Report is the link, and cfg-pia-wg is white', () {
      expect(html, contains('</a> a problem with <span style="color:${emailHex(kText)};">cfg-pia-wg</span>.'));
    });

    test('the footer is last, names the slot, and is left off the test email', () {
      expect(html.indexOf('You are receiving this email because alerts are enabled for'), greaterThan(html.indexOf('Thank you,')));
      expect(html, contains('&ldquo;Enable email alerts&rdquo;'));
      final test = _html(const AlertEmail(
        status: EmailStatus.test, slotLabel: 'wgc1', opening: 'o', whatHappened: ['w'], router: ['r'], howToDisable: false));
      expect(test, isNot(contains('You are receiving this email')));
    });

    // The README links of builds before 617 went to sections that did not answer the steps; these go to the section
    // written for them (ID-883).
    test('the only README links are the steps\' own, one each, to the troubleshooting section', () {
      final links = RegExp('README[^"]*').allMatches(html).map((m) => m[0]!).toList();
      expect(links, [for (final a in kEmailHelpAnchors) 'README.md#$a']);
    });
  });

  group('the ending', () {
    test('the review ask has both stores\' buttons and the bold words, and no donation', () {
      final s = _html(_failed());
      expect(s, contains('<b>${englishL10n.mailReviewAskBold}</b>'));
      expect(s, contains('href="${escapeHtml(kPlayStoreUrl)}"'));
      expect(s, contains('href="https://apps.apple.com/app/id6824823717"'));
      expect(s, isNot(contains('DONATE WITH PAYPAL')));
      expect(s, isNot(contains(englishL10n.mailDonateAsk)));
    });

    test('the donation ask has PayPal and Patreon, and no review', () {
      final s = _html(_failed(ending: EmailEnding.donation));
      expect(s, contains(englishL10n.mailDonateAsk));
      expect(s, contains('href="$kPayPalUrl"'));
      expect(s, contains('href="$kPatreonUrl"'));
      expect(s, contains('DONATE WITH PAYPAL'));
      expect(s, contains('SUPPORT ON PATREON'));
      expect(s, isNot(contains('REVIEW ON PLAY STORE')));
      expect(s, isNot(contains(englishL10n.mailReviewAskBold)));
    });

    // The buttons' table is full width, so each cell is stretched and its label was left in it (Andrew, 2026-12-18).
    test('each button\'s label is centred in its cell, in both endings', () {
      for (final ending in EmailEnding.values) {
        final s = _html(_failed(ending: ending));
        final cells = RegExp(r'<td width="50%" align="center"[^>]*text-align:center;[^>]*>\s*<a href=').allMatches(s);
        expect(cells, hasLength(2), reason: '$ending: one centred cell for each of its two buttons');
      }
    });

    // White text on each button's colour must read: WCAG AA is 4.5.
    test('white on each button\'s colour has a contrast of 4.5 or better', () {
      double lum(int rgb) {
        double ch(int v) {
          final c = v / 255;
          return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();
        }

        return 0.2126 * ch((rgb >> 16) & 255) + 0.7152 * ch((rgb >> 8) & 255) + 0.0722 * ch(rgb & 255);
      }

      for (final bg in [0x01875F, 0x0071E3, 0x0070BA, 0x052D49]) {
        final ratio = (lum(0xFFFFFF) + 0.05) / (lum(bg) + 0.05);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: bg.toRadixString(16));
      }
    });
  });

  // The email is HTML only (ID-885), so every row of the model has to be in it, in words the reader sees.
  group('the model is all in the HTML', () {
    test('each row, step, the opening and the footer', () {
      final e = _failed();
      final html = _html(e);
      for (final row in [...e.whatHappened, ...e.router]) {
        final value = row.substring(row.indexOf(': ') + 2);
        expect(html, contains(escapeHtml(value)));
      }
      for (final step in e.whatToDo) {
        expect(_text(html), contains(step.substring(step.indexOf('. ') + 2)), reason: step);
      }
      expect(html, contains(e.opening));
      // The quoted button name carries curly quotes in the email, so the sentence is read up to it.
      expect(_text(html), contains('You are receiving this email because alerts are enabled for ${e.slotLabel} on this router. To turn them off, open WATCHDOG, CREATE/EDIT, then deselect'));
    });

    test('a character above ASCII becomes a numeric entity, which every mailer passes whole', () {
      expect(emailAscii('✓ café'), '&#10003; caf&#233;');
      expect(emailAscii('plain'), 'plain');
    });
  });
}

/// [html] as its reader sees the words: tags gone, the five escapes undone.
String _text(String html) => html
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');
