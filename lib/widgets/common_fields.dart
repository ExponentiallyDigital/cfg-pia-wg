// widgets/common_fields.dart - Reusable input fields, buttons, badges and the log panel.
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
// These widgets are lifted from main.dart / router_push.dart so the new screens reuse a single
// set of consistently-styled controls (spec §3: "be consistent across all UI elements").

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show SelectedContent;

import '../app_colors.dart';
import '../l10n.dart';
import '../dns_wording.dart' show DnsWording;
import '../firmware.dart' show routerFirmware;
import '../router_slot_service.dart' show dnsMatchesWatchdogNote, dnsSharedWithRouter, dnsSharedWithWatchdogs;
import '../session_controller.dart';
import 'slot_text.dart';

const _kMono = TextStyle(color: kText, fontFamily: 'monospace');

/// A form in a dialog: the card the router login, a slot's parameters and the slot dialog share, its [children] in a
/// column that scrolls. A Dialog with its own scroll view, not an AlertDialog: an AlertDialog puts its content in a
/// Flexible, and inside the app chrome (where the Scaffold has already taken the keyboard's height off the body) that
/// Flexible collapses to zero and the fields spill out of the card. One copy, where each had its own (ID-859).
class FormCard extends StatelessWidget {
  const FormCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: kSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        // Width only. The height must come from the incoming constraints - inside the app chrome
        // the Scaffold has already taken the keyboard off the body, so any cap computed from the
        // screen height is too large and the card spills down behind the keyboard. Unbounded here
        // lets SingleChildScrollView shrink-wrap to the space it is given and scroll past that.
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ),
    );
  }
}

/// PIA region id field plus a "browse regions" icon button (from main.dart `_buildRegionRow`).
class RegionRow extends StatelessWidget {
  final TextEditingController controller;
  final bool loading;
  final VoidCallback onBrowse;
  const RegionRow({super.key, required this.controller, required this.loading, required this.onBrowse});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextFormField(
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            enableSuggestions: false,
            controller: controller,
            style: _kMono,
            decoration: InputDecoration(
              label: FittedLabel(context.l10n.fieldRegionId),
              hintText: context.l10n.fieldRegionHint,
              hintMaxLines: 2, // beside the button there is little room on a narrow phone (ID-1232)
              prefixIcon: const Icon(Icons.language, color: kMuted, size: 18),
            ),
          ),
        ),
        const SizedBox(width: 10),
        IconActionButton(icon: Icons.list_alt, loading: loading, tooltip: context.l10n.fieldBrowseRegions, onTap: onBrowse),
      ],
    );
  }
}

/// PIA username field (from main.dart `_buildUsernameField`).
class PiaUsernameField extends StatelessWidget {
  final TextEditingController controller;
  const PiaUsernameField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    style: _kMono,
    decoration: InputDecoration(
      label: FittedLabel(context.l10n.fieldPiaUsername),
      hintText: context.l10n.fieldPiaUsernameHint,
      hintMaxLines: 2,
      prefixIcon: const Icon(Icons.person_outline, color: kMuted, size: 18),
    ),
    autofillHints: const [AutofillHints.username],
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
  );
}

/// Under the DNS field wherever the servers become a stock slot's. Measured 2026-09-13: the firmware
/// redirects a device assigned to the VPN to the FIRST server (`VPN_FUSION` DNAT) and never tries the
/// second, so a first server that stops answering through that tunnel leaves the device reaching IP
/// addresses but not names.
String get kDnsFirstServerNote => currentL10n.dnsFirstServerNote;

const String _kDnsExamples = 'Quad9: 9.9.9.9, 149.112.112.112 | Cloudflare: 1.1.1.1, 1.0.0.1';

