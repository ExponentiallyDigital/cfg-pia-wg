// test/release/email_pictures_test.dart - the four alert emails README section 5.3.1 shows, as HTML (ID-950).
//
// The app's own builder writes them from made-up data: the router, device, server and addresses are all invented. They were
// drawn once by hand on 2026-12-18 (ID-893, ID-896) and named build 612 ever after. Run by scripts/redraw-pictures.py with
// every other picture, which then has Chrome draw build/email_pictures/*.html into images/ (scripts/email-pictures.py).
// Skipped unless asked for, as readme_screenshots_test.dart is.
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import 'picture_build.dart';

const _wanted = bool.fromEnvironment('README_SHOT');

const _slot = 'wgc1:pia-nz';
const _server = 'Server-1234-3a';
const _ip = '192.0.2.52';
const ({String ok, String failed, String since}) _history = (ok: '16', failed: '7', since: '2026-11-30');

List<String> _router(AppLocalizations l, String time, String up) => [
      '${l.mailRowName}: my-router.asuscomm.com (192.168.50.1)',
      '${l.mailRowModel}: ${l.mailModelValue('RT-AX86U', '3.0.0.6.102_12345-g1a2b3c4')}',
      '${l.mailRowTime}: $pictureIsoDay $time +1100',
      '${l.mailRowUptime}: $time up 15 days,  $up,  load average: 0.41, 0.52, 0.49',
      '${l.mailRowWatchdog}: ${l.mailDeployedBy(_slot, pictureLabel)}',
    ];

