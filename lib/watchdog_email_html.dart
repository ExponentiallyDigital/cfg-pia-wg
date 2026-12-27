// watchdog_email_html.dart - the HTML version of the watchdog's alert and test emails (ID-884, ID-885).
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
// A dark card in the app's own colours, drawn in tables with inline styles because mail clients ignore most else: no image, no
// script, no tracking pixel, and a hidden line the inbox shows beside the subject. Every colour is read from app_colors.dart, so the
// email and the app cannot drift apart (ID-880, ID-881). Every value that came from outside - a device's name, a log line,
// PIA's own words - is escaped before it is put in, because a device named `<b>` must not change the card.
//
// One set of pieces, two writers: [buildEmailHtml] puts them together in Dart for the test email, and [emailShellFunctions] turns each
// into a shell function the deployed script calls, so the router writes the very same HTML (ID-885). The pieces are built with markers
// where a value goes; the shell function fills each marker from its arguments, escaping a text one.

import 'dart:ui' show Color;

import 'app_colors.dart';
import 'l10n.dart';
import 'review_service.dart' show kAppStoreListingUrl;
import 'router_log_paging.dart' show WatchdogLogTone, kShellLogErrorPattern, kShellLogSuccessPattern, watchdogLogTone;
import 'watchdog_email_layout.dart';

/// `#RRGGBB` for [c].
String emailHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// [s] safe to put in HTML: `&`, `<`, `>` and the quotes escaped.
String escapeHtml(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&#39;');

/// [s] with every character above ASCII written as a numeric entity, so the message is seven-bit clean whatever a mailer does to it.
String emailAscii(String s) => s.runes.map((r) => r < 128 ? String.fromCharCode(r) : '&#$r;').join();

const String _sans = "-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
const String _kNoSize = 'font-size:0;line-height:0;';
const String _kApp = 'cfg-pia-wg';
const String _kMaker = 'Exponentially Digital';
const String _mono = "SFMono-Regular,Consolas,Menlo,'Liberation Mono',monospace";
const String _kTableOpen = '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"';

/// The button colours: Play's green and the App Store's blue (white text on each is 4.5:1 or better), PayPal's blue, and Patreon's
/// navy with its coral edge, because Patreon's coral under white text fails the contrast check.
const Color _kPlayGreen = Color(0xFF01875F);
const Color _kStoreBlue = Color(0xFF0071E3);
const Color _kPayPalBlue = Color(0xFF0070BA);
const Color _kPatreonNavy = Color(0xFF052D49);
const Color _kPatreonEdge = Color(0xFFF96854);
const Color _kWhite = Color(0xFFFFFFFF);

String _c(Color c) => emailHex(c);

/// `style="..."` for [css].
String _st(String css) => ' style="$css"';

String _span(Color colour, String inner, {bool mono = false, bool bold = false}) =>
    '<span${_st('color:${_c(colour)};${mono ? 'font-family:$_mono;' : ''}${bold ? 'font-weight:700;' : ''}')}>$inner</span>';

String _link(String url, String text) =>
    '<a href="${escapeHtml(url)}"${_st('color:${_c(kHighlight)};text-decoration:underline;')}>$text</a>';

/// A full-width row of the outer table holding [inner].
String _row(String inner, {String pad = '22px 24px 4px 24px', String extra = ''}) =>
    '    <tr><td${_st('padding:$pad;$extra')}>\n$inner\n    </td></tr>\n';

/// A section heading: teal, spaced, bold, with a rule under it.
String _heading(String title, {String note = ''}) => '      <div${_st('font-size:12px;font-weight:700;letter-spacing:1.5px;'
    'color:${_c(kHighlight)};padding-bottom:8px;border-bottom:1px solid ${_c(kBorder)};')}>${escapeHtml(title)}'
    '${note.isEmpty ? '' : ' ${_span(kMuted, escapeHtml(note))}'}</div>\n';

String _slotLabelHtml(AlertEmail e) {
  final colour = slotColour(e.slot);
  final text = escapeHtml(e.slotLabel);
  return colour == null ? text : _span(colour, text, mono: true);
}

/// [escaped] text with the names of the app's buttons in the colours the app gives them, WATCHDOG and CREATE/EDIT blue and
/// VIEW ROUTER WATCHDOG LOG orange.
String _withPaths(String escaped, AppLocalizations l) {
  final viewLog = escapeHtml(l.buttonViewWatchdogLog);
  // The longest first: one name can be part of another.
  final names = [viewLog, escapeHtml(l.buttonCreateEdit), escapeHtml(l.screenWatchdog)]..sort((a, b) => b.length.compareTo(a.length));
  return escaped.replaceAllMapped(RegExp(names.map(RegExp.escape).join('|')),
      (m) => _span(m.group(0) == viewLog ? kRouterLogColour : kWatchdogColour, m.group(0)!, bold: true));
}