/// DNS servers field (from main.dart `_buildDnsField`).
/// Said when a slot's DNS address is one the router uses for its OWN encrypted lookups (ID-005).
///
/// Information, not a warning: sharing the address is a reasonable thing to do deliberately, and
/// the app never changes either setting. What it costs is stated plainly, because the failure is
/// invisible from the app - a tunnel that looks connected and answers nothing takes name resolution
/// away from every device that has not been pinned to a slot.
///
/// Worded for the firmware (ID-640): on stock, devices that aren't pinned use the router's resolver; on Merlin
/// they do only while the default connection is the internet (`DnsWording`).
String dnsMatchesRouterNote() => DnsWording(routerFirmware).overlapNote;

class DnsField extends StatelessWidget {
  final TextEditingController controller;

  /// Adds [kDnsFirstServerNote] under the examples. Only where the servers become a stock slot's:
  /// STANDALONE's `.conf` goes to another client, which uses both servers.
  final bool firstServerNote;

  /// The router's own encrypted-DNS servers, from `RouterSlots.routerDotServers` (ID-005). Empty
  /// off stock, with DNS Privacy off, or wherever the caller has no router to ask - STANDALONE's
  /// config goes to another client entirely, so none of this applies there.
  final Set<String> routerDotServers;

  /// Each slot's watchdog's encrypted-DNS addresses, from `RouterSlots.watchdogDohServers`
  /// (ID-609): an address here that one of them uses gets a note of its own.
  final Map<int, Set<String>> watchdogDohServers;

  const DnsField({
    super.key,
    required this.controller,
    this.firstServerNote = false,
    this.routerDotServers = const {},
    this.watchdogDohServers = const {},
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    // Rebuilt as the field is typed into, so the note appears on the address that caused it
    // rather than after a save.
    valueListenable: controller,
    builder: (context, value, _) =>
        _field(dnsSharedWithRouter(value.text, routerDotServers), dnsSharedWithWatchdogs(value.text, watchdogDohServers)),
  );

  Widget _field(Set<String> shared, Map<String, List<int>> watchdogs) => TextFormField(
    enableIMEPersonalizedLearning: false,
    autocorrect: false,
    enableSuggestions: false,
    controller: controller,
    textDirection: TextDirection.ltr,
    style: const TextStyle(color: kText, fontFamily: 'monospace', fontSize: 13),
    decoration: InputDecoration(
      labelText: currentL10n.fieldDnsServers,
      hintText: kDefaultDns,
      hintMaxLines: 2,
      prefixIcon: const Icon(Icons.dns_outlined, color: kMuted, size: 18),
      helperText: firstServerNote || shared.isNotEmpty || watchdogs.isNotEmpty ? null : _kDnsExamples,
      helperStyle: const TextStyle(color: kHighlight, fontSize: 11),
      helperMaxLines: 6,
      // The notes in grey under the teal examples, so they read as a suggestion and then a
      // caution. The overlap notes are amber: the first can cost the whole house its DNS, the
      // second a watchdog its way to rebuild a tunnel.
      helper: firstServerNote || shared.isNotEmpty || watchdogs.isNotEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(_kDnsExamples, style: TextStyle(color: kHighlight, fontSize: 11)),
                if (firstServerNote) ...[
                  const SizedBox(height: 2),
                  Text(
                    kDnsFirstServerNote,
                    key: const Key('dns_first_server_note'),
                    style: const TextStyle(color: kMuted, fontSize: 11),
                  ),
                ],
                if (shared.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${shared.reduce(currentL10n.listAnd)}: ${dnsMatchesRouterNote()}',
                    key: const Key('dns_matches_router_note'),
                    style: const TextStyle(color: kWarn, fontSize: 11),
                  ),
                ],
                if (watchdogs.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    [for (final e in watchdogs.entries) dnsMatchesWatchdogNote(e.key, e.value)].join('\n'),
                    key: const Key('dns_matches_watchdog_note'),
                    style: const TextStyle(color: kWarn, fontSize: 11),
                  ),
                ],
              ],
            )
          : null,
    ),
  );
}

