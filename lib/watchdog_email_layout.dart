// watchdog_email_layout.dart - the watchdog's alert and test emails: their sections, wording and order.
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// Moved out of router_watchdog.dart in build 522 (ID-447), unchanged. router_watchdog.dart exports it,
// so everything that used these through that file still does.

import 'dart:ui' show Color;

import 'app_colors.dart' show kWarn;

// ─── Email layout ────────────────────────────────────────────────────────────────
//
// One layout, two languages: the deployed script writes alert bodies in shell, the app writes the
// test email here in Dart. Everything both must agree on - the section headings and their order,
// the WHAT TO DO steps, the review and donation asks, the sign-off - lives in these constants, and a test asserts
// the generated script reproduces them. An email is one [AlertEmail], and `buildEmailHtml` (watchdog_email_html.dart) writes it as
// HTML, the only form it is sent in (ID-884, ID-885): mailsend-go cannot send a two-part message that Gmail reads, measured 2026-12-18.

const String kPlayStoreUrl =
    'https://play.google.com/store/apps/details?id=com.exponentiallydigital.pia_wireguard_cfga&showAllReviews=true';

/// The two ways to give, from README section 12 (ID-884).
const String kPayPalUrl = 'https://www.paypal.com/donate/?hosted_button_id=QJYPGRLG2RPBS';
const String kPatreonUrl = 'https://www.patreon.com/cw/ExponentiallyDigital';

/// Where "Report" in an email's footer goes: a new issue, not the list.
const String kReportProblemUrl = 'https://github.com/ExponentiallyDigital/cfg-pia-wg/issues/new';

const String kWebsiteUrl = 'https://exponentiallydigital.com';

/// Section headings, in the order every email presents them: the answer first, the action second,
/// the evidence last. WHAT TO DO and ROUTER LOG appear on failures only.
const String kSectionWhatHappened = 'WHAT HAPPENED';
const String kSectionChecks = 'CHECKS AFTER THE REBUILD';
const String kSectionWhatToDo = 'WHAT TO DO';
const String kSectionTimeline = 'TIMELINE';
const String kSectionRouter = 'ROUTER';
const String kSectionHistory = 'HISTORY';
const String kSectionRouterLog = 'ROUTER LOG (last 10 lines)';

/// The banner's heading for each kind of alert: the status, a dot, and what became of the tunnel (ID-885). The two deploy ones are
/// for the first run after SAVE & DEPLOY, which rebuilds nothing.
const String kHeadlineSuccess = '✓  SUCCESS · TUNNEL REBUILT';
const String kHeadlineRecovered = '✓  RECOVERED · NO REBUILD NEEDED';
const String kHeadlineFailed = '✗  FAILED · TUNNEL NOT REBUILT';
const String kHeadlineTest = '✓  TEST EMAIL';
const String kHeadlineDeployed = '✓  SUCCESS · WATCHDOG DEPLOYED';
const String kHeadlineDeployFailed = '✗  FAILED · TUNNEL NOT BROUGHT UP';

/// The likely cause the banner of a FAILED alert gives when the script's own words for the failure name one (ID-886), and only then.
const String kEmailCausePiaDown =
    "PIA's login service isn't answering. This is at PIA's end and usually fixes itself. The watchdog retries automatically, you don't need to do anything.";
const String kEmailCauseLogin =
    'PIA turned the login down: the username and password stored on this router may be wrong, or PIA may be limiting repeated requests. See WHAT TO DO below.';

/// Each button named here is one the WATCHDOG screen shows, word for word: the email named
/// "CONFIGURE" and "VIEW WATCHDOG LOG" long after both were renamed (ID-263). The full path through the app is given, as
/// Andrew asked on 2026-12-18, and the HTML email colours each name as the app does.
const List<String> kEmailWhatToDo = [
  '1. Check your PIA username and password in the app: open WATCHDOG, select the slot, then CREATE/EDIT.',
  '2. For the full history, open WATCHDOG in the app, select the slot, then VIEW ROUTER WATCHDOG LOG.',
  '3. PIA rate-limits repeated token requests; if the code above is 403, wait 30 minutes before intervening.',
  '4. Review your router log.',
  '5. Is your PIA user account active?',
];