final RegExp _slotInText = RegExp(r'\bwgc([1-5])(?::[\w.-]+| pia-[\w.-]+)?');

/// [escaped] text with each slot label, `wgc5` or `wgc5:pia-aus_melbourne`, in its slot's colour.
String _withSlots(String escaped) => escaped.replaceAllMapped(_slotInText, (m) {
      final colour = slotColour(int.parse(m.group(1)!));
      return colour == null ? m.group(0)! : _span(colour, m.group(0)!);
    });

/// A button: a filled cell with white text, which is how every mail client draws one.
String _button(String label, String url, Color bg, {Color? edge}) {
  final border = edge == null ? '' : 'border:1px solid ${_c(edge)};';
  // The table is full width, so each button's cell is stretched to fill it; the label is centred in the cell, not left in it.
  return '<td width="50%" align="center" bgcolor="${_c(bg)}"${_st('background:${_c(bg)};$border' 'border-radius:6px;text-align:center;')}>'
      '<a href="${escapeHtml(url)}"${_st('display:inline-block;padding:10px 18px;font-size:13px;font-weight:700;'
          'letter-spacing:0.5px;color:${_c(_kWhite)};text-decoration:none;')}>$label</a></td>';
}

String _buttons(List<String> cells) => '      $_kTableOpen><tr>'
    '${cells.join('<td width="10"${_st(_kNoSize)}>&nbsp;</td>')}</tr></table>';

/// The colour a status takes: its banner's stripe and heading.
Color emailStatusColour(EmailStatus s) => switch (s) {
      EmailStatus.success || EmailStatus.test => kHighlight,
      EmailStatus.recovered => kWarn,
      EmailStatus.failed => kError,
    };

Color _bannerBg(EmailStatus s) => switch (s) {
      EmailStatus.success || EmailStatus.test => kTagTunnelBg,
      EmailStatus.recovered => kTagPlainBg,
      EmailStatus.failed => kTagFailedBg,
    };

String _defaultHeadline(EmailStatus s, AppLocalizations l) => switch (s) {
      EmailStatus.success => '$_kGood${l.mailHeadRebuilt}',
      EmailStatus.recovered => '$_kGood${l.mailHeadRecovered}',
      EmailStatus.failed => '$_kBad${l.mailHeadFailed}',
      EmailStatus.test => '$_kGood${l.mailHeadTest}',
    };

/// The mark before a banner's heading.
const String _kGood = '$_kTick  ';
const String _kBad = '$_kCross  ';

/// The page's opening: the document, the page colour and the card's own table, up to where its rows begin.
String _docOpen(AlertEmail e, AppLocalizations l) => '<!DOCTYPE html>\n<html lang="${l.localeName.replaceAll('_', '-')}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
    '<meta name="color-scheme" content="dark"><title>${escapeHtml(e.slotLabel)}</title></head>\n'
    '<body${_st('margin:0;padding:0;background:${_c(kBg)};font-family:$_sans;')}>\n'
    '$_kTableOpen bgcolor="${_c(kBg)}"><tr><td align="center"${_st('padding:12px;')}>\n'
    '  <table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0" bgcolor="${_c(kBg)}"'
    '${_st('width:100%;max-width:600px;background:${_c(kBg)};border:1px solid ${_c(kBorder)};border-radius:10px;font-family:$_sans;')}>\n';

/// The last line of every email (ID-1113): a router whose app was updated runs the old scripts until the app logs in once.
String _reminder(AppLocalizations l) => _row('      ${escapeHtml(l.mailLoginReminder)}',
    pad: '0 24px 18px 24px', extra: 'font-size:12px;line-height:1.55;color:${_c(kMuted)};');

String _docClose() => '  </table>\n</td></tr></table>\n</body></html>\n';

/// The company, as a link, after the app's name.
String _byMaker(AppLocalizations l) => ' ${_withPart(l.mailByMaker(_kMaker), _kMaker, (name) => _link(kWebsiteUrl, name))}';

String _header(AlertEmail e, AppLocalizations l) => _row(
      '      ${e.preheader.isEmpty ? '' : _preheader(e.preheader)}'
      '<span${_st('font-size:16px;font-weight:600;color:${_c(kText)};')}>${_span(kHighlight, '●')}  cfg-pia-wg</span>'
      '<span${_st('padding-left:10px;font-size:11px;color:${_c(kMuted)};')}>${_byMaker(l)}</span>',
      pad: '18px 24px 14px 24px',
      extra: 'border-bottom:1px solid ${_c(kBorder)};',
    );

