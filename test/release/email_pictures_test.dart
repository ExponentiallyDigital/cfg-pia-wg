// test/release/email_pictures_test.dart - the four alert emails README section 5.3.1 shows, as HTML (ID-950).
//
// The app's own builder writes them from made-up data: the router, device, server and addresses are all invented. They were
// drawn once by hand on 2026-12-18 (ID-893, ID-896) and named build 612 ever after. Run by scripts/redraw-pictures.py with
// every other picture, which then has Chrome draw build/email_pictures/*.html into images/ (scripts/email-pictures.py).
// Skipped unless asked for, as readme_screenshots_test.dart is.
import 'dart:io';

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import 'picture_build.dart';

const _wanted = bool.fromEnvironment('README_SHOT');

const _slot = 'wgc1:pia-nz';
const _server = 'Server-1234-3a';
const _ip = '192.0.2.52';
const _lastSeen = 'Last seen good';
const _interval = 'Interval: 5 minutes';
const _down = 'the interface wgc1 is down or absent';
const _kill = "Kill switch: the app's guard kept TABLET pinned to this tunnel, and off the internet while this tunnel was down";
const ({String ok, String failed, String since}) _history = (ok: '16', failed: '7', since: '2026-11-30');

List<String> _router(String time, String up) => [
      'Name: my-router.asuscomm.com (192.168.50.1)',
      'Model: RT-AX86U, firmware 3.0.0.6.102_12345-g1a2b3c4',
      'Time: $pictureIsoDay $time +1100',
      'Uptime: $time up 15 days,  $up,  load average: 0.41, 0.52, 0.49',
      'Watchdog: $_slot, deployed by cfg-pia-wg $pictureLabel',
    ];

