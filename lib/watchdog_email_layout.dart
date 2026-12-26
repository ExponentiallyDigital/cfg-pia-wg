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
import 'l10n.dart';

// ─── Email layout ────────────────────────────────────────────────────────────────
//
// One layout, two writers: the deployed script writes alert bodies in shell, the app writes the
// test email here in Dart. Every word of both is a string of the language files whose name starts with `mail` (ID-1092), and a
// test asserts the generated script reproduces the page. An email is one [AlertEmail], and `buildEmailHtml` (watchdog_email_html.dart) writes it as
// HTML, the only form it is sent in (ID-884, ID-885): mailsend-go cannot send a two-part message that Gmail reads, measured 2026-12-18.

const String kPlayStoreUrl =
    'https://play.google.com/store/apps/details?id=com.exponentiallydigital.pia_wireguard_cfga&showAllReviews=true';

/// The two ways to give, from README section 12 (ID-884).
const String kPayPalUrl = 'https://www.paypal.com/donate/?hosted_button_id=QJYPGRLG2RPBS';
const String kPatreonUrl = 'https://www.patreon.com/cw/ExponentiallyDigital';

/// Where "Report" in an email's footer goes: a new issue, not the list.
const String kReportProblemUrl = 'https://github.com/ExponentiallyDigital/cfg-pia-wg/issues/new';

const String kWebsiteUrl = 'https://exponentiallydigital.com';

/// The steps of WHAT TO DO, numbered. Each button and screen is named by its own string, so an email can't name one the app has
/// renamed (ID-263). The full path through the app is given, as Andrew asked on 2026-12-18, and the HTML colours each name as the
/// app does.
List<String> emailWhatToDo(AppLocalizations l) => [
      '1. ${l.mailStepLogin(l.screenWatchdog, l.buttonCreateEdit)}',
      '2. ${l.mailStepHistory(l.screenWatchdog, l.buttonViewWatchdogLog)}',
      '3. ${l.mailStepWait}',
      '4. ${l.mailStepRouterLog}',
      '5. ${l.mailStepAccount}',
    ];

/// The README anchor each step of WHAT TO DO links to, in the steps' order (ID-883).
const String _kHelpLogin = 'wd-login', _kHelpLogs = 'wd-logs';
const List<String> kEmailHelpAnchors = [_kHelpLogin, _kHelpLogs, _kHelpLogin, _kHelpLogs, _kHelpLogin];

/// The README section [anchor] in the README of the language [code].
String emailHelpUrl(String code, String anchor) =>
    'https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/README${code == 'en' ? '' : '.$code'}.md#$anchor';

/// Which request ends the email: the review one when the app was bought from a store, the donation one when it was not.
enum EmailEnding { review, donation }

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
  List<String> routerRows(int slot, AppLocalizations l, {String? desc, String sentBy = ''}) {
    final region = desc ?? this.desc;
    final watchdog = region.isEmpty ? l.mailNoRegion : emailSlotLabel(slot, region);
    return [
      '${l.mailRowName}: $name${lanIp.isEmpty || lanIp == name ? '' : ' ($lanIp)'}',
      if (model.isNotEmpty || firmware.isNotEmpty) '${l.mailRowModel}: ${l.mailModelValue(model, firmware)}',
      if (time.isNotEmpty) '${l.mailRowTime}: $time',
      if (uptime.isNotEmpty) '${l.mailRowUptime}: $uptime',
      '${l.mailRowWatchdog}: ${sentBy.isEmpty ? watchdog : l.mailSentBy(watchdog, sentBy)}',
    ];
  }

  /// The same three counters, short enough for the ABOUT screen's width.
  ///
  /// Null when the router has never recorded any, which is the state before a watchdog has ever
  /// run: the screen then shows nothing at all rather than an empty row.
  String? shortHistoryLine(AppLocalizations l) => sinceDate.isEmpty ? null : l.aboutHistoryLine(sinceDate, okCount, failCount);

  /// The same counters for the HTML email's two tiles.
  ({String ok, String failed, String since}) historyCounts(AppLocalizations l) =>
      (ok: okCount, failed: failCount, since: sinceDate.isEmpty ? l.mailToday : sinceDate);

  /// Read from NVRAM, never from the unsaved dialog, so an email can never state a schedule that is
  /// not actually running.
  String intervalRow(AppLocalizations l) =>
      '${l.mailRowInterval}: ${interval.isEmpty ? l.mailIntervalNotSet : l.mailMinutes(interval)}';
}