/// The line an inbox shows beside the subject, hidden in the email, padded so the body's first words don't follow it.
String _preheader(String text) => '<div${_st('display:none;max-height:0;overflow:hidden;mso-hide:all;font-size:1px;line-height:1px;'
    'color:${_c(kBg)};opacity:0;')}>${escapeHtml(text)}${' &zwnj;&nbsp;' * 8}</div>';

/// The banner up to the sentence under the slot label; a likely cause and [_bannerEnd] follow.
String _bannerOpen(AlertEmail e, AppLocalizations l) {
  final colour = emailStatusColour(e.status);
  final headline = e.headline.isEmpty ? _defaultHeadline(e.status, l) : e.headline;
  return '    <tr><td${_st('padding:0;')}>$_kTableOpen><tr>'
      '<td width="6" bgcolor="${_c(colour)}"${_st('background:${_c(colour)};font-size:0;line-height:0;')}>&nbsp;</td>'
      '<td bgcolor="${_c(_bannerBg(e.status))}"${_st('background:${_c(_bannerBg(e.status))};padding:18px 24px;')}>'
      '<div${_st('font-size:11px;font-weight:700;letter-spacing:1.5px;color:${_c(colour)};')}>${escapeHtml(headline)}</div>'
      '<div${_st('font-size:20px;font-weight:600;color:${_c(kText)};padding-top:6px;font-family:$_mono;')}>${_slotLabelHtml(e)}</div>'
      '<div${_st('font-size:14px;line-height:1.5;color:${_c(kText)};padding-top:8px;')}>${escapeHtml(e.opening)}</div>';
}

String _causeBlock(Color colour, String text, AppLocalizations l) =>
    '<div${_st('margin-top:12px;border-top:1px solid ${_c(kBorder)};padding-top:10px;font-size:13px;line-height:1.55;color:${_c(kText)};')}>'
    '<b${_st('font-size:10px;letter-spacing:1.5px;color:${_c(colour)};')}>${escapeHtml(l.mailLikelyCause)}</b><br>${escapeHtml(text)}</div>';

String _bannerEnd() => '</td></tr></table></td></tr>\n';

String _banner(AlertEmail e, AppLocalizations l) =>
    '${_bannerOpen(e, l)}${e.likelyCause.isEmpty ? '' : _causeBlock(emailStatusColour(e.status), e.likelyCause, l)}${_bannerEnd()}';

String _li(String text) => '<li>${escapeHtml(text)}</li>';

/// The bullets under a tile's figure; nothing when there are none.
String _ul(String items) => items.isEmpty
    ? ''
    : '<ul${_st('margin:6px 0 0 0;padding:0 0 0 16px;font-size:11px;line-height:1.6;color:${_c(kMuted)};')}>$items</ul>';

String _tileHtml(String label, String figure, String colourHex, String bulletsHtml, String width) => '<td width="$width" valign="top" bgcolor="${_c(kField)}"'
    '${_st('background:${_c(kField)};border:1px solid ${_c(kBorder)};border-radius:8px;padding:14px 16px;')}>'
    '<div${_st('font-size:10px;font-weight:700;letter-spacing:1.5px;color:${_c(kMuted)};')}>${escapeHtml(label)}</div>'
    '<div${_st('font-size:22px;font-weight:600;color:$colourHex;padding-top:4px;font-family:$_mono;')}>${escapeHtml(figure)}</div>'
    '$bulletsHtml</td>';

String _tile(EmailTile t, String width) =>
    _tileHtml(t.label, t.figure, _c(t.figureColour), _ul(t.bullets.map(_li).join()), width);

String _tileGap() => '<td width="12"${_st(_kNoSize)}>&nbsp;</td>';

/// The row holding the tiles, around [cells].
String _tilesRow(String cells) => _row('      $_kTableOpen><tr>$cells</tr></table>', pad: '20px 24px 4px 24px');

String _tiles(AlertEmail e) {
  if (e.tiles.isEmpty) return '';
  final width = e.tiles.length == 1 ? '100%' : '50%';
  return _tilesRow(e.tiles.map((t) => _tile(t, width)).join(_tileGap()));
}

/// A table of rows, each `<tr>` from [rows], in 13 px text.
String _table(Iterable<String> rows) => '      $_kTableOpen${_st('font-size:13px;line-height:1.5;')}>'
    '${rows.join()}</table>\n';