/// The emails by the name their picture carries, in [l]'s words. The router's own log stays English.
Map<String, AlertEmail> exampleEmails(AppLocalizations l) {
  final down = l.mailWhyDown('wgc1');
  final kill = '${l.mailRowKillSwitch}: ${l.mailKillGuardFixed('TABLET')}';
  final interval = '${l.mailRowInterval}: ${l.mailMinutes('5')}';
  EmailTile wasDown(String figure, String when, String upFor) =>
      EmailTile(label: l.mailTileWasDown, figure: figure, bullets: [l.mailTileLastGood('$pictureIsoDay $when +1100'), l.mailTileUpFor(upFor)]);
  EmailTimelineEntry lastGood(String time) => EmailTimelineEntry(time: time, text: l.mailTimeLastGood, colour: kHighlight);
  return {
    'success': AlertEmail(
      status: EmailStatus.success,
      slot: 1,
      slotLabel: _slot,
      opening: l.mailOpenRebuilt,
      tiles: [
        wasDown('2m 11s', '13:40:02', '22m 17s'),
        EmailTile(
            label: l.mailTileReconnected,
            figure: _server,
            figureColour: kHighlight,
            bullets: [l.mailTilePing('46'), '$_ip:1337', l.mailTileExit('$_ip, Auckland, New Zealand')]),
      ],
      whatHappened: ['${l.mailRowEvent}: ${l.mailEventRebuilt('1')}', '${l.mailRowFailedCheck}: $down', kill, interval],
      checks: [
        EmailCheck(l.mailCheckHandshake(_server), ok: true),
        EmailCheck(l.mailCheckDnsOk, ok: true),
        EmailCheck(l.mailCheckExitOk(_ip), ok: true),
      ],
      timeline: [
        lastGood('13:40:02'),
        EmailTimelineEntry(time: '13:42:07', text: l.mailTimeFirstFail(down), colour: kWarn),
        EmailTimelineEntry(time: '13:42:07', text: l.mailTimeLost('1'), colour: kError),
        EmailTimelineEntry(time: '13:42:14', text: '${l.mailTimeRebuilt(_server)} ${l.mailTimeDownFor('2m 11s')}', colour: kHighlight),
      ],
      router: _router(l, '13:42:14', '3:59'),
      historyCounts: _history,
    ),
    'failed': AlertEmail(
      status: EmailStatus.failed,
      slot: 1,
      slotLabel: _slot,
      opening: l.mailOpenFailed,
      likelyCause: l.mailCauseDown,
      tiles: [
        EmailTile(
            label: l.mailTileIsDown,
            figure: '1m 37s',
            figureColour: kError,
            bullets: [l.mailTileLastGood('$pictureIsoDay 13:40:02 +1100'), l.mailTileUpFor('22m 17s')]),
        EmailTile(label: l.mailRowAttempt, figure: '#1', bullets: [l.mailTileSinceSuccess]),
      ],
      whatHappened: [
        '${l.mailRowEvent}: ${l.mailFailLoginDown('503')}',
        '${l.mailRowFailedCheck}: $down',
        '${l.mailRowKillSwitch}: ${l.mailKillGuardDown('TABLET')}',
        '${l.mailRowAttempt}: ${l.mailAttemptValue('1')}',
        '${l.mailRowNextAttempt}: ${l.mailNextValue('13:50', '8')}',
      ],
      whatToDo: emailWhatToDo(l),
      timeline: [
        lastGood('13:40:02'),
        EmailTimelineEntry(time: '13:41:35', text: l.mailTimeFirstFail(down), colour: kWarn),
        EmailTimelineEntry(time: '13:41:35', text: l.mailTimeLost('1'), colour: kError),
        EmailTimelineEntry(time: '13:41:40', text: l.mailTimeFailed('1', l.mailFailLoginDown('503')), colour: kError),
        EmailTimelineEntry(time: '13:50', text: l.mailTimeNext('13:50', '8'), colour: kWarn, pending: true),
      ],
      router: _router(l, '13:41:40', '3:59'),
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
      opening: l.mailOpenRecovered,
      tiles: [
        wasDown('5m 18s', '13:52:23', '10m 05s'),
        EmailTile(label: l.mailTileFailedRebuilds, figure: '3', bullets: [l.mailTileRecoveredBefore]),
      ],
      whatHappened: [
        '${l.mailRowEvent}: ${l.mailEventRecoveredMany('wgc1', ' ${l.mailHandshakeNote('48')}', '3')}',
        kill,
        '${l.mailRowAttempt}: ${l.mailAttemptsRecovered('3')}',
        interval,
      ],
      timeline: [
        lastGood('13:52:23'),
        EmailTimelineEntry(time: '13:57:41', text: '${l.mailTimeRecovered} ${l.mailTimeDownFor('5m 18s')}', colour: kHighlight),
      ],
      router: _router(l, '13:57:41', '4:15'),
      historyCounts: _history,
    ),
    'deployed': AlertEmail(
      status: EmailStatus.success,
      slot: 1,
      slotLabel: _slot,
      headline: '✓  ${l.mailHeadDeployed}',
      opening: l.mailOpenDeployed,
      tiles: [
        EmailTile(label: l.mailTileConnected, figure: '$_ip:1337', figureColour: kHighlight, bullets: [l.mailTileHandshake('69')]),
      ],
      whatHappened: ['${l.mailRowEvent}: ${l.mailEventDeployed}', '${l.mailRowKillSwitch}: ${l.mailKillNone}', interval],
      notes: [EmailNote(l.mailNoteDefault, '${l.mailDefaultUse} ${l.mailDefaultUp}')],
      router: _router(l, '15:08:11', '5:25'),
      historyCounts: _history,
    ),
  };
}

/// Each language of the app, with the folder its pictures go in: none for English.
Iterable<(String, AppLocalizations)> _languages() sync* {
  for (final code in kAppLanguages.keys) {
    yield (code == 'en' ? '' : '$code/', lookupAppLocalizations(Locale(code)));
  }
}

void main() {
  test('each example email names this build and no other', () {
    for (final (folder, l) in _languages()) {
      for (final e in exampleEmails(l).entries) {
        final builds = RegExp(r'v\d+\.\d+\.\d+ build \d+').allMatches(buildEmailHtml(e.value, l)).map((m) => m[0]).toSet();
        expect(builds, {pictureLabel}, reason: '$folder${e.key}');
      }
    }
  });

  test('the emails are written for Chrome to draw', () {
    for (final (folder, l) in _languages()) {
      final dir = Directory('build/email_pictures/$folder')..createSync(recursive: true);
      for (final e in exampleEmails(l).entries) {
        File('${dir.path}/${e.key}.html').writeAsStringSync(buildEmailHtml(e.value, l));
        recordPicture('images/${folder}alert-email-${e.key}.png');
      }
    }
  }, skip: !_wanted);
}