/// Generic obscured (password-style) field with a show/hide toggle. State for [visible]
/// lives in the parent — matches the obscure pattern used everywhere in the app.
class ObscuredField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData prefixIcon;
  final bool visible;
  final VoidCallback onToggle;

  /// Passed through to the platform so a password manager can offer to fill this field. Empty
  /// means "no autofill" - on Android that is what an absent hint list already means.
  final List<String> autofillHints;
  //  final bool enableInteractiveSelection; // disable copy if password field is revealed
  const ObscuredField({
    super.key,
    required this.controller,
    required this.label,
    required this.prefixIcon,
    required this.visible,
    required this.onToggle,
    this.autofillHints = const <String>[],
    //    this.enableInteractiveSelection = true, // disable copy if password field is revealed
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    obscureText: !visible,
    autofillHints: autofillHints,
    style: _kMono,
    //        enableInteractiveSelection: enableInteractiveSelection, // disable copy if password field is revealed
    decoration: InputDecoration(
      label: FittedLabel(label),
      prefixIcon: Icon(prefixIcon, color: kMuted, size: 18),
      suffixIcon: GestureDetector(
        onTap: onToggle,
        child: Icon(visible ? Icons.visibility_off : Icons.visibility, color: kMuted, size: 18),
      ),
    ),
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
  );
}

/// PIA password field (from main.dart `_buildPasswordField`).
class PiaPasswordField extends StatelessWidget {
  final TextEditingController controller;
  final bool visible;
  final VoidCallback onToggle;
  const PiaPasswordField({super.key, required this.controller, required this.visible, required this.onToggle});

  @override
  Widget build(BuildContext context) => ObscuredField(
    controller: controller,
    label: context.l10n.fieldPiaPassword,
    prefixIcon: Icons.lock_outline,
    visible: visible,
    autofillHints: const [AutofillHints.password],
    //        enableInteractiveSelection: false, // disable copy if password field is revealed
    onToggle: onToggle,
  );
}

/// Router IP field (from router_push.dart step 0).
class RouterIpField extends StatelessWidget {
  final TextEditingController controller;
  const RouterIpField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => TextFormField(
    enableIMEPersonalizedLearning: false,
    autocorrect: false,
    enableSuggestions: false,
    controller: controller,
    textDirection: TextDirection.ltr,
    style: _kMono,
    decoration: InputDecoration(
      labelText: context.l10n.fieldRouterIp,
      // The SSH daemon does not have to be on 22, and the router's own WebUI encourages moving
      // it. Accepting host:port here keeps that on one line rather than adding a field that is
      // blank for almost everyone.
      hintText: context.l10n.fieldRouterIpHint,
      prefixIcon: const Icon(Icons.router, color: kMuted, size: 18),
    ),
  );
}

/// SSH username field (from router_push.dart step 0).
class SshUsernameField extends StatelessWidget {
  final TextEditingController controller;
  const SshUsernameField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => TextFormField(
    enableIMEPersonalizedLearning: false,
    autocorrect: false,
    enableSuggestions: false,
    controller: controller,
    style: _kMono,
    decoration: InputDecoration(
      labelText: context.l10n.fieldSshUsername,
      prefixIcon: const Icon(Icons.person, color: kMuted, size: 18),
    ),
    autofillHints: const [AutofillHints.username],
  );
}

/// SSH password field (obscured, from router_push.dart step 0).
class SshPasswordField extends StatelessWidget {
  final TextEditingController controller;
  final bool visible;
  final VoidCallback onToggle;
  const SshPasswordField({super.key, required this.controller, required this.visible, required this.onToggle});

  @override
  Widget build(BuildContext context) => ObscuredField(
    controller: controller,
    label: context.l10n.fieldSshPassword,
    prefixIcon: Icons.lock,
    visible: visible,
    autofillHints: const [AutofillHints.password],
    //        enableInteractiveSelection: false, // disable copy if password field is revealed
    onToggle: onToggle,
  );
}