String _labelRowParts(String label, String value) =>
    '<tr><td width="110" valign="top"${_st('padding:10px 12px 0 0;color:${_c(kMuted)};')}>${escapeHtml(label)}</td>'
    '<td valign="top"${_st('padding:10px 0 0 0;color:${_c(kText)};')}>${_withSlots(escapeHtml(value))}</td></tr>';

String _labelRow(String row) {
  final i = row.indexOf(': ');
  if (i < 0) return '<tr><td colspan="2"${_st('padding:10px 0 0 0;color:${_c(kText)};')}>${escapeHtml(row)}</td></tr>';
  return _labelRowParts(row.substring(0, i), row.substring(i + 2));
}

String _section(String title, Iterable<String> rows, {String note = ''}) =>
    rows.isEmpty ? '' : _row('${_heading(title, note: note)}${_table(rows)}');

String _noteBar(String title, String text) => _row(
    '      $_kTableOpen><tr>'
    '<td width="4" bgcolor="${_c(kWarn)}"${_st('background:${_c(kWarn)};font-size:0;line-height:0;')}>&nbsp;</td>'
    '<td bgcolor="${_c(kField)}"${_st('background:${_c(kField)};padding:12px 16px;font-size:13px;line-height:1.55;color:${_c(kText)};')}>'
    '<b${_st('color:${_c(kWarn)};')}>${escapeHtml(title)}</b> ${escapeHtml(text)}</td></tr></table>',
    pad: '16px 24px 4px 24px');

String _noteBars(AlertEmail e) => e.notes.map((n) => _noteBar(n.title, n.text)).join();

const String _kTick = '✓';
const String _kCross = '✗';

String _checkRow(String colourHex, String mark, String text) =>
    '<tr><td width="26" valign="top"${_st('padding:10px 0 0 0;color:$colourHex;font-weight:700;')}>$mark</td>'
    '<td valign="top"${_st('padding:10px 0 0 0;color:${_c(kText)};')}>${escapeHtml(text)}</td></tr>';

String _checks(AlertEmail e, AppLocalizations l) => _section(
    l.mailChecks, e.checks.map((c) => _checkRow(_c(c.ok ? kHighlight : kError), c.ok ? _kTick : _kCross, c.text)));

/// WHAT TO DO: numbered, the number in a teal disc, the app's button names in the app's colours. Each step is a link to
/// the README section that answers it, in the email's language (ID-883), in the order [emailWhatToDo] gives them.
String _whatToDo(AlertEmail e, AppLocalizations l) => _section(
    l.mailWhatToDo,
    e.whatToDo.indexed.map((numbered) {
      final (index, step) = numbered;
      final link = index < kEmailHelpAnchors.length ? emailHelpUrl(l.localeName, kEmailHelpAnchors[index]) : null;
      final dot = step.indexOf('. ');
      final number = dot > 0 ? step.substring(0, dot) : '';
      final text = dot > 0 ? step.substring(dot + 2) : step;
      return '<tr><td width="30" valign="top"${_st('padding:10px 0 0 0;')}><span${_st('display:inline-block;width:22px;height:22px;'
          'line-height:22px;text-align:center;border-radius:11px;background:${_c(kHighlight)};color:${_c(kBg)};font-weight:700;font-size:12px;')}>'
          '${escapeHtml(number)}</span></td><td valign="top"${_st('padding:10px 0 0 0;color:${_c(kText)};')}>'
          '${_stepLink(link, _withPaths(_withSlots(escapeHtml(text)), l))}</td></tr>';
    }));

String _stepLink(String? url, String html) =>
    url == null ? html : '<a href="${escapeHtml(url)}"${_st('color:${_c(kText)};text-decoration:underline;')}>$html</a>';

const String _kDotDone = '●';
const String _kDotPending = '○';

String _timelineRule() => '<tr><td></td><td valign="top"${_st('color:${_c(kBorder)};line-height:1.2;')}>│</td><td></td></tr>';

String _timelineRow(String time, String text, String dotColourHex, String dot, String timeColourHex) =>
    '<tr><td width="78" valign="top"${_st('padding:2px 0 0 0;font-family:$_mono;font-size:12px;color:$timeColourHex;')}>'
    '${escapeHtml(time)}</td><td width="22" valign="top"${_st('padding:2px 0 0 0;color:$dotColourHex;')}>$dot</td>'
    '<td valign="top"${_st('padding:2px 0 0 0;color:${_c(kText)};')}>${escapeHtml(text)}</td></tr>';

