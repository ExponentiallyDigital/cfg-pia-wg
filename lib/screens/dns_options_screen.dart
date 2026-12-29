// screens/dns_options_screen.dart - DNS SETTINGS (ID-594).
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
// Reads the router's DNS settings and shows them as cards: where the router's own lookups go, DNS Director when it is
// on, the resolver, the protections, the encryption, IPv6 when it is on, and who carries the router's lookups. Looking
// is free. SAVE, choosing the ISP's DNS and the restore link write to the router and are paywalled. A save is backed
// up first, applied the way the router's own DNS page applies it, and tested with a lookup; if the lookup fails the
// previous settings are put back. A setting the router does not have is not shown.

import '../l10n.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../dns_options.dart';
import '../fail_closed_guard.dart';
import '../firmware.dart';
import '../plain_error.dart';
import '../session_controller.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_button.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/common_fields.dart';
import '../widgets/paywall.dart';
import '../help_anchors.dart';
import '../widgets/help_button.dart';
import '../widgets/slot_text.dart' show SlotText;
import 'router_dns_screen.dart' show DnsReportScreen;

/// The end of the amber note about a tunnel that lists the router's DNS addresses: both firmwares have the card that chooses who carries
/// the router's lookups below it (ID-753; stock had none, and the note named WATCHDOG and MANAGE, ID-763).
String get kSharedDnsAdvice => currentL10n.dnsChooseCarrier;

/// What the DNS-over-TLS switch says on stock (ID-786): the router's own programs ask the DNS Server setting directly, as plain DNS, and stubby, which
/// does DNS-over-TLS, is for the lookups devices send to the router (ID-774, measured 2026-11-29).
String get kStockEncryptionHelp => currentL10n.dnsPlainOnRouter;

class DnsOptionsScreen extends StatefulWidget {
  const DnsOptionsScreen({super.key, required this.client, this.onLoaded});

  final SSHClient client;

  /// Called after the first read that reached the router.
  final VoidCallback? onLoaded;

  @override
  State<DnsOptionsScreen> createState() => _DnsOptionsScreenState();
}

class _DnsOptionsScreenState extends State<DnsOptionsScreen> {
  DnsSettings? _s;
  DnsEdit? _e;
  String? _error;
  bool _saving = false;

  final _primary = TextEditingController();
  final _secondary = TextEditingController();
  final _hostname = TextEditingController();
  final _port = TextEditingController();
  final _spki = TextEditingController();
  final _v6 = [TextEditingController(), TextEditingController(), TextEditingController()];

  /// True when the TLS hostname is one the user types and not one of the list.
  bool _typedHost = false;

