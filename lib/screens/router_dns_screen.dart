// router_dns_screen.dart - DNS's DNS STATUS and DNS PATHS windows (ID-194).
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
// One screen draws both reports from lib/router_dns.dart's blocks, laid out like ROUTER LOG: a
// heading, one scrolling area, and COPY, REFRESH and HOME fixed below. Agreed from mockups on
// 2026-09-27: the heading, notes and labels in teal, anything read from the router in white, and
// every word selectable, with COPY still copying the whole window.
import '../l10n.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../plain_error.dart';
import '../router_dns.dart';
import '../router_session.dart' show routerConnectMessage;
import '../session_controller.dart';
import '../widgets/app_drawer.dart' show navigateToDestination;
import '../help_anchors.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/common_fields.dart' show RouterText, SlotBadge, VisualLineSelectionDelegate;
import '../widgets/log_buttons.dart';
import '../widgets/log_copy.dart';
import '../widgets/slot_text.dart';

class DnsReportScreen extends StatefulWidget {
  const DnsReportScreen({
    super.key,
    required this.title,
    required this.keyPrefix,
    required this.client,
    required this.load,
    this.onLoaded,
    this.headingColour = kHighlight,
  });

  /// DNS STATUS: is the router's DNS working, and the files behind it.
  factory DnsReportScreen.resolver({Key? key, required SSHClient client, VoidCallback? onLoaded}) => DnsReportScreen(
        key: key,
        title: currentL10n.dnsStatusName,
        headingColour: kDnsRowColours['dns_resolver_status']!,
        keyPrefix: 'resolver',
        client: client,
        load: loadResolverStatus,
        onLoaded: onLoaded,
      );

  /// DNS PATHS: where each lookup goes, and whether anyone can read it.
  factory DnsReportScreen.routing({Key? key, required SSHClient client, VoidCallback? onLoaded}) => DnsReportScreen(
        key: key,
        title: currentL10n.dnsPathsName,
        headingColour: kDnsRowColours['dns_routing']!,
        keyPrefix: 'dns_routing',
        client: client,
        load: loadDnsRouting,
        onLoaded: onLoaded,
      );

  final String title, keyPrefix;

  /// The title's colour: that of the DNS button that opens this window. The rest of the window stays teal.
  final Color headingColour;
  final SSHClient client;
  final Future<List<DnsBlock>> Function(SSHClient client) load;

  /// Called after the first read that reached the router, so SETTINGS can count the session as connected.
  final VoidCallback? onLoaded;

  @override
  State<DnsReportScreen> createState() => _DnsReportScreenState();
}

class _DnsReportScreenState extends State<DnsReportScreen> {
  late SessionController _c;
  List<DnsBlock>? _blocks;
  String? _error;
  bool _loading = false, _started = false, _reported = false;