String _timeline(AlertEmail e, AppLocalizations l) {
  if (e.timeline.isEmpty) return '';
  final rows = <String>[];
  for (final t in e.timeline) {
    if (rows.isNotEmpty) rows.add(_timelineRule());
    rows.add(_timelineRow(t.time, t.text, _c(t.colour), t.pending ? _kDotPending : _kDotDone, _c(t.pending ? kWarn : kMuted)));
  }
  return _section(l.mailTimeline, rows);
}

String _countTile(String figure, Color colour, String label) => '<td width="50%" valign="top" bgcolor="${_c(kField)}"'
    '${_st('background:${_c(kField)};border:1px solid ${_c(kBorder)};border-radius:8px;padding:12px 16px;')}>'
    '<div${_st('font-size:26px;font-weight:600;color:${_c(colour)};font-family:$_mono;')}>${escapeHtml(figure)}</div>'
    '<div${_st('font-size:11px;color:${_c(kMuted)};')}>${escapeHtml(label)}</div></td>';

String _missed(String text) =>
    '<div${_st('font-size:12px;line-height:1.5;color:${_c(kWarn)};padding-top:6px;')}>⚠  ${escapeHtml(text)}</div>';

String _historyHtml(AppLocalizations l, {required String ok, required String failed, required String since, String missedHtml = ''}) => _row('${_heading(l.mailHistory)}'
    '      $_kTableOpen${_st('padding-top:12px;')}><tr>'
    '${_countTile(ok, kHighlight, l.mailReconfiguresOk)}${_tileGap()}'
    '${_countTile(failed, kError, l.mailReconfiguresFailed)}</tr></table>'
    '<div${_st('font-size:12px;color:${_c(kMuted)};padding-top:8px;')}>${escapeHtml(l.mailRecordedSince(since))}</div>$missedHtml');

String _history(AlertEmail e, AppLocalizations l) {
  final h = e.historyCounts;
  return _historyHtml(l, ok: h.ok, failed: h.failed, since: h.since, missedHtml: e.missedLine.isEmpty ? '' : _missed(e.missedLine));
}

/// The router's log, around its lines, which go in a box of their own.
String _logBox(String lines, AppLocalizations l) => _row('${_heading(l.mailRouterLog)}      $_kTableOpen${_st('margin-top:12px;')}><tr>'
    '<td bgcolor="${_c(kConfigBg)}"${_st('background:${_c(kConfigBg)};border:1px solid ${_c(kBorder)};border-radius:6px;padding:12px 14px;'
        'font-family:$_mono;font-size:11px;line-height:1.6;color:${_c(kWatchdogText)};white-space:pre-wrap;word-break:break-word;')}>$lines</td></tr></table>');

/// One line of the log, in the tone the watchdog log screen gives it: [escaped] is the line, escaped and its slot labels coloured.
String _logLine(WatchdogLogTone tone, String escaped) => switch (tone) {
      WatchdogLogTone.error => _span(kError, escaped),
      WatchdogLogTone.success => _span(kHighlight, escaped),
      WatchdogLogTone.normal => escaped,
    };

String _routerLog(AlertEmail e, AppLocalizations l) {
  final log = e.routerLog;
  if (log == null) return '';
  return _logBox(log.trimRight().split('\n').map((line) => _logLine(watchdogLogTone(line), _withSlots(escapeHtml(line)))).join('\n'), l);
}

/// [text], escaped, with [part], some of its own words, drawn by [draw].
String _withPart(String text, String part, String Function(String escapedPart) draw) =>
    escapeHtml(text).replaceFirst(escapeHtml(part), draw(escapeHtml(part)));

/// The ask that ends the email: a divider, the request and its two buttons.
String _ending(AlertEmail e, AppLocalizations l) {
  final divider = _row('      <div${_st('border-top:1px solid ${_c(kBorder)};font-size:0;line-height:0;')}>&nbsp;</div>', pad: '16px 24px 0 24px');
  final text = switch (e.ending) {
    EmailEnding.review => _withPart(l.mailReviewAsk, l.mailReviewAskBold, (part) => '<b>$part</b>'),
    EmailEnding.donation => escapeHtml(l.mailDonateAsk),
  };
  final buttons = switch (e.ending) {
    EmailEnding.review => [
        _button(escapeHtml(l.mailReviewPlay), kPlayStoreUrl, _kPlayGreen),
        _button(escapeHtml(l.mailReviewApple), kAppStoreListingUrl, _kStoreBlue),
      ],
    EmailEnding.donation => [
        _button(escapeHtml(l.mailDonatePayPal), kPayPalUrl, _kPayPalBlue),
        _button(escapeHtml(l.mailDonatePatreon), kPatreonUrl, _kPatreonNavy, edge: _kPatreonEdge),
      ],
  };
  return '$divider${_row('      $text', pad: '14px 24px 4px 24px', extra: 'font-size:13px;line-height:1.55;color:${_c(kText)};')}'
      '${_row(_buttons(buttons), pad: '8px 24px 4px 24px')}';
}