/// Small red destructive pill button (from main.dart `_ClearButton`).
class ClearButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const ClearButton({super.key, required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF2A1515),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: kError.withAlpha(128)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 12, color: kError),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(color: kError, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: spacedLetters(1.2)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Square 48×48 icon button with a loading spinner (from main.dart `_IconButton`).
class IconActionButton extends StatelessWidget {
  final IconData icon;
  final bool loading;
  final String tooltip;
  final VoidCallback onTap;
  const IconActionButton({super.key, required this.icon, required this.loading, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: loading ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: kField,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kBorder),
        ),
        child: loading
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: CircularProgressIndicator(strokeWidth: 2, color: kHighlight),
              )
            : Icon(icon, color: kHighlight, size: 20),
      ),
    ),
  );
}

/// Slot status pill (from router_push.dart `_badge`).
class SlotBadge extends StatelessWidget {
  final String label;
  final Color text, border, bg;
  const SlotBadge({super.key, required this.label, required this.text, required this.border, required this.bg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border, width: 0.5),
        borderRadius: BorderRadius.circular(4),
      ),
      // As wide as its longest line: a label that wraps, as DNS PATHS' "plain, inside the tunnel" does in its 176-wide column on
      // a phone, otherwise took the whole width it was given, and its box ran on past the words (ID-802).
      child: Text(
        label,
        textWidthBasis: TextWidthBasis.longestLine,
        style: TextStyle(color: text, fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.w600, letterSpacing: spacedLetters(0.5)),
      ),
    );
  }
}

/// Renders the in-memory application log (from main.dart `_LogPanel`).
///
/// The log is laid out in blocks of [LogPanel.blockSize] lines, each ONE `Text.rich`, and a block whose lines
/// have not changed is reused as it is (ID-004). Laying out the whole log as a single paragraph made every new
/// line cost the length of the log: measured with `tool/log_cap_probe.dart` on an emulator, one paragraph missed
/// a 16 ms frame at about 20,000 characters, blocks of 100 lines not until about 200,000.
///
/// Within a block the entries share one span tree, so a selection carries their line breaks: `SelectionArea`
/// joins the text of separate widgets with no separator, which is why this was never a widget per entry. The
/// blocks ARE separate widgets, so [LineJoiningSelectionDelegate] puts the line break back between them. The per-entry
/// icons are `WidgetSpan`s: a placeholder splits the paragraph into selectable fragments but contributes no
/// character of its own, so the copy stays clean.
class LogPanel extends StatefulWidget {
  final List<LogEntry> entries;
  const LogPanel({super.key, required this.entries});

  /// Lines per block: small enough that a new line is cheap, large enough that the blocks stay few.
  static const int blockSize = 100;

  @override
  State<LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<LogPanel> {
  static const TextStyle _style = TextStyle(fontSize: 11, fontFamily: 'monospace', height: 1.7);

  final _selection = LineJoiningSelectionDelegate();

  /// Block index to the first and last entry it was built from, and the widget. Entries are only ever appended
  /// or dropped from the front, so a block whose first and last entry are unchanged is unchanged.
  final Map<int, (LogEntry, LogEntry, Widget)> _blocks = {};

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  static Color _colour(LogEntry e) {
    if (e.isSuccess) return Colors.white;
    if (e.isError) return kError;
    if (e.isWarning) return kWarn;
    return kHighlight;
  }

  static IconData _icon(LogEntry e) {
    if (e.isSuccess) return Icons.check_circle_outline;
    if (e.isError) return Icons.error_outline;
    if (e.isWarning) return Icons.warning_amber_outlined;
    return Icons.info_outline;
  }

  static Widget _block(List<LogEntry> entries) {
    final spans = <InlineSpan>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final colour = _colour(e);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Icon(_icon(e), size: 12, color: colour),
          ),
        ),
      );
      // A slot named in the line takes its own colour; the rest keeps the line's (ID-515).
      // The colour only: a part that named the font again would lose the theme's fallback (ID-1158).
      spans.addAll(slotSpans(leftToRight(e.message), TextStyle(color: colour)));
      if (i < entries.length - 1) spans.add(const TextSpan(text: '\n'));
    }
    return Text.rich(TextSpan(children: spans), style: _style);
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) {
      _blocks.clear();
      return SelectionArea(
        child: Text(
          context.l10n.logReady,
          style: const TextStyle(color: kHighlight, fontSize: 11, fontFamily: 'monospace'),
        ),
      );
    }
    final blocks = <Widget>[];
    for (var k = 0; k * LogPanel.blockSize < entries.length; k++) {
      final start = k * LogPanel.blockSize;
      final end = start + LogPanel.blockSize < entries.length ? start + LogPanel.blockSize : entries.length;
      final cached = _blocks[k];
      if (cached != null && identical(cached.$1, entries[start]) && identical(cached.$2, entries[end - 1])) {
        blocks.add(cached.$3);
        continue;
      }
      final block = _block(entries.sublist(start, end));
      _blocks[k] = (entries[start], entries[end - 1], block);
      blocks.add(block);
    }
    _blocks.removeWhere((k, _) => k >= blocks.length);
    return SelectionArea(
      child: SelectionContainer(
        delegate: _selection,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks),
      ),
    );
  }
}