/// The footer of every ALERT email, last in it. Not on the test email: that one is sent from the very screen
/// this sentence points at, with the checkbox on it, so telling the reader where to find it would
/// be telling them where they already are.
///
/// Alerts are different. They arrive hours or days later, at an address that may not even be the
/// phone the app is on, and an alert nobody can see how to stop is one people silence at the mail
/// client instead - which loses the next one too. [slotLabel] is `wgcN:region`, so a reader with two tunnels knows which
/// alerts this stops.
String emailHowToDisable(String slotLabel) => '$kEmailFooterHead$slotLabel$kEmailFooterTail';

const String kEmailFooterHead = 'You are receiving this email because alerts are enabled for ';
const String kEmailFooterTail = ' on this router. To turn them off, open WATCHDOG, CREATE/EDIT, then deselect "Enable email alerts".';

/// "Report" is the link in the HTML email; the plain text spells the address out.
const String kEmailReportLead = 'Report';
const String kEmailReportRest = ' a problem with cfg-pia-wg.';

/// The review ask (ID-812, reworded 2026-12-18). It used to follow the phone that deployed the watchdog (ID-417), so an alert
/// read on an iPhone from a watchdog deployed from Android had Play's link alone; an alert can be read on any device, and the
/// app is on both stores.
const String kEmailReviewText =
    "Reviews are how other people find cfg-pia-wg. If it's kept your VPN up, a quick 30-second review really helps both "
    'the community and me. I read every review.';

/// The part of [kEmailReviewText] shown in bold in the HTML email.
const String kEmailReviewBold = 'a quick 30-second review';

/// The donation ask, shown in place of the review ask when the app was not bought from a store (ID-888).
const String kEmailDonationText = 'Please make a donation to keep this app free and available to the community.';

const List<String> kEmailSignOff = ['Thank you,', 'cfg-pia-wg by Exponentially Digital'];

/// Which request ends the email: the review one when the app was bought from a store, the donation one when it was not.
enum EmailEnding { review, donation }

/// The sentence used when a watchdog has never been saved, so no interval is actually scheduled.
const String kIntervalNotSet = 'Interval: not set, watchdog has yet to be saved and deployed';

/// What the email is about. The word is the subject's STATUS, apart from the test email's.
enum EmailStatus { success, recovered, failed, test }

/// A tile under the status banner: a label, a figure and bullets beneath it.
class EmailTile {
  const EmailTile({required this.label, required this.figure, this.figureColour = kWarn, this.bullets = const []});
  final String label, figure;
  final Color figureColour;
  final List<String> bullets;
}

/// One entry of the TIMELINE: when, what, and in what colour. A [pending] entry is one that has not happened yet.
class EmailTimelineEntry {
  const EmailTimelineEntry({required this.time, required this.text, required this.colour, this.pending = false});
  final String time, text;
  final Color colour;
  final bool pending;
}

/// One line of CHECKS AFTER THE REBUILD: a tick when [ok], a cross when not.
class EmailCheck {
  const EmailCheck(this.text, {required this.ok});
  final String text;
  final bool ok;
}

/// A note under WHAT HAPPENED, in an amber bar: the default connection, or the server list fallback.
class EmailNote {
  const EmailNote(this.title, this.text);
  final String title, text;
}

/// Everything an email says, which [buildEmailHtml] draws.
class AlertEmail {
  const AlertEmail({
    required this.status,
    required this.slotLabel,
    required this.opening,
    required this.whatHappened,
    required this.router,
    this.slot = 0,
    this.headline = '',
    this.preheader = '',
    this.likelyCause = '',
    this.tiles = const [],
    this.notes = const [],
    this.checks = const [],
    this.whatToDo = const [],
    this.timeline = const [],
    this.historyCounts = (ok: '0', failed: '0', since: ''),
    this.missedLine = '',
    this.routerLog,
    this.howToDisable = true,
    this.ending = EmailEnding.review,
  });

  final EmailStatus status;

  /// `wgcN:region`, or `wgcN` before a region is set. [slot] is N, for the slot's colour; 0 when unknown.
  final String slotLabel;
  final int slot;

  /// The banner's sentence, under the slot label.
  final String opening;

  /// The banner's heading, such as "SUCCESS - TUNNEL REBUILT". Empty takes the status's own.
  final String headline;