String _signOff(AppLocalizations l) => _row(
    '      ${escapeHtml(l.mailThanks)}<br>${_span(kMuted, '${_span(kText, _kApp)}${_byMaker(l)}')}',
    pad: '16px 24px 18px 24px',
    extra: 'font-size:13px;line-height:1.55;color:${_c(kText)};');

/// The footer: why this arrived, how to stop it, and where to report a problem. Last, and on an alert only.
String _footer(AlertEmail e, AppLocalizations l) {
  if (!e.howToDisable) return '';
  final option = '"${l.wdEmailSwitch}"';
  final why = _withPaths(escapeHtml(l.mailFooter(e.slotLabel, l.screenWatchdog, l.buttonCreateEdit, option)), l)
      .replaceFirst(escapeHtml(e.slotLabel), _slotLabelHtml(e))
      .replaceFirst(escapeHtml(option), _span(kText, '&ldquo;${escapeHtml(l.wdEmailSwitch)}&rdquo;'));
  // The app's name is put in last: the link's own address holds it too.
  final (before, after) = _around((app) => _withPart(l.mailReport(app), l.mailReportLink, (part) => _link(kReportProblemUrl, part)));
  final report = '$before${_span(kText, _kApp)}$after';
  return _row('      <div${_st('border-top:1px solid ${_c(kBorder)};padding-top:16px;font-size:12px;line-height:1.55;color:${_c(kMuted)};')}>'
      '$why<br><br>$report</div>', pad: '4px 24px 22px 24px');
}

final RegExp _styled = RegExp(r' style="([^"]*)"');
/// A labelled row's value with only ASCII in it: what the router says of itself, such as its uptime.
final RegExp _asciiValue =
    RegExp('(<td valign="top"${_st('padding:10px 0 0 0;color:${_c(kText)};')}>)([\\x20-\\x7E]+?)(</td></tr>)');
final RegExp _fourSides = RegExp(r'padding:(\S+) (\S+) (\S+) ([^\s;]+);');

/// [html], a piece of the page or the whole of it, as [l] is read: in Arabic from the right, so the left and right of every inset change
/// places, no gap is put between letters, which join, and the router's log and a row's value in ASCII stay left to right. The direction is on the card's own
/// table too, because some mail apps drop what the page's first tags say. In every other language, [html] itself (ID-1050).
String _asRead(String html, AppLocalizations l) {
  if (!isRightToLeft(l)) return html;
  const rtl = 'dir="rtl"';
  return html
      .replaceFirst('<html ', '<html $rtl ')
      .replaceFirst('<body ', '<body $rtl ')
      .replaceFirst('<table role="presentation" width="600"', '<table $rtl role="presentation" width="600"')
      .replaceAll('<td bgcolor="${_c(kConfigBg)}"', '<td dir="ltr" bgcolor="${_c(kConfigBg)}"')
      .replaceAllMapped(_asciiValue, (m) => '${m[1]}<bdi dir="ltr">${m[2]}</bdi>${m[3]}')
      .replaceAllMapped(
          _styled,
          (m) => _st(m[1]!
              .replaceAll(RegExp(r'letter-spacing:[\d.]+px;'), '')
              .replaceAll('padding-left', 'padding-right')
              .replaceAllMapped(_fourSides, (p) => 'padding:${p[1]} ${p[4]} ${p[3]} ${p[2]};')));
}

/// The HTML version of [e], a whole document, with the page's own words in [l]. The values in [e] are already in them.
String buildEmailHtml(AlertEmail e, AppLocalizations l) => _asRead(
    [
      _docOpen(e, l),
      _header(e, l),
      _banner(e, l),
      _tiles(e),
      _section(l.mailWhatHappened, e.whatHappened.where((r) => r.isNotEmpty).map(_labelRow)),
      _noteBars(e),
      _checks(e, l),
      _whatToDo(e, l),
      _timeline(e, l),
      _section(l.mailRouter, e.router.where((r) => r.isNotEmpty).map(_labelRow)),
      _history(e, l),
      _routerLog(e, l),
      _ending(e, l),
      _signOff(l),
      _footer(e, l),
      _reminder(l),
      _docClose(),
    ].join(),
    l);