  /// The name DNS PATHS in the lead sentence, which opens that screen (ID-786).
  late final TapGestureRecognizer _pathsLink = TapGestureRecognizer()..onTap = _openPaths;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    for (final c in [_primary, _secondary, _hostname, _port, _spki, ..._v6]) {
      c.dispose();
    }
    _pathsLink.dispose();
    super.dispose();
  }

  /// The text of a drop-down or a segmented button at [size]: the ambient style, which is the theme's monospace, because a bare
  /// TextStyle has no family and these widgets use theirs in place of the theme's (a drop-down drew in the platform's
  /// proportional face, found 2026-11-29).
  TextStyle _text(double size, {Color colour = kText}) => DefaultTextStyle.of(context).style.copyWith(color: colour, fontSize: size);

  Future<String> _run(String command) async => String.fromCharCodes(await widget.client.run(command)).trim();

  /// Saves [changes] on the router, and on stock first puts the guard and its boot hook in place when a tunnel or the internet
  /// connection is chosen to carry the router's lookups, since the guard keeps those rules (ID-753).
  Future<String> _applyChanges(SessionController c, Map<String, String> changes, DnsSettings s, DnsEdit e) async {
    final carrier = e.carrierChanged(s) ? e.effectiveCarrier : null;
    if (isStockFirmware && carrier != null && carrier.isNotEmpty) {
      await FailClosedGuard(
        read: (cmd) async {
          try {
            return await _run(cmd);
          } catch (_) {
            return '';
          }
        },
        run: _run,
        onLog: (m, {bool isError = false, bool isSuccess = false, bool isWarning = false}) => c.logEntry(m, isWarning: isWarning),
      ).ensure(quiet: true, carrier: true);
    }
    return _run(dnsApplyCommand(changes, s.unit, time: r"$(date '+%Y-%m-%d %H:%M')", carrier: carrier, stock: isStockFirmware));
  }

  Future<void> _load() async {
    try {
      final s = parseDnsSettings(await _run(dnsOptionsReadCommand(stock: isStockFirmware)), stock: isStockFirmware);
      if (!mounted) return;
      widget.onLoaded?.call();
      _adopt(s);
    } catch (e) {
      if (mounted) setState(() => _error = plainError(e));
    }
  }

  void _adopt(DnsSettings s) {
    final e = DnsEdit.from(s);
    setState(() {
      _s = s;
      _e = e;
      _error = null;
      _typedHost = e.hostname.isNotEmpty && !knownDnsHostnames().contains(e.hostname);
      _syncControllers();
    });
  }

  void _syncControllers() {
    final e = _e!;
    _primary.text = e.primary;
    _secondary.text = e.secondary;
    _hostname.text = e.hostname;
    _port.text = e.port;
    _spki.text = e.spki;
    _v6[0].text = e.ipv6Dns1;
    _v6[1].text = e.ipv6Dns2;
    _v6[2].text = e.ipv6Dns3;
  }

  /// The edit with what is typed in the fields taken in.
  DnsEdit get _edit {
    final e = _e!;
    e
      ..primary = _primary.text
      ..secondary = _secondary.text
      ..port = _port.text
      ..spki = _spki.text
      ..ipv6Dns1 = _v6[0].text
      ..ipv6Dns2 = _v6[1].text
      ..ipv6Dns3 = _v6[2].text;
    if (_typedHost) e.hostname = _hostname.text;
    return e;
  }

  Map<String, String> get _changes => _edit.changesFrom(_s!);

  bool get _dirty => _changes.isNotEmpty || _edit.carrierChanged(_s!);

  bool get _canSave => !_saving && _dirty && _edit.problem == null;

  // ── the cards ───────────────────────────────────────────────────────────────────────────────

  Widget _card(String title, List<Widget> children, {Key? key}) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(color: kSurface, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: TextStyle(color: kHighlight, fontSize: 12, letterSpacing: spacedLetters(1.5), fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          ...children,
        ]),
      );

  Widget _note(String text, {Color colour = kMuted}) =>
      Padding(padding: const EdgeInsets.only(top: 6), child: Text(leftToRight(text), style: TextStyle(color: colour, fontSize: 12, height: 1.4)));

  Widget _switchRow(String keyValue, String title, String help, bool value, ValueChanged<bool> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: kText, fontSize: 13)),
              if (help.isNotEmpty) Text(help, style: const TextStyle(color: kMuted, fontSize: 12, height: 1.4)),
            ]),
          ),
          Switch(key: Key(keyValue), value: value, activeThumbColor: kOnPrimary, activeTrackColor: kHighlight, onChanged: _saving ? null : onChanged),
        ]),
      );

  /// The lead sentence, in the style of DNS PATHS's: white at 13 with the teal rule, and a link to that screen (ID-786).
  Widget _lead() => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsetsDirectional.only(start: 10, top: 2, bottom: 2),
        decoration: const BoxDecoration(border: BorderDirectional(start: BorderSide(color: kHighlight, width: 3))),
        child: Text.rich(
          key: const Key('dns_lead'),
          TextSpan(style: const TextStyle(color: kText, fontSize: 13, height: 1.45), children: [
            TextSpan(text: currentL10n.dnsSeeWhere),
            TextSpan(text: currentL10n.dnsPathsName, recognizer: _pathsLink, style: const TextStyle(color: kHighlight, decoration: TextDecoration.underline)),
            const TextSpan(text: '.'),
          ]),
        ),
      );

  /// Opens DNS PATHS on the router connection this screen has; back comes here again, with what was typed still in the fields.
  Future<void> _openPaths() => Navigator.of(context).push<void>(MaterialPageRoute(
        settings: RouteSettings(name: AppDestination.dns.routeName),
        builder: (_) => DnsReportScreen.routing(client: widget.client, onLoaded: widget.onLoaded),
      ));

  /// A value the app read from the router, in a box (ID-786).
  Widget _valueBox(String text, {Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: kConfigBg, border: Border.all(color: kHighlight), borderRadius: BorderRadius.circular(4)),
        child: Text(leftToRight(text), style: const TextStyle(color: kHighlight, fontSize: 12, height: 1.5)),
      );

  /// The chosen resolver's hostname with its addresses in parentheses, boxed; nothing for your internet provider's DNS (ID-786, ID-789).
  Widget _hostLine(DnsSettings s, DnsEdit e) {
    final text = e.resolver == kDnsIsp ? '' : resolversText(e.servers, dotHostnames: {for (final d in s.dotServers) d.address: d.hostname});
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: AlignmentDirectional.centerStart, child: _valueBox(text, key: const Key('dns_resolver_host'))));
  }

  Widget _directorCard(DnsSettings s) => _card(currentL10n.dnsDirectorOn, [
        Text(currentL10n.dnsDirectorMode(s.dnsDirectorMode), style: const TextStyle(color: kText, fontSize: 13)),
        if (s.rules > 0) _note(currentL10n.dnsDirectorRules(s.rules), colour: kText),
        _note(currentL10n.dnsDirectorOverrides, colour: kWarn),
      ], key: const Key('dns_card_director'));

  Widget _resolverCard(DnsSettings s, DnsEdit e) {
    final preset = kDnsPresets.where((p) => p.label == e.resolver).firstOrNull;
    final editable = e.resolver == kDnsOther || (e.resolver == kDnsCustom && e.keepList == null);
    final sharing = slotsSharing(s, e.servers);
    return _card(currentL10n.dnsResolver, [
      _PickerBox(key: const Key('dns_resolver_box'), child: DropdownButton<String>(
        key: const Key('dns_resolver'),
        isExpanded: true,
        style: _text(13),
        dropdownColor: kSurface,
        value: e.resolver.isEmpty ? null : e.resolver,
        itemHeight: null, // as tall as its text, which takes a third line on a narrow phone (ID-1255)
        hint: Text(currentL10n.dnsChooseResolver),
        items: _resolverItems(s, e),
        onChanged: _saving
            ? null
            : (v) {
                if (v == null) return;
                setState(() {
                  _edit.choose(v);
                  _typedHost = false;
                  _syncControllers();
                });
              },
      )),
      if (e.resolver == kDnsIsp) _ispNote(),
      if (preset != null) _note(dnsPresetText(preset.blurb)),
      _hostLine(s, e),
      if (e.resolver == kDnsCustom) _note(e.keepList != null ? currentL10n.dnsCustomKept : currentL10n.dnsCustomChange),
      if (e.resolver == kDnsOther) _note(currentL10n.dnsTypeAddresses),
      if (e.resolver != kDnsIsp) ...[
        const SizedBox(height: 10),
        _field('dns_primary', currentL10n.dnsPrimary, _primary, enabled: editable),
        const SizedBox(height: 8),
        _field('dns_secondary', currentL10n.dnsSecondary, _secondary, enabled: editable),
      ],
      for (final n in sharing)
        _note(
            currentL10n.dnsSlotListsToo(_slotName(s, n), e.servers.firstWhere(s.slotDns(n).contains), kSharedDnsAdvice),
            colour: kWarn),
    ], key: const Key('dns_card_resolver'));
  }

  String _slotName(DnsSettings s, int n) => slotName(s, n);

  /// True when saving your ISP's DNS also releases a tunnel that carries the router's lookups (Merlin, ID-768).
  bool get _releasesCarrier => _s?.carrierChoice.isNotEmpty ?? false;

  /// The end of the ISP confirmation and its note: the tunnel released (Merlin, ID-768), and what stock does with devices' lookups (ID-774).
  String get _ispExtra => '${_releasesCarrier ? ' $_kReleaseNote' : ''}${isStockFirmware ? ' $kStockIspTunnelNote' : ''}';

  static String get _kReleaseNote => currentL10n.dnsReleaseNote;

  /// The note under the resolver when your ISP's DNS is chosen, kept out of [_resolverCard], which is at the complexity limit.
  Widget _ispNote() => _note(
      '${currentL10n.dnsIspNote}$_ispExtra',
      colour: kWarn);


  List<DropdownMenuItem<String>> _resolverItems(DnsSettings s, DnsEdit e) {
    final items = <DropdownMenuItem<String>>[
      DropdownMenuItem(value: kDnsIsp, child: _choice(currentL10n.dnsIspChoice, colour: kWarn)),
    ];
    for (final offer in DnsOffer.values) {
      items.add(DropdownMenuItem(
        enabled: false,
        value: '#${offer.name}',
        child: Text(dnsPresetText(offer.title).toUpperCase(), style: TextStyle(color: kHighlight, fontSize: 11, letterSpacing: spacedLetters(1.2))),
      ));
      for (final p in kDnsPresets.where((p) => p.offer == offer)) {
        items.add(DropdownMenuItem(value: p.label, child: _choice(leftToRight(p.shown))));
      }
    }
    if (s.resolverId == kDnsCustom) {
      final n = s.dotServers.length;
      items.add(DropdownMenuItem(value: kDnsCustom, child: _choice(currentL10n.dnsCustomEntries(n))));
    }
    items.add(DropdownMenuItem(value: kDnsOther, child: _choice(currentL10n.dnsOtherChoice)));
    return items;
  }

  /// A resolver in the picker, kept off its neighbours when it takes more lines than the row's usual height holds.
  Widget _choice(String text, {Color? colour}) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(text, style: TextStyle(color: colour)));

  Widget _field(String keyValue, String label, TextEditingController c, {bool enabled = true}) => TextField(
        key: Key(keyValue),
        controller: c,
        textDirection: TextDirection.ltr,
        enabled: enabled && !_saving,
        onChanged: (_) => setState(() {}),
        enableIMEPersonalizedLearning: false,
        autocorrect: false,
        enableSuggestions: false,
        style: const TextStyle(color: kText, fontSize: 13),
        // The label is the placeholder: the theme gives it no size, so it drew at the platform's 16 beside 13 text (ID-779).
        decoration: InputDecoration(
          label: FittedLabel(label),
          labelStyle: const TextStyle(color: kMuted, fontSize: 13),
          hintStyle: const TextStyle(color: kHint, fontSize: 13),
          isDense: true,
        ),
      );

  Widget _protectionsCard(DnsSettings s, DnsEdit e) => _card(currentL10n.dnsProtection, [
        if (s.has('dns_fwd_local'))
          _switchRow('dns_fwd_local', currentL10n.dnsForwardLocal,
              e.forwardLocal ? currentL10n.dnsForwardOn : currentL10n.dnsForwardOff,
              e.forwardLocal, (v) => setState(() => _edit.forwardLocal = v)),
        if (s.has('dns_norebind'))
          _switchRow('dns_norebind', currentL10n.dnsRebind,
              currentL10n.dnsRebindNote,
              e.rebind, (v) => setState(() => _edit.rebind = v)),
        if (s.has('dnssec_enable'))
          _switchRow('dnssec_enable', currentL10n.dnsDnssec, currentL10n.dnsDnssecNote, e.dnssec, (v) => setState(() => _edit.dnssec = v)),
        if (s.has('dnssec_check_unsigned_x'))
          _switchRow('dnssec_unsigned', currentL10n.dnsDnssecUnsigned, currentL10n.dnsDnssecUnsignedNote,
              e.dnssecUnsigned, (v) => setState(() => _edit.dnssecUnsigned = v)),
        if (s.has('dns_priv_override')) ...[
          Row(children: [
            Expanded(child: Text(currentL10n.dnsPreventDoh, style: const TextStyle(color: kText, fontSize: 13))),
            _PickerBox(child: DropdownButton<String>(
              key: const Key('dns_auto_doh'),
              style: _text(13),
              dropdownColor: kSurface,
              value: e.autoDoh,
              items: [
                DropdownMenuItem(value: '0', child: Text(currentL10n.dnsAuto)),
                DropdownMenuItem(value: '1', child: Text(currentL10n.dnsYes)),
                DropdownMenuItem(value: '2', child: Text(currentL10n.dnsNo)),
              ],
              onChanged: _saving ? null : (v) => setState(() => _edit.autoDoh = v ?? '0'),
            )),
          ]),
          _note(currentL10n.dnsDohRecommended),
        ],
      ], key: const Key('dns_card_protections'));

  Widget _encryptionCard(DnsSettings s, DnsEdit e) {
    final warning = _edit.hostnameWarning;
    return _card(currentL10n.dnsEncryption, [
      _switchRow('dns_dot', currentL10n.dnsDot, isStockFirmware ? kStockEncryptionHelp : currentL10n.dnsDotNote, e.dotOn, (v) => setState(() => _edit.dotOn = v)),
      if (e.dotOn) ...[
        ..._profileControls(s, e),
        const SizedBox(height: 10),
        _hostnamePicker(e),
        if (_typedHost) ...[const SizedBox(height: 8), _field('dns_hostname_typed', currentL10n.dnsTlsHostname, _hostname)],
        _hostnameHelp(),
        if (warning != null) _note(warning, colour: kWarn),
        const SizedBox(height: 10),
        _field('dns_port', currentL10n.dnsPort, _port),
        const SizedBox(height: 8),
        _field('dns_spki', currentL10n.dnsSpki, _spki),
        _note(currentL10n.dnsSpkiNote),
      ],
    ], key: const Key('dns_card_encryption'));
  }

  /// Strict or Opportunistic, and what Strict means, for a router that has the setting.
  List<Widget> _profileControls(DnsSettings s, DnsEdit e) => [
        if (s.has('dnspriv_profile')) ...[
          SegmentedButton<bool>(
            key: const Key('dns_profile'),
            style: SegmentedButton.styleFrom(textStyle: _text(12)),
            segments: [ButtonSegment(value: true, label: Text(currentL10n.dnsStrict)), ButtonSegment(value: false, label: Text(currentL10n.dnsOpportunistic))],
            selected: {e.strict},
            onSelectionChanged: _saving ? null : (v) => setState(() => _edit.strict = v.first),
          ),
          _note(currentL10n.dnsStrictNote),
        ],
      ];

  /// The certificate name, from the names the app knows or one typed by hand.
  Widget _hostnamePicker(DnsEdit e) {
    final hosts = knownDnsHostnames();
    if (e.hostname.isNotEmpty && !hosts.contains(e.hostname) && !_typedHost) hosts.add(e.hostname);
    String? selected = e.hostname.isEmpty ? null : e.hostname;
    if (_typedHost) selected = kDnsOther;
    return _PickerBox(child: DropdownButton<String>(
      key: const Key('dns_hostname'),
      isExpanded: true,
      style: _text(13),
      dropdownColor: kSurface,
      value: selected,
      itemHeight: null, // as the resolver's
      hint: Text(currentL10n.dnsTlsHostname),
      items: [
        for (final h in hosts) DropdownMenuItem(value: h, child: Text(h)),
        DropdownMenuItem(value: kDnsOther, child: Text(currentL10n.dnsOtherChoice)),
      ],
      onChanged: _saving ? null : (v) => setState(() => _pickHostname(v)),
    ));
  }

  void _pickHostname(String? v) {
    if (v == kDnsOther) {
      _typedHost = true;
      _hostname.text = '';
      _edit.hostname = '';
    } else if (v != null) {
      _typedHost = false;
      _edit.hostname = v;
    }
  }

  Widget _hostnameHelp() => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text.rich(TextSpan(style: const TextStyle(color: kMuted, fontSize: 12, height: 1.4), children: [
          TextSpan(text: currentL10n.dnsCertNameHelp),
          TextSpan(text: currentL10n.dnsResolver, style: const TextStyle(color: kHighlight, fontWeight: FontWeight.w700)),
          TextSpan(text: currentL10n.dnsAbove),
        ])),
      );

  Widget _ipv6Card(DnsSettings s, DnsEdit e) => _card(currentL10n.dnsIpv6, [
        _switchRow('dns_ipv6_auto', currentL10n.dnsFromProvider, e.ipv6Auto ? currentL10n.dnsProviderOn : currentL10n.dnsProviderOff,
            e.ipv6Auto, (v) => setState(() => _edit.ipv6Auto = v)),
        if (!e.ipv6Auto) ...[
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _field('dns_ipv6_dns${i + 1}', currentL10n.dnsNumber(i + 1), _v6[i]),
          ],
          _note(currentL10n.dnsIpv6Hint),
        ],
        _note(currentL10n.dnsSavedLater),
      ], key: const Key('dns_card_ipv6'));

  Widget _carrierCard(DnsSettings s, DnsEdit e) {
    final stock = isStockFirmware;
    final slots = [for (var n = 1; n <= 5; n++) if (s.slotDesc(n).isNotEmpty) n];
    final current = e.carrier;
    Widget option(String value, String label, {String help = '', String? looked, bool inUse = false}) =>
        _carrierOption(current, value, label, help: help, looked: looked, inUse: inUse);
    final today = _carrierToday(s);
    return _card(currentL10n.dnsCarrierTitle, [
      _note(stock ? currentL10n.dnsCarrierNote : currentL10n.dnsCarrierNoteMerlin),
      for (final n in slots) option('wgc$n', _slotName(s, n), inUse: s.carrierChoice == 'wgc$n'),
      option('wan', currentL10n.dnsYourConnection, inUse: s.carrierChoice == 'wan'),
      option('', currentL10n.dnsRouterChooses,
          help: '${firmwareChoiceText(stock: stock)}${today == null ? '' : currentL10n.dnsTodayThatIs}', looked: today, inUse: s.carrierChoice.isEmpty),
      _note(kCarrierDownNote, colour: kWarn),
    ], key: const Key('dns_card_carrier'));
  }

  Widget _carrierOption(String current, String value, String label, {String help = '', String? looked, bool inUse = false}) => InkWell(
          key: Key('dns_carrier_${value.isEmpty ? 'firmware' : value}'),
          onTap: _saving ? null : () => setState(() => _edit.carrier = value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(current == value ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: current == value ? kHighlight : kHint),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, children: [
                    SlotText(label, style: const TextStyle(color: kText, fontSize: 13)), // ID-1316
                    if (inUse)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: kTagTunnelBg, borderRadius: BorderRadius.circular(4)),
                        child: Text(currentL10n.dnsInUse, style: const TextStyle(color: kHighlight, fontSize: 10, fontWeight: FontWeight.w600)),
                      ),
                  ]),
                  if (help.isNotEmpty)
                    Text.rich(TextSpan(style: const TextStyle(color: kMuted, fontSize: 12, height: 1.35), children: [
                      TextSpan(text: help),
                      if (looked != null) ...[WidgetSpan(alignment: PlaceholderAlignment.middle, child: _valueBox(looked)), const TextSpan(text: '.')],
                    ])),
                ]),
              ),
            ]),
          ),
        );

  /// What the router's own choice comes to today, to show as a looked-up value in the card, or null when it is not known.
  String? _carrierToday(DnsSettings s) {
    final c = s.carrier;
    if (c.slot != null) return _slotName(s, c.slot!);
    return c.known ? currentL10n.dnsConnection : null;
  }

  // ── saving ─────────────────────────────────────────────────────────────────────────────────

  /// Paid first: a locked user meets the paywall before anything is asked or sent.
  Future<bool> _paid() async {
    final c = SessionScope.of(context);
    if (c.isUnlocked) return true;
    return await Paywall.show(context, c, pitch: Pitch.dnsOptions) && mounted;
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppAlert(
        title: Text(title, style: const TextStyle(color: kText, fontSize: 15)),
        content: Text(body, style: const TextStyle(color: kMuted, fontSize: 13)),
        actions: dialogActions(kHelpDns, [
          AppButton(label: currentL10n.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(ctx, false)),
          AppButton(label: action, role: ButtonRole.destructive, onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _message(String title, String body) => showDialog<void>(
        context: context,
        builder: (ctx) => AppAlert(
          title: Text(title, style: const TextStyle(color: kText, fontSize: 15)),
          content: Text(body, style: const TextStyle(color: kMuted, fontSize: 13)),
          actions: dialogActions(kHelpDns, [AppButton(label: currentL10n.buttonOk, onPressed: () => Navigator.pop(ctx))]),
        ),
      );

  Future<void> _save() async {
    final c = SessionScope.of(context);
    final s = _s!, e = _edit;
    if (!await _paid() || !mounted) return;
    if (e.resolver == kDnsIsp &&
        !await _confirm(currentL10n.dnsUseIspTitle,
            [currentL10n.dnsUseIspBody, if (_releasesCarrier) currentL10n.dnsTunnelReleased, if (isStockFirmware) kStockIspTunnelNote].join('\n\n'),
            currentL10n.dnsUseIspButton)) {
      return;
    }
    setState(() => _saving = true);
    (String, String)? notice;
    try {
      final changes = e.changesFrom(s);
      final keys = changes.keys.join(', ');
      c.logEntry(e.carrierChanged(s) ? currentL10n.dnsSavingCarrier(keys) : currentL10n.dnsSaving(keys));
      final out = await _applyChanges(c, changes, s, e);
      if (lookupWorked(out)) {
        c.logEntry(currentL10n.dnsSaved, isSuccess: true);
        notice = _carrierNotice(c, out);
      } else {
        c.logEntry(currentL10n.dnsRevertingLog, isWarning: true);
        _carrierNotice(c, await _run(dnsRestoreCommand(s.unit)));
        notice = (
          currentL10n.dnsRevertedTitle,
          currentL10n.dnsRevertedBody
        );
      }
    } catch (err) {
      c.logEntry(currentL10n.dnsSaveFailedLog('$err'), isError: true);
      notice = (currentL10n.dnsSaveFailedTitle, plainError(err));
    }
    await _finish(notice);
  }

  /// Says whether the router's rules keep its lookups in the chosen tunnel, read back after the save (ID-918), and returns what to show
  /// when they don't.
  (String, String)? _carrierNotice(SessionController c, String out) {
    final held = carrierReadBack(out);
    if (held == null) return null;
    if (held.missing == 0) {
      c.logEntry(currentL10n.dnsKeptInTunnel(held.servers, held.tunnel), isSuccess: true);
      return null;
    }
    final said = currentL10n.dnsNotKept(held.missing, held.servers, held.tunnel);
    c.logEntry(currentL10n.dnsSettingsSaid(said), isError: true);
    return (currentL10n.dnsNotAllTitle, currentL10n.dnsNotAllBody(said));
  }

  /// Stops the spinner, then says what happened if it needs saying, and reads the router again.
  Future<void> _finish((String, String)? notice) async {
    if (mounted) setState(() => _saving = false);
    if (notice != null && mounted) await _message(notice.$1, notice.$2);
    await _load();
  }

  Future<void> _restore() async {
    final c = SessionScope.of(context);
    if (!await _paid() || !mounted) return;
    if (!await _confirm(currentL10n.dnsRestoreTitle,
        currentL10n.dnsRestoreBody(backupTime(_s!.backup)), currentL10n.dnsRestoreButton)) {
      return;
    }
    setState(() => _saving = true);
    (String, String)? notice;
    try {
      final out = await _run(dnsRestoreCommand(_s!.unit));
      notice = _carrierNotice(c, out);
      c.logEntry(noBackup(out) ? currentL10n.dnsNoBackup : currentL10n.dnsRestored,
          isWarning: noBackup(out));
    } catch (err) {
      c.logEntry(currentL10n.dnsRestoreFailedLog('$err'), isError: true);
      notice = (currentL10n.dnsRestoreFailedTitle, plainError(err));
    }
    await _finish(notice);
  }

  Future<void> _cancel() async {
    if (_s != null && _dirty && !await _confirm(currentL10n.dnsDiscardTitle, currentL10n.dnsDiscardBody, currentL10n.dnsDiscardButton)) return;
    if (mounted) Navigator.of(context).pop();
  }

  // ── the screen ────────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final s = _s, e = _e;
    // Full width, as DNS STATUS and DNS PATHS are, not capped at kFormMaxWidth (ID-779).
    return AppScaffold(
      // The window's own title and no other, in its button's colour, as the two reports have; everything else is the house teal.
      // It is the scaffold's header, so it stays put while the cards scroll under it (ID-787).
      header: ScreenHeading(currentL10n.dnsSettingsName, colour: kDnsOptionsColour, key: const Key('dns_options_heading')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error != null) _card(currentL10n.dnsReadFailedTitle, [Text(_error!, style: const TextStyle(color: kError))], key: const Key('dns_error')),
        if (s == null && _error == null)
          const Padding(padding: EdgeInsets.only(top: 24), child: Center(child: CircularProgressIndicator(color: kHighlight))),
        if (s != null && e != null) ..._cards(s, e),
        if (s != null && e != null) ..._actions(s),
      ]),
    );
  }

  /// The cards, in the order of the router's own page, with the two new ones at the ends.
  List<Widget> _cards(DnsSettings s, DnsEdit e) => [
        _lead(),
        if (s.dnsDirectorOn && s.has('dnsfilter_enable_x')) _directorCard(s),
        _resolverCard(s, e),
        _protectionsCard(s, e),
        if (s.has('dnspriv_enable') && e.resolver != kDnsIsp) _encryptionCard(s, e),
        if (s.ipv6On) _ipv6Card(s, e),
        if (e.resolver != kDnsIsp) _carrierCard(s, e),
      ];

  /// What is wrong with the edit, CANCEL and SAVE on one line (a spinner while it saves), and the undo link.
  List<Widget> _actions(DnsSettings s) {
    final problem = _edit.problem;
    return [
      if (problem != null) _note(problem, colour: kWarn),
      const SizedBox(height: 4),
      _saveRow(),
      if (s.backup.isNotEmpty && !_saving) _restoreLink(s),
    ];
  }

  /// CANCEL and SAVE side by side, or a spinner while it saves.
  Widget _saveRow() {
    if (_saving) {
      return const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: kHighlight, key: Key('dns_saving'))));
    }
    final VoidCallback? save = _canSave ? _save : null;
    return Row(children: [
      Expanded(child: AppButton(keyValue: 'dns_cancel', label: currentL10n.buttonCancel, role: ButtonRole.dismiss, fullWidth: true, onPressed: _cancel)),
      const SizedBox(width: 10),
      Expanded(child: AppButton(keyValue: 'dns_save', label: currentL10n.buttonSave, fullWidth: true, onPressed: save)),
    ]);
  }

  Widget _restoreLink(DnsSettings s) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Center(
          child: InkWell(
            key: const Key('dns_restore'),
            onTap: _restore,
            child: Text(currentL10n.dnsRestoreLink(backupTime(s.backup)),
                textAlign: TextAlign.center, style: const TextStyle(color: kHighlight, fontSize: 12, decoration: TextDecoration.underline)),
          ),
        ),
      );
}

/// A picker is a button (CONTEXT.md section 4.1, HOUSE STYLE): grey-bordered and rounded, as DEVICES' selector is, and never an
/// underlined field.
class _PickerBox extends StatelessWidget {
  const _PickerBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(border: Border.all(color: kMuted), borderRadius: BorderRadius.circular(22)),
        child: DropdownButtonHideUnderline(child: child),
      );
}