/// Copies a selection by where its pieces sit on the screen (ID-800): a piece that starts below the bottom of the line so far
/// begins a new line; one beside it stays on that line, with a space unless one side already has one. The DNS reports used to
/// end every text with a line break so a selection copied as lines, and that break was a whole blank line at the paragraph's
/// height, not one pixel: measured 2026-12-03, a 17-high line was 34 with it. That blank line was the gap under every
/// heading and the extra space at the foot of every card.
class VisualLineSelectionDelegate extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final out = StringBuffer();
    double? lineBottom;
    var last = '';
    for (final selectable in selectables) {
      final text = selectable.getSelectedContent()?.plainText ?? '';
      if (text.isEmpty) continue;
      final rect = MatrixUtils.transformRect(selectable.getTransformTo(null), Offset.zero & selectable.size);
      if (lineBottom == null) {
        lineBottom = rect.bottom;
      } else if (rect.top >= lineBottom - 0.5) {
        out.write('\n');
        lineBottom = rect.bottom;
      } else {
        if (!_endsInSpace(last) && !_startsWithSpace(text)) out.write(' ');
        if (rect.bottom > lineBottom) lineBottom = rect.bottom;
      }
      out.write(text);
      last = text;
    }
    return out.isEmpty ? null : SelectedContent(plainText: withoutDirectionMarks(out.toString()));
  }

  static bool _endsInSpace(String s) => s.isNotEmpty && s.trimRight().length != s.length;

  /// Space, or closing punctuation, which takes no space before it: the tags' separating ", " is a piece of its own.
  static bool _startsWithSpace(String s) => s.isNotEmpty && (s.trimLeft().length != s.length || ',.;:!?)]'.contains(s[0]));
}

/// Copies a selection that spans several widgets with a line break between them, as one paragraph would: `SelectionArea` on its
/// own joins the text of separate widgets with nothing between. The log's blocks use it, and NETWORK's lines (ID-805), each of
/// which is one `Text.rich`, label and value together, so a line break between widgets is a line break between lines.
class LineJoiningSelectionDelegate extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final parts = [
      for (final selectable in selectables)
        if (selectable.getSelectedContent() case final SelectedContent content) content.plainText,
    ];
    return parts.isEmpty ? null : SelectedContent(plainText: withoutDirectionMarks(parts.join('\n')));
  }
}

/// A field's label, which shrinks where it would be cut: on a narrow phone, in a language with long words (ID-1232).
class FittedLabel extends StatelessWidget {
  const FittedLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(text));
}

/// Text that comes from the router, such as a config file or the path a lookup takes: left to right in every language, so its
/// order and its arrows read as they do on the router (ID-1050).
class RouterText extends StatelessWidget {
  const RouterText(this.child, {super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.ltr, child: child);
}