// ─── The same pieces, as shell functions (ID-885) ────────────────────────────────────────────────────────────────────────────────

/// A marker for the shell function's argument [n] (1 to 9): [kind] `t` is text, escaped; `s` is text with its slot labels
/// coloured as well; `h` is HTML that is already safe. Private-use characters, which no piece contains and escaping leaves alone.
String _mark(int n, [String kind = 't']) => '$n$kind';

final RegExp _markerPattern = RegExp('([1-9])([tshv])');

/// What [build] makes with a stand-in where its variable part goes, split into what comes before and after the stand-in.
(String, String) _around(String Function(String stand) build) {
  const stand = '';
  final html = build(stand);
  final i = html.indexOf(stand);
  return (html.substring(0, i), html.substring(i + 1));
}

/// A literal piece of the page for a `printf` format in single quotes: ASCII only, `\` and `%` doubled, `'` closed and reopened. A line
/// is broken before each `style=` (white space between a tag's attributes), so no line of a message nears the 998 characters a mail
/// line may hold.
String _formatLiteral(String s) => emailAscii(s)
    .replaceAll(r'\', r'\\')
    .replaceAll('%', '%%')
    .replaceAll("'", r"'\''")
    .replaceAll(' style="', '\n style="');

/// The piece [html] as a shell function [name]: it prints the piece, each marker filled from the argument it names.
String _shellFunction(String name, String html) {
  final format = StringBuffer();
  final args = <String>[];
  var from = 0;
  for (final m in _markerPattern.allMatches(html)) {
    format
      ..write(_formatLiteral(html.substring(from, m.start)))
      ..write('%s');
    final n = m.group(1)!;
    args.add(switch (m.group(2)) {
      't' => '"\$(hx "\$$n")"',
      's' => '"\$(hxs "\$$n")"',
      'v' => '"\$(hxv "\$$n")"',
      _ => '"\$$n"',
    });
    from = m.end;
  }
  format.write(_formatLiteral(html.substring(from)));
  return "$name() {\n  printf '$format'${args.isEmpty ? '' : ' ${args.join(' ')}'}\n}\n";
}

/// The shell helpers the functions use: `hx` escapes a text and turns each accent's `~233~` into its entity, `hxs` escapes it and colours its slot labels, as [_withSlots] does.
String emailShellHelpers() {
  final slotRules = [
    for (final n in [1, 2, 3, 4, 5])
      "-e 's@wgc$n(:[A-Za-z0-9_.-]+| pia-[A-Za-z0-9_.-]+)?@<span style=\"color:${_c(slotColour(n)!)};\">&</span>@g'",
  ].join(' ');
  return '''hx() {
  printf '%s' "\$1" | sed -e 's/&/\\&amp;/g' -e 's/</\\&lt;/g' -e 's/>/\\&gt;/g' -e 's/"/\\&quot;/g' -e "s/'/\\&#39;/g" -e 's/~\\([0-9][0-9]*\\)~/\\&#\\1;/g'
}
hxs() {
  hx "\$1" | sed -E $slotRules
}
''';
}

/// For a language read from the right, `hxv`: a row's value as `hxs` writes it, kept left to right when it holds none of the language's
/// letters, which the script writes between tildes (ID-1050). As [_asRead] does.
String _shellValueHelper(AppLocalizations l) => !isRightToLeft(l)
    ? ''
    : r'''hxv() {
  case "$1" in
    *~*) hxs "$1" ;;
    *) printf '<bdi dir="ltr">%s</bdi>' "$(hxs "$1")" ;;
  esac
}
''';

/// The headings and texts the script passes the functions that are not in the pieces: one per place a status can show.
Map<String, String> emailShellHeadlines(AppLocalizations l) => {
      'HL_SUCCESS': _defaultHeadline(EmailStatus.success, l),
      'HL_RECOVERED': _defaultHeadline(EmailStatus.recovered, l),
      'HL_FAILED': _defaultHeadline(EmailStatus.failed, l),
      'HL_DEPLOYED': '$_kGood${l.mailHeadDeployed}',
      'HL_DEPLOYFAIL': '$_kBad${l.mailHeadDeployFailed}',
    };

/// The colours, marks and texts the script hands the functions, as shell variables: the headlines are already escaped and ASCII.
String _shellConstants(AppLocalizations l) {
  final values = <String, String>{
    'C_OK': emailHex(kHighlight),
    'C_WARN': emailHex(kWarn),
    'C_ERR': emailHex(kError),
    'C_MUTED': emailHex(kMuted),
    'DOT': emailAscii(_kDotDone),
    'DOTP': emailAscii(_kDotPending),
    'TICK': emailAscii(_kTick),
    'CROSS': emailAscii(_kCross),
    for (final e in emailShellHeadlines(l).entries) e.key: emailAscii(escapeHtml(e.value)),
    'LOGERR': kShellLogErrorPattern,
    'LOGOK': kShellLogSuccessPattern,
  };
  return values.entries.map((e) => "${e.key}='${e.value}'\n").join();
}

/// The shell for the whole email: [emailShellHelpers] and the constants, then one function for each piece of the page, for slot
/// [slot]. The functions print to standard output; the script appends them to the message in the order [buildEmailHtml] puts them.
String emailShellFunctions(int slot, AppLocalizations l) {
  String m(int n, [String kind = 't']) => _mark(n, kind);
  final probe = AlertEmail(
    status: EmailStatus.success,
    slot: slot,
    slotLabel: m(2),
    preheader: m(1),
    opening: m(3),
    headline: m(1, 'h'),
    whatHappened: const [],
    router: const [],
  );
  AlertEmail withStatus(EmailStatus s) => AlertEmail(
        status: s,
        slot: slot,
        slotLabel: m(2),
        opening: m(3),
        headline: m(1, 'h'),
        whatHappened: const [],
        router: const [],
      );
  final (secOpen, secClose) = _around((s) => _section(m(1), [s]));
  final (tilesOpen, tilesClose) = _around(_tilesRow);
  final (logOpen, logClose) = _around((s) => _logBox(s, l));
  final footer = AlertEmail(
    status: EmailStatus.failed,
    slot: slot,
    slotLabel: m(1),
    opening: '',
    whatHappened: const [],
    router: const [],
  );
  final fns = <String, String>{
    'h_open': _docOpen(probe, l) + _header(probe, l),
    'h_banner_success': _bannerOpen(withStatus(EmailStatus.success), l),
    'h_banner_recovered': _bannerOpen(withStatus(EmailStatus.recovered), l),
    'h_banner_failed': _bannerOpen(withStatus(EmailStatus.failed), l),
    'h_cause': _causeBlock(emailStatusColour(EmailStatus.failed), m(1), l),
    'h_banner_end': _bannerEnd(),
    'h_tiles_open': tilesOpen,
    'h_tiles_gap': _tileGap(),
    'h_tiles_close': tilesClose,
    'h_tile': _tileHtml(m(1), m(2), m(3, 'h'), m(4, 'h'), m(5, 'h')),
    'h_li': _li(m(1)),
    'h_ul': _ul(m(1, 'h')),
    'h_sec_open': secOpen,
    'h_sec_close': secClose,
    'h_lrow': _labelRowParts(m(1), m(2, isRightToLeft(l) ? 'v' : 's')),
    'h_note': _noteBar(m(1), m(2)),
    'h_check': _checkRow(m(1, 'h'), m(2, 'h'), m(3)),
    'h_whattodo': _whatToDo(
        AlertEmail(
          status: EmailStatus.failed,
          slotLabel: '',
          opening: '',
          whatHappened: const [],
          router: const [],
          whatToDo: emailWhatToDo(l),
        ),
        l),
    'h_tl_row': _timelineRow(m(1), m(2), m(3, 'h'), m(4, 'h'), m(5, 'h')),
    'h_tl_rule': _timelineRule(),
    'h_missed': _missed(m(1)),
    'h_history': _historyHtml(l, ok: m(1), failed: m(2), since: m(3), missedHtml: m(4, 'h')),
    'h_log_open': logOpen,
    'h_log_error': _logLine(WatchdogLogTone.error, m(1, 's')),
    'h_log_success': _logLine(WatchdogLogTone.success, m(1, 's')),
    'h_log_normal': _logLine(WatchdogLogTone.normal, m(1, 's')),
    'h_log_close': logClose,
    'h_ending_review': _ending(footer, l),
    'h_ending_donation': _ending(
        const AlertEmail(
            status: EmailStatus.failed,
            slotLabel: '',
            opening: '',
            whatHappened: [],
            router: [],
            ending: EmailEnding.donation),
        l),
    'h_signoff': _signOff(l),
    'h_footer': _footer(footer, l),
    'h_close': _reminder(l) + _docClose(),
  };
  return emailShellHelpers() + _shellValueHelper(l) + _shellConstants(l) + fns.entries.map((e) => _shellFunction(e.key, _asRead(e.value, l))).join();
}