/// The emails by the name their picture carries.
Map<String, AlertEmail> exampleEmails() => {
      'success': AlertEmail(
        status: EmailStatus.success,
        slot: 1,
        slotLabel: _slot,
        opening: 'Connectivity was lost and the tunnel has been rebuilt.',
        tiles: [
          EmailTile(label: 'Tunnel was down for', figure: '2m 11s', bullets: ['last seen good $pictureIsoDay 13:40:02 +1100', 'tunnel was up for 22m 17s']),
          const EmailTile(
              label: 'Reconnected to',
              figure: _server,
              figureColour: kHighlight,
              bullets: ['46 ms ping to the server', '$_ip:1337', 'traffic now exits from $_ip, Auckland, New Zealand']),
        ],
        whatHappened: const ['Event: reconfigured successfully on attempt 1', 'Failed check: $_down', _kill, _interval],
        checks: const [
          EmailCheck('Handshake with $_server completed', ok: true),
          EmailCheck('Name lookups are answered through the tunnel', ok: true),
          EmailCheck('A request through the tunnel reached PIA and came back from $_ip', ok: true),
        ],
        timeline: const [
          EmailTimelineEntry(time: '13:40:02', text: _lastSeen, colour: kHighlight),
          EmailTimelineEntry(time: '13:42:07', text: 'First check failed: $_down', colour: kWarn),
          EmailTimelineEntry(time: '13:42:07', text: 'Connectivity lost; reconfiguring (attempt #1)', colour: kError),
          EmailTimelineEntry(
              time: '13:42:14', text: 'VPN is now active and operating again on $_server. This VPN was down for 2m 11s', colour: kHighlight),
        ],
        router: _router('13:42:14', '3:59'),
        historyCounts: _history,
      ),
      'failed': AlertEmail(
        status: EmailStatus.failed,
        slot: 1,
        slotLabel: _slot,
        opening: 'Connectivity was lost and the tunnel could NOT be rebuilt.',
        likelyCause: englishL10n.mailCauseDown,
        tiles: [
          EmailTile(
              label: 'Tunnel has been down for',
              figure: '1m 37s',
              figureColour: kError,
              bullets: ['last seen good $pictureIsoDay 13:40:02 +1100', 'tunnel was up for 22m 17s']),
          const EmailTile(label: 'Attempt', figure: '#1', bullets: ['since the last success']),
        ],
        whatHappened: const [
          "Event: PIA's login service isn't answering (HTTP 503). This is at PIA's end; the watchdog will try again.",
          'Failed check: $_down',
          "Kill switch: the app's guard is keeping TABLET pinned to this tunnel, and off the internet until it is back",
          'Attempt: 1 since the last success',
          'Next attempt: approximately 13:50, in 8 minutes',
        ],
        whatToDo: emailWhatToDo(englishL10n),
        timeline: const [
          EmailTimelineEntry(time: '13:40:02', text: _lastSeen, colour: kHighlight),
          EmailTimelineEntry(time: '13:41:35', text: 'First check failed: $_down', colour: kWarn),
          EmailTimelineEntry(time: '13:41:35', text: 'Connectivity lost; reconfiguring (attempt #1)', colour: kError),
          EmailTimelineEntry(time: '13:41:40', text: "Attempt #1 failed: PIA's login service isn't answering (HTTP 503)", colour: kError),
          EmailTimelineEntry(time: '13:50', text: 'Next attempt at approximately 13:50, in 8 minutes', colour: kWarn, pending: true),
        ],
        router: _router('13:41:40', '3:59'),
        historyCounts: _history,
        routerLog: '$pictureIsoDay 13:41:35 Connectivity lost; reconfiguring (attempt #1) [script $pictureLabel]\n'
            '$pictureIsoDay 13:41:35 Looked up www.privateinternetaccess.com over encrypted DNS via dns.adguard-dns.com (94.140.14.14)\n'
            '$pictureIsoDay 13:41:35 Requesting PIA token for user p123456789\n'
            "$pictureIsoDay 13:41:40 ERROR: PIA's login service isn't answering (HTTP 503). This is at PIA's end; the watchdog will try again.",
      ),
      'recovered': AlertEmail(
        status: EmailStatus.recovered,
        slot: 1,
        slotLabel: _slot,
        opening: 'Connectivity was lost and the tunnel is working again without a rebuild.',
        tiles: [
          EmailTile(label: 'Tunnel was down for', figure: '5m 18s', bullets: ['last seen good $pictureIsoDay 13:52:23 +1100', 'tunnel was up for 10m 05s']),
          const EmailTile(label: 'Failed rebuilds', figure: '3', bullets: ['it recovered before the next one']),
        ],
        whatHappened: const [
          'Event: wgc1 passed its check again with no rebuild (handshake 48s ago); 3 earlier attempts to rebuild it failed',
          _kill,
          'Attempt: 3 failed since the last success; it recovered before the next one',
          _interval,
        ],
        timeline: const [
          EmailTimelineEntry(time: '13:52:23', text: _lastSeen, colour: kHighlight),
          EmailTimelineEntry(
              time: '13:57:41', text: 'The tunnel passed its check again without a rebuild. This VPN was down for 5m 18s', colour: kHighlight),
        ],
        router: _router('13:57:41', '4:15'),
        historyCounts: _history,
      ),
      'deployed': AlertEmail(
        status: EmailStatus.success,
        slot: 1,
        slotLabel: _slot,
        headline: '✓  ${englishL10n.mailHeadDeployed}',
        opening: 'Watchdog deployed and the tunnel is up.',
        tiles: const [
          EmailTile(label: 'Connected to', figure: '$_ip:1337', figureColour: kHighlight, bullets: ['handshake 69s ago']),
        ],
        whatHappened: const [
          'Event: watchdog deployed',
          'Kill switch: none on this firmware, and no devices are pinned to this tunnel',
          _interval,
        ],
        notes: const [
          EmailNote(
              'Default connection.',
              "This tunnel is the router's default connection, used by every device not pinned to another tunnel. If it stops "
                  "answering, they have no internet until the watchdog rebuilds it. If it's switched off, they use your internet "
                  'connection directly, without the VPN.'),
        ],
        router: _router('15:08:11', '5:25'),
        historyCounts: _history,
      ),
    };

void main() {
  test('each example email names this build and no other', () {
    for (final e in exampleEmails().entries) {
      final builds = RegExp(r'v\d+\.\d+\.\d+ build \d+').allMatches(buildEmailHtml(e.value, englishL10n)).map((m) => m[0]).toSet();
      expect(builds, {pictureLabel}, reason: e.key);
    }
  });

  test('the emails are written for Chrome to draw', () {
    final dir = Directory('build/email_pictures')..createSync(recursive: true);
    for (final e in exampleEmails().entries) {
      File('${dir.path}/${e.key}.html').writeAsStringSync(buildEmailHtml(e.value, englishL10n));
      recordPicture('images/alert-email-${e.key}.png');
    }
  }, skip: !_wanted);
}
