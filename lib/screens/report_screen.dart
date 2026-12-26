// screens/report_screen.dart - REPORT A PROBLEM, what goes into a GitHub issue, shown before it goes (ID-1159).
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
// ABOUT asks for the router login and then opens this. With a login the report holds the build details, the app log and
// a block of the router log, all redacted; without one, or when the router can't be read, the build details alone, since
// the device names that have to come out are read from the router. Nothing is sent from here: the report is put on the
// clipboard and GitHub is opened for the user to paste it.

import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../help_anchors.dart';
import '../issue_report.dart';
import '../l10n.dart';
import '../router_command.dart';
import '../router_log_scrub.dart';
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import '../widgets/app_button.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/help_button.dart';

const double _kBoxHeight = 280;
const double _kGap = 8;

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.controller, required this.details, required this.issueUrl, this.credentials, this.testClientFactory, this.clock});

  /// The session: its log, its secrets, its router connection and its clipboard.
  final SessionController controller;

  /// The build information, as ABOUT shows it.
  final String details;

  /// The GitHub page to open, which asks for the report to be pasted.
  final String issueUrl;

  /// The router login, or null when the user gave none.
  final (String, String, String)? credentials;

  /// Replaces the SSH connection in tests.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;

  /// Today, in tests.
  final DateTime Function()? clock;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  ReportParts? _parts;
  ReportRouterLog? _log;
  ReportBlock? _block;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load() async {
    final c = widget.controller;
    final appLog = c.log.map((e) => e.message).join('\n');
    final creds = widget.credentials;
    var parts = ReportParts(details: widget.details, appLog: '', routerLog: '');
    ReportRouterLog? log;
    if (creds != null) {
      final (ip, user, pass) = creds;
      try {
        final client = c.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
        final names = parseNetworkNames((await runRouterCommand(client, kNetworkNamesCommand)).stdout);
        final routerLog = (await runRouterCommand(client, kReportRouterLogCommand, allowFailure: true)).stdout.trimRight();
        parts = redactReport(details: widget.details, appLog: appLog, routerLog: routerLog, names: names, secrets: c.secretForms);
        log = ReportRouterLog(parts.routerLog.isEmpty ? const [] : parts.routerLog.split('\n'), widget.clock?.call() ?? DateTime.now());
      } catch (_) {
        // The logs are left out and the screen says so: without the names they can't be redacted.
      }
    }
    if (!mounted) return;
    setState(() {
      _parts = parts;
      _log = log;
      _block = log?.block(log.newestStart);
    });
  }

  Future<void> _pick({required bool from}) async {
    final log = _log!, block = _block!;
    final first = log.first, last = log.last;
    if (first == null || last == null) return;
    var start = block.from ?? first, end = block.to ?? last;
    final chosen = await _dateAndTime(from ? start : end, first, last);
    if (chosen == null) return;
    if (from) {
      start = chosen;
      if (end.isBefore(start)) end = start;
    } else {
      end = chosen;
      if (start.isAfter(end)) start = end;
    }
    setState(() => _block = log.range(start, end));
  }

  Future<DateTime?> _dateAndTime(DateTime now, DateTime first, DateTime last) async {
    final day = await showDatePicker(context: context, initialDate: now, firstDate: first, lastDate: last);
    if (day == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
    return time == null ? null : DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  Future<void> _copyAndOpen(String report) async {
    await widget.controller.copyToClipboard(report, armAutoClear: false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(currentL10n.reportCopied)));
    final url = Uri.parse(widget.issueUrl);
    if (await canLaunchUrl(url)) await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  String _when(DateTime? t) {
    if (t == null) return '-';
    final m = MaterialLocalizations.of(context);
    return '${m.formatShortMonthDay(t)} ${m.formatTimeOfDay(TimeOfDay.fromDateTime(t), alwaysUse24HourFormat: true)}';
  }

  Widget _note(String text, {Color colour = kMuted}) => Padding(
        padding: const EdgeInsets.only(bottom: _kGap),
        child: Text(text, style: TextStyle(color: colour, fontSize: 12)),
      );

  Widget _half(String key, String label, VoidCallback? onPressed) =>
      Expanded(child: AppButton(keyValue: key, label: label, fontSize: 12, onPressed: onPressed, fullWidth: true));

  /// The router log's controls. [kept] is how many of the block's lines the report has room for.
  List<Widget> _range(int kept) {
    final l = context.l10n, log = _log!, block = _block!;
    final start = block.indexes.isEmpty ? log.newestStart : block.indexes.first;
    final atStart = start == 0, atEnd = block.indexes.isEmpty || block.indexes.last >= log.lines.length - 1;
    return [
      _note(l.reportRouterLines(kept)),
      Row(children: [
        _half('report_from', l.reportFrom(_when(block.from)), log.first == null ? null : () => _pick(from: true)),
        const SizedBox(width: _kGap),
        _half('report_to', l.reportTo(_when(block.to)), log.first == null ? null : () => _pick(from: false)),
      ]),
      const SizedBox(height: _kGap),
      Row(children: [
        _half('report_earlier', l.reportEarlier, atStart ? null : () => setState(() => _block = log.block(start - kReportBlockLines))),
        const SizedBox(width: _kGap),
        _half('report_later', l.reportLater, atEnd ? null : () => setState(() => _block = log.block(start + kReportBlockLines))),
      ]),
      const SizedBox(height: _kGap),
      if (block.total == 0) _note(l.reportNoLines, colour: kWarn) else if (kept < block.total) _note(l.reportLastLines(kept, block.total), colour: kWarn),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, parts = _parts;
    final report = parts == null ? null : composeReport(details: parts.details, appLog: parts.appLog, routerLines: _log == null ? null : _block!.lines);
    return AppScaffold(
      showClose: false,
      maxContentWidth: kFormMaxWidth,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ScreenHeading(l.reportTitle, key: const Key('report_heading'), colour: kAboutColour),
        const SizedBox(height: 12),
        _note(l.reportIntro),
        if (report == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: kHighlight)))
        else ...[
          if (_log == null) _note(l.reportNoLogin, colour: kWarn) else ..._range(report.$2),
          Container(
            height: _kBoxHeight,
            decoration: BoxDecoration(color: kConfigBg, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(8)),
            padding: const EdgeInsets.all(10),
            child: SingleChildScrollView(
              key: const Key('report_box'),
              child: SelectableText(report.$1, key: const Key('report_text'), style: const TextStyle(color: kText, fontSize: 11, height: 1.5)),
            ),
          ),
        ],
        const SizedBox(height: 16),
        AppButton(keyValue: 'report_send', label: l.reportCopyOpen, fullWidth: true, onPressed: report == null ? null : () => _copyAndOpen(report.$1)),
        const SizedBox(height: 12),
        Row(children: [
          const Expanded(child: HelpButton(keyValue: 'screen_help', anchor: kHelpAbout, fullWidth: true)),
          const SizedBox(width: 12),
          Expanded(
            child: AppButton(
                keyValue: 'report_cancel', label: l.buttonCancel, role: ButtonRole.dismiss, fullWidth: true, onPressed: () => Navigator.of(context).pop()),
          ),
        ]),
      ]),
    );
  }
}