  /// The line an inbox shows beside the subject; hidden in the email itself.
  final String preheader;

  /// Why it failed, in a sentence, when the script can say; empty otherwise.
  final String likelyCause;
  final List<EmailTile> tiles;

  /// `Label: value` rows, an empty one dropped.
  final List<String> whatHappened;
  final List<EmailNote> notes;
  final List<EmailCheck> checks;
  final List<String> whatToDo;
  final List<EmailTimelineEntry> timeline;
  final List<String> router;

  /// The numbers for the HISTORY section's two tiles, and the date they count from.
  final ({String ok, String failed, String since}) historyCounts;
  final String missedLine;
  final String? routerLog;
  final bool howToDisable;
  final EmailEnding ending;
}

/// `wgcN:region`, or `wgcN` before the slot has a region.
String emailSlotLabel(int slot, String region) => region.isEmpty ? 'wgc$slot' : 'wgc$slot:$region';

/// Router-side facts every email carries, read in a single round trip by [RouterWatchdog].
/// The deployed script reads the same values for itself.
class RouterEmailFacts {
  final String name, lanIp, model, firmware, time, uptime, sinceDate, okCount, failCount, desc, interval;

  const RouterEmailFacts({
    this.name = '',
    this.lanIp = '',
    this.model = '',
    this.firmware = '',
    this.time = '',
    this.uptime = '',
    this.sinceDate = '',
    this.okCount = '0',
    this.failCount = '0',
    this.desc = '',
    this.interval = '',
  });

  /// Parses the marker-prefixed output of [kEmailFactsCommand]; a short reply leaves the rest empty
  /// rather than throwing, because a missing uptime is no reason to fail a test email.
  factory RouterEmailFacts.parse(String raw) {
    final f = raw.split('\n').map((l) => l.startsWith('|') ? l.substring(1).trim() : l.trim()).toList();
    String at(int i) => i < f.length ? f[i] : '';
    final ddns = at(0), lanHost = at(1), lanIp = at(2);
    return RouterEmailFacts(
      name: [ddns, lanHost].firstWhere((n) => n.isNotEmpty, orElse: () => lanIp),
      lanIp: lanIp,
      model: at(3),
      firmware: at(4),
      time: at(5),
      uptime: at(6),
      sinceDate: at(7),
      okCount: at(8).isEmpty ? '0' : at(8),
      failCount: at(9).isEmpty ? '0' : at(9),
      desc: at(10),
      interval: at(11),
    );
  }

  /// [desc] stands in for the router's own `wgcN_desc` when the caller knows better (ID-049). [sentBy] is the app
  /// version and build when the app itself sends the email, as the test email is; the emails a script sends
  /// say which build deployed that script instead (ID-634).
  List<String> routerRows(int slot, {String? desc, String sentBy = ''}) => [
        'Name: $name${lanIp.isEmpty || lanIp == name ? '' : ' ($lanIp)'}',
        if (model.isNotEmpty || firmware.isNotEmpty) 'Model: $model, firmware $firmware',
        if (time.isNotEmpty) 'Time: $time',
        if (uptime.isNotEmpty) 'Uptime: $uptime',
        'Watchdog: ${(desc ?? this.desc).isEmpty ? 'region not yet set, configuration pending deployment' : 'wgc$slot:${desc ?? this.desc}'}'
            '${sentBy.isEmpty ? '' : ', sent by cfg-pia-wg $sentBy'}',
      ];

  /// The same three counters, short enough for the ABOUT screen's width.
  ///
  /// Null when the router has never recorded any, which is the state before a watchdog has ever
  /// run: the screen then shows nothing at all rather than an empty row.
  String? get shortHistoryLine =>
      sinceDate.isEmpty ? null : 'Since $sinceDate: $okCount successful & $failCount unsuccessful reconfigures';

  /// The same counters for the HTML email's two tiles.
  ({String ok, String failed, String since}) get historyCounts =>
      (ok: okCount, failed: failCount, since: sinceDate.isEmpty ? 'today' : sinceDate);

  /// Read from NVRAM, never from the unsaved dialog, so an email can never state a schedule that is
  /// not actually running.
  String get intervalRow => interval.isEmpty ? kIntervalNotSet : 'Interval: $interval minutes';
}