  /// Copies a selection by where its pieces sit (ID-800), so no text needs a line break of its own to copy as a line.
  final _selection = VisualLineSelectionDelegate();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c = SessionScope.of(context);
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final blocks = await widget.load(widget.client);
      if (!mounted) return;
      setState(() {
        _blocks = blocks;
        _error = null;
      });
      if (!_reported) {
        _reported = true;
        widget.onLoaded?.call();
      }
    } catch (e) {
      // Plain English on screen (ID-108), and in the log since ID-844: plainError keeps the host, the wait and the reason,
      // and drops only Dart's wrapper and the OS error number.
      _c.logEntry('${widget.title}: ${plainError(e)}', isError: true);
      if (mounted) setState(() => _error = routerConnectMessage(e, _c.routerIp.trim()) ?? currentL10n.routerReadFailed(plainError(e)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copy() async {
    final blocks = _blocks;
    if (blocks == null) return;
    // Scrubbed like the other logs' copies (ID-1181): the report holds the router's own files.
    await copyScrubbedLog(context, _c, dnsReportText(widget.title, blocks), helpAnchor: kHelpDns);
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _blocks;
    return Material(
      color: kBg,
      child: Column(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ScreenHeading(widget.title, colour: widget.headingColour, key: Key('${widget.keyPrefix}_heading')),
              const SizedBox(height: 8),
              Expanded(
                child: blocks == null
                    ? Center(
                        child: _loading
                            ? const CircularProgressIndicator(color: kHighlight)
                            : Text(_error ?? '', style: const TextStyle(color: kError, fontSize: 13)),
                      )
                    // One selection region over the whole report, so "select all" spans all of it. A
                    // lazily built list would leave what is off screen out of the selection.
                    : SelectionArea(
                        child: SingleChildScrollView(
                          key: Key('${widget.keyPrefix}_body'),
                          // Inside the scroll view: a scroll view is a selection container of its own, so outside it the
                          // delegate would see the whole report as one piece.
                          child: SelectionContainer(
                            delegate: _selection,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              if (_error != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Text(_error!, style: const TextStyle(color: kError, fontSize: 12)),
                                ),
                              // A heading sits close to what it heads, 1 above it and not 12 (ID-786, ID-800).
                              for (var i = 0; i < blocks.length; i++)
                                Padding(
                                  padding: EdgeInsets.only(bottom: blocks[i] is DnsGroup ? 1 : 12),
                                  child: _block(blocks[i], next: i + 1 < blocks.length ? blocks[i + 1] : null),
                                ),
                            ]),
                          ),
                        ),
                      ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: LogButtonRow(children: [
            logHelpButton(kHelpDns, keyValue: '${widget.keyPrefix}_help'),
            LogButton(keyValue: '${widget.keyPrefix}_copy', label: currentL10n.buttonCopy, onPressed: blocks == null ? null : _copy),
            LogButton(
              keyValue: '${widget.keyPrefix}_refresh',
              label: currentL10n.buttonRefresh,
              busy: _loading,
              onPressed: _loading ? null : _refresh,
            ),
            LogButton(
              keyValue: '${widget.keyPrefix}_home',
              label: currentL10n.buttonHome,
              onPressed: () => navigateToDestination(context, _c, AppDestination.menu),
            ),
          ]),
        ),
      ]),
    );
  }

  static const _note = TextStyle(color: kHighlight, fontSize: 12, height: 1.45);
  static const _data = TextStyle(color: kText, fontSize: 11, height: 1.6);

  // Selecting across separate pieces of text joined them with nothing between: "dnsmasqOK172.66..." (found 2026-09-27).
  // Every text here ended in a line break for that, which was meant to be one pixel high and was a whole blank line
  // (ID-800, measured 2026-12-03); [VisualLineSelectionDelegate] now puts the line breaks in by where the pieces sit. The
  // space, as wide as a character, still separates a line from its tags.
  static const _space = Text(' ', style: TextStyle(fontSize: 12));

  static Widget _t(String text, TextStyle style) => Text(leftToRight(text), style: style);

  /// [text] with any section heading it names in the headings' own teal, so a pointer to a section
  /// reads as one (ID-581).
  static Widget _withHeadings(String text, TextStyle style) => Text.rich(TextSpan(style: style, children: [
        for (final (piece, heading) in splitOnHeadings(text))
          TextSpan(text: piece, style: heading ? const TextStyle(color: kHighlight, fontWeight: FontWeight.w700) : null),
      ]));

  /// A heading over a box has no line under it, since the box's own border is there (ID-804); over text it keeps it.
  static bool _boxed(DnsBlock? b) => b is DnsFlow || b is DnsKey || b is DnsCheck;

  Widget _block(DnsBlock b, {DnsBlock? next}) => switch (b) {
        DnsGroup(:final title) => Container(
            // Nothing under the heading's text but its line, and 1 to what it heads: a quarter of the gap it had (ID-800).
            padding: const EdgeInsets.only(top: 4),
            decoration: _boxed(next) ? null : const BoxDecoration(border: Border(bottom: BorderSide(color: kBorder))),
            child: _t(title,
                TextStyle(color: kHighlight, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: spacedLetters(1.2))),
          ),
        DnsVerdict(:final text, :final lead) => Container(
            padding: const EdgeInsetsDirectional.only(start: 10, top: 2, bottom: 2),
            decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: kHighlight, width: lead ? 3 : 2))),
            // A slot's name in its own colour, as in the logs and in the lines below it (ID-1316).
            child: SlotText(
                text,
                style: lead
                    ? const TextStyle(color: kText, fontSize: 13, height: 1.45)
                    : const TextStyle(color: kHighlight, fontSize: 12, height: 1.45)),
          ),
        DnsStamp(:final text) => _t(text, _note),
        DnsFile() => _file(b),
        DnsCheck() => _check(b),
        DnsFlow(:final lines) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: RouterText(_line(l))),
            ],
          ),
        DnsKey(:final rows, :final note) => _key(rows, note),
      };

  /// The key: the real tags, each with who can read the names under it, in a box like the lookup lines (ID-786).
  Widget _key(List<(DnsTag, String)> rows, String note) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(color: kField, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (tag, who) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              // Tops aligned, so a tag sits level with the first line of what it means however far that wraps, and every tag starts at the same
              // left edge and the same distance from its row's top.
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 176, child: Align(alignment: AlignmentDirectional.topStart, child: _tag(tag))),
                Expanded(
                    child: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(who, style: const TextStyle(color: kText, fontSize: 12, height: 1.4)))),
              ]),
            ),
          _t(note, _note),
        ]),
      );

  Widget _file(DnsFile f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text(leftToRight('${f.name} '), style: const TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w700))),
          if (f.written != null) Text(currentL10n.dnsWritten(f.written!), style: const TextStyle(color: kHighlight, fontSize: 12)),
        ]),
        const SizedBox(height: 4),
        _withHeadings(leftToRight(f.role), _note),
        if (f.caution != null) _t(f.caution!, const TextStyle(color: kWarn, fontSize: 12, height: 1.45)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: kConfigBg, borderRadius: BorderRadius.circular(6)),
          // Long lines scroll sideways rather than wrap: a wrapped config line reads as two settings.
          child: RouterText(SingleChildScrollView(scrollDirection: Axis.horizontal, child: _withHeadings(f.content, _data))),
        ),
      ]);

  static SlotBadge _pill(DnsCheckState s) => switch (s) {
        DnsCheckState.ok => SlotBadge(label: currentL10n.dnsOk, text: kHighlight, border: kHighlight, bg: kTagTunnelBg),
        DnsCheckState.failed => SlotBadge(label: currentL10n.dnsFailedBadge, text: kError, border: kError, bg: kTagFailedBg),
        DnsCheckState.notUsed => SlotBadge(label: currentL10n.dnsNotUsed, text: kMuted, border: kMuted, bg: kTagNeutralBg),
      };

  Widget _check(DnsCheck c) => Container(
        padding: const EdgeInsets.all(12),
        decoration:
            BoxDecoration(color: kField, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (c.tunnelsAskTheirs && c.resolvers.isEmpty)
            _t(currentL10n.dnsLiveCheckNoneRead, const TextStyle(color: kHighlight, fontSize: 12, height: 1.5))
          else
            Text.rich(TextSpan(style: const TextStyle(color: kHighlight, fontSize: 12, height: 1.5), children: [
              TextSpan(text: currentL10n.dnsLiveCheck),
              const TextSpan(text: 'example.com', style: TextStyle(color: kText)),
              TextSpan(text: currentL10n.dnsThroughResolvers),
              if (c.resolvers.isNotEmpty) TextSpan(text: leftToRight(c.resolvers), style: const TextStyle(color: kText)),
              if (c.resolvers.isNotEmpty && !c.tunnelsAskTheirs) const TextSpan(text: ', '),
              TextSpan(text: c.tunnelsAskTheirs ? currentL10n.dnsTunnelsAskTheirs : currentL10n.dnsAsDevices),
            ])),
          for (final r in c.rows) ...[
            const SizedBox(height: 8),
            _checkRow(r),
          ],
          if (c.advice != null) ...[
            const SizedBox(height: 8),
            _t(c.advice!, const TextStyle(color: kWarn, fontSize: 12, height: 1.5)),
          ],
        ]),
      );

  // The tag beside its label, level with it, and never wrapped under it: a long label wraps itself (ID-803).
  Widget _checkRow(DnsCheckRow r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Flexible(child: Text(r.who, style: const TextStyle(color: kText, fontSize: 12))),
          const SizedBox(width: 8),
          _pill(r.state),
        ]),
        const SizedBox(height: 2),
        // One text per row: the addresses, why it failed, and the running line, each on its own
        // line when copied.
        Text.rich(TextSpan(style: const TextStyle(color: kText, fontSize: 12, height: 1.5), children: [
          if (r.addresses.isNotEmpty) TextSpan(text: '${leftToRight(r.addresses.join('\n'))}\n'),
          if (r.detail.isNotEmpty) TextSpan(text: '${leftToRight(r.detail)}\n'),
          if (r.running != null || r.ms != null)
            TextSpan(
              text: [
                if (r.running != null) r.running! ? currentL10n.dnsRunning : currentL10n.dnsNotRunning,
                if (r.ms != null) '${r.ms} ms',
              ].join(' · '),
              style: TextStyle(color: r.running == false ? kError : kHighlight, fontSize: 12),
            ),
        ])),
      ]);

  // A tunnel tag naming a slot takes that slot's colour, as everywhere else (ID-515).
  static SlotBadge _slotTag(String label, Color colour) =>
      SlotBadge(label: label, text: colour, border: colour, bg: kTagNeutralBg);

  static SlotBadge _tag(DnsTag t) => switch (t.kind) {
        DnsTagKind.tunnel when slotOf(t.label) != null => _slotTag(t.label, slotColour(slotOf(t.label)!)!),
        DnsTagKind.tunnel || DnsTagKind.encrypted =>
          SlotBadge(label: t.label, text: kHighlight, border: kHighlight, bg: kTagTunnelBg),
        DnsTagKind.internet => SlotBadge(label: t.label, text: kTagInternet, border: kTagInternet, bg: kTagInternetBg),
        DnsTagKind.plain => SlotBadge(label: t.label, text: kWarn, border: kWarn, bg: kTagPlainBg),
        DnsTagKind.neutral => SlotBadge(label: t.label, text: kMuted, border: kMuted, bg: kTagNeutralBg),
      };

  Widget _line(DnsFlowLine l) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration:
            BoxDecoration(color: kField, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(6)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(style: const TextStyle(color: kText, fontSize: 12, height: 1.5), children: [
                // A slot named in the line takes its own colour, as everywhere else (ID-515).
                TextSpan(style: const TextStyle(fontWeight: FontWeight.w600), children: slotSpans(l.head, const TextStyle())),
                ...slotSpans(l.rest, const TextStyle()),
              ])),
              // The note names slots too ("used by wgc1:pia-nz and wgc5:..."), and they take their colours (ID-561).
              if (l.note.isNotEmpty) Text.rich(TextSpan(style: _note, children: slotSpans(l.note, const TextStyle()))),
            ]),
          ),
          _space,
          // The tags copy as "Internet, encrypted (DoT)" and the line ends there.
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            _tag(l.where),
            if (l.encryption != null) ...[
              const Text(', ', style: TextStyle(fontSize: 3, height: 1)),
              _tag(l.encryption!),
            ],
          ]),
        ]),
      );
}
