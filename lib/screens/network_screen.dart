// screens/network_screen.dart - NETWORK: the public address, place and provider of this device and of
// each tunnel that is up (ID-458).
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
// It looks up as it opens and again on REFRESH, with no text above the results; the footer names the
// source and opens its page (Andrew, 2026-10-25). PIA already knows every address it is asked about, so
// no notice is needed before asking. Free: it only reads. The device's row needs no router; the tunnels'
// need the session's router login, asked for as ABOUT asks.

import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../default_connection.dart';
import '../firmware.dart';
import '../network_lookup.dart';
import '../plain_error.dart';
import '../router_facts.dart';
import '../router_slot_service.dart';
import '../session_controller.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_drawer.dart' show navigateToDestination;
import '../tunnel_status.dart';
import '../widgets/app_button.dart';
import '../help_anchors.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/common_fields.dart' show LineJoiningSelectionDelegate;
import '../widgets/log_buttons.dart';
import '../widgets/ssh_creds_dialog.dart';
import '../widgets/slot_text.dart';
import '../widgets/help_button.dart';
import '../l10n.dart';

/// What the tunnels' part of the screen says when there's no router to ask.
String get kNetworkLoginPrompt => currentL10n.netLoginPrompt;

/// A tunnel the router had no route through when it was asked (TunnelLookupOutcome.noRoute). Nothing was sent, rather
/// than risk an answer by the WAN showing the home address as the tunnel's. Until ID-844 it added "It may be
/// restarting", a guess; the row's State line says what the router read instead.
String get kNetworkNoRoute => currentL10n.netNoRoute;

/// What a tunnel's speed line says when the test found no route, or no figure.
String get kSpeedNoRoute => currentL10n.netSpeedNoRoute;

/// What "This device" says when its own lookup failed (ID-844): in words, and with the router's default connection
/// when it is up and not answering, since every device not pinned elsewhere then has no internet. On 2026-12-12 this
/// read "No answer from PIA: TimeoutException after 0:00:10.000000: Future not completed".
String phoneLookupProblem(Object error, {IpLookupService service = kIpLookupService, DefaultTunnel? defaultTunnel}) {
  final String said;
  if (isTimeout(error)) {
    said = currentL10n.netPhoneTimeout(service.name, kPhoneLookupTimeout.inSeconds);
  } else if (isLookupFailure(error)) {
    said = currentL10n.netPhoneNoDns(service.host);
  } else {
    said = currentL10n.netNoAnswerFrom(service.name, plainError(error));
  }
  final problem = isNetworkFailure(error) ? defaultTunnel?.problem : null;
  return problem == null ? said : '$said $problem.';
}

/// The app log's line when the tunnels' addresses weren't checked (ID-844): why, and the default connection when it is
/// up and not answering.
String tunnelsNotCheckedLog(String why, DefaultTunnel? defaultTunnel) =>
    '${currentL10n.netNotChecked(why)}'
    '${defaultTunnel?.problem == null ? '' : ' ${defaultTunnel!.problem}.'}';
String get kSpeedFailed => currentL10n.netSpeedFailed;
String get kSpeedFailedWan => currentL10n.netSpeedFailedWan;

/// The confirmation TEST SPEED asks first (ID-604): who is asked, what they see and how much it uses.
String speedConfirmation(SpeedService s) => currentL10n.netSpeedConfirm(s.name, speedTestDataUse());

/// The confirmation for the same test over the internet connection (ID-736). Cloudflare sees the connection's own
/// address here, and a metered connection, a phone's tether for one, pays for the data.
String speedConfirmationWan(SpeedService s) => currentL10n.netSpeedConfirmWan(s.name, speedTestDataUse());

class NetworkScreen extends StatefulWidget {
  const NetworkScreen({
    super.key,
    this.testClientFactory,
    this.phoneLookup,
    this.addressLookup,
    this.speedAddressLookup,
    this.openUrl,
    this.clock,
  });

  // Test seams: the router, the device's own lookup, the service's address, the speed server's address,
  // opening a page, and the time of day.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;
  final Future<NetworkFacts> Function()? phoneLookup;
  /// Stands in for [tunnelLookupAddress], telling `onFail` why there is no address as it does.
  final Future<String?> Function(void Function(String why) onFail)? addressLookup;
  final Future<String?> Function()? speedAddressLookup;
  final Future<void> Function(Uri url)? openUrl;
  final DateTime Function()? clock;

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

/// One tunnel's row: the slot, PIA's region for it, what the lookup found, and its `wg show` status.
class _TunnelRow {
  const _TunnelRow(this.slot, this.region, this.result, this.status);
  final int slot;
  final String region;
  final TunnelLookup result;
  final TunnelStatus status;
}

class _NetworkScreenState extends State<NetworkScreen> {
  final IpLookupService _service = kIpLookupService;
  bool _busy = false;
  bool _looked = false;
  NetworkFacts? _phone;
  Object? _phoneError;

  /// The router's default connection, read with the tunnels (ID-844); null when not read, or it is the internet.
  DefaultTunnel? _defaultTunnel;

  /// Null until the tunnels were asked; empty when none was up.
  List<_TunnelRow>? _tunnels;
  String? _tunnelError;
  RouterFirmware _firmware = RouterFirmware.merlin;

  /// The router's own identity, for the box below "This device" (ID-706, ID-744); null when not logged in or unread.
  RouterFacts? _router;

  /// The latest speed test of each tunnel, when it finished, and the slot being tested (one at a time).
  final Map<int, SpeedResult> _speed = {};
  final Map<int, DateTime> _speedAt = {};

  /// What each running speed test says it is doing, read from the router while it runs (ID-745).
  final Map<int, String> _speedProgress = {};
  int? _speedBusy;
  late final TapGestureRecognizer _loginRecogniser = TapGestureRecognizer()..onTap = _logInThenLookUp;

  @override
  void initState() {
    super.initState();
    // Looked up as the screen opens (Andrew, 2026-10-25); REFRESH asks again. After the first frame,
    // because the lookup reads the session from the context.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _lookUp();
    });
  }

  /// Puts a line break between lines in a copied selection (ID-805): `SelectionArea` alone joins separate widgets with nothing.
  final _selection = LineJoiningSelectionDelegate();

  @override
  void dispose() {
    _loginRecogniser.dispose();
    _selection.dispose();
    super.dispose();
  }

  Future<void> _openSource() async {
    final url = Uri.parse(_service.sourceUrl);
    if (widget.openUrl != null) return widget.openUrl!(url);
    if (await canLaunchUrl(url)) await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  Future<void> _openSpeedSource() async {
    final url = Uri.parse(kSpeedService.sourceUrl);
    if (widget.openUrl != null) return widget.openUrl!(url);
    if (await canLaunchUrl(url)) await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  Future<void> _lookUp() async {
    final controller = SessionScope.of(context);
    setState(() {
      _busy = true;
      _looked = true;
    });
    controller.logEntry(controller.canReuseRouterSession ? currentL10n.netAskingAll(_service.name) : currentL10n.netAsking(_service.name));
    if (!controller.canReuseRouterSession) _router = null;
    final phone = _lookUpPhone();
    final tunnels = controller.canReuseRouterSession ? _lookUpTunnels(controller) : Future<void>.value();
    await Future.wait([phone, tunnels]);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _lookUpPhone() async {
    try {
      final facts = await (widget.phoneLookup ?? () => lookUpThisPhone(service: _service))();
      if (mounted) {
        setState(() {
          _phone = facts;
          _phoneError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _phone = null;
          _phoneError = e;
        });
      }
    }
  }

  Future<void> _lookUpTunnels(SessionController controller) async {
    final ip = controller.routerIp.trim(), user = controller.sshUsername.trim(), pass = controller.sshPassword;
    try {
      final client =
          controller.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
      // Read afresh: NETWORK can be the first router screen of a session, and the cached default is Merlin.
      final firmware = classifyFirmwareTag(await _run(client, 'nvram get 3rd-party'));
      if (firmware == null) throw Exception(currentL10n.unsupportedFirmwareScripts);
      setRouterFirmware(firmware);
      _firmware = firmware;
      _router = await _readRouterFacts(client, controller);
      final dflt = await readDefaultConnection(client);
      if (mounted) setState(() => _defaultTunnel = dflt);
      final slots = await RouterSlotService(client).fetchSlots();
      final up = slots.activeSlots.toList()..sort((a, b) => b.compareTo(a));
      if (up.isEmpty) {
        if (mounted) setState(() => _setTunnels(const []));
        return;
      }
      // Each tunnel's state first (ID-844): when the address can't be found, the rows still say what each tunnel is doing.
      final statuses = await _readStatuses(client, up, controller);
      final results = await _lookUpThroughTunnels(client, up, firmware, dflt, controller);
      if (mounted) {
        setState(() => _setTunnels([for (final s in up) _TunnelRow(s, slots.slots[s]?.desc ?? '', results[s]!, statuses[s]!)]));
      }
    } catch (e) {
      controller.logEntry(currentL10n.netTunnelsFailed(plainError(e)), isWarning: true);
      if (mounted) setState(() => _setTunnels(null, plainError(e)));
    }
  }

  /// Asks the service through each tunnel in [up]. When no address for it can be found, nothing is sent and each
  /// tunnel is [TunnelLookupOutcome.notChecked], with the reason in its row and the app log (ID-844).
  Future<Map<int, TunnelLookup>> _lookUpThroughTunnels(
      SSHClient client, List<int> up, RouterFirmware firmware, DefaultTunnel? dflt, SessionController controller) async {
    String? why;
    void onFail(String w) => why = w;
    final address = await (widget.addressLookup ?? (f) => tunnelLookupAddress(service: _service, onFail: f))(onFail);
    if (address == null) {
      why ??= noCarriedAddress(_service.host);
      controller.logEntry(tunnelsNotCheckedLog(why!, dflt), isWarning: true);
      return {for (final s in up) s: TunnelLookup(TunnelLookupOutcome.notChecked, null, why!)};
    }
    final raw = await _run(client, tunnelLookupCommand(up, address, stock: firmware == RouterFirmware.stock, service: _service));
    return parseTunnelLookups(raw, up, service: _service);
  }

  /// The router's identity (ID-706). A read that fails leaves the box out, and the tunnels are still looked up.
  Future<RouterFacts?> _readRouterFacts(SSHClient client, SessionController controller) async {
    try {
      return parseRouterFacts(await _run(client, kRouterFactsCommand));
    } catch (e) {
      controller.logEntry(currentL10n.netDetailsFailed(plainError(e)), isWarning: true);
      return null;
    }
  }

  /// Each tunnel's `wg show` status (ID-600). A read that fails leaves empty statuses, so the lookup's
  /// own rows are still shown.
  Future<Map<int, TunnelStatus>> _readStatuses(SSHClient client, List<int> up, SessionController controller) async {
    try {
      return parseTunnelStatuses(await _run(client, tunnelStatusCommand(up)), up);
    } catch (e) {
      controller.logEntry(currentL10n.netStatusFailed(plainError(e)), isWarning: true);
      return parseTunnelStatuses('', up);
    }
  }

  /// TEST SPEED (ID-604, ID-736): confirms, then runs the speed test through one tunnel, or over the internet connection
  /// for slot 0, and keeps its figures.
  Future<void> _testSpeed(int slot) async {
    final controller = SessionScope.of(context);
    final label = slot == 0 ? currentL10n.netTheConnection : 'wgc$slot';
    if (!await _confirmSpeed(label, wan: slot == 0) || !mounted) return;
    // The log names the region too, since a log is read later, when the slot may hold another one (ID-1305).
    final region = [for (final t in _tunnels ?? const <_TunnelRow>[]) if (t.slot == slot) t.region].firstOrNull ?? '';
    final logged = slot == 0 ? label : slotLabel(slot, region);
    setState(() {
      _speedBusy = slot;
      _speedProgress.remove(slot);
    });
    controller.logEntry(currentL10n.netTesting(logged, kSpeedService.name));
    try {
      final result = await _runSpeed(controller, slot);
      controller.logEntry(switch (result.outcome) {
        SpeedOutcome.done => currentL10n.netResult(logged, _speedAndTimingText(result)),
        SpeedOutcome.noRoute => currentL10n.netNotTested(logged),
        SpeedOutcome.failed => currentL10n.netNoFigure(logged),
        SpeedOutcome.refused => currentL10n.netRefused(logged, kSpeedService.name, speedRefusedText(result)),
      }, isWarning: result.outcome != SpeedOutcome.done);
      _keepSpeed(slot, result);
    } catch (e) {
      controller.logEntry(currentL10n.netRunFailed(logged, plainError(e)), isWarning: true);
      _keepSpeed(slot, const SpeedResult(SpeedOutcome.failed));
    } finally {
      if (mounted) setState(() => _speedBusy = null);
    }
  }

  /// TEST SPEED's confirmation (ID-604): who is asked, what they see and how much it uses.
  Future<bool> _confirmSpeed(String label, {bool wan = false}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppAlert(
        title: Text(wan ? currentL10n.netConfirmTitleWan : currentL10n.netConfirmTitle(label),
            style: const TextStyle(color: kHighlight, fontSize: 14)),
        content: Text(wan ? speedConfirmationWan(kSpeedService) : speedConfirmation(kSpeedService),
            style: const TextStyle(color: kText, fontSize: 12)),
        actions: dialogActions(kHelpNetwork, [
          AppButton(
              keyValue: 'network_speed_cancel', label: currentL10n.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(ctx, false)),
          AppButton(keyValue: 'network_speed_confirm', label: currentL10n.buttonTest, onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    return confirmed == true;
  }

  /// Runs the speed test of slot [slot] on the router. Throws when the server has no address a tunnel
  /// carries, or the router can't be asked.
  Future<SpeedResult> _runSpeed(SessionController controller, int slot) async {
    const service = kSpeedService;
    final ip = controller.routerIp.trim(), user = controller.sshUsername.trim(), pass = controller.sshPassword;
    final client =
        controller.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
    final address = await (widget.speedAddressLookup ?? () => tunnelLookupAddress(host: service.host, fallback: service.fallbackAddress))();
    if (address == null) throw Exception(currentL10n.netNoCarriedAddress(service.name));
    final command = slot == 0 ? wanSpeedCommand(address) : tunnelSpeedCommand(slot, address, stock: _firmware == RouterFirmware.stock);
    // The script keeps what it has printed in a file on the router; read that every 2 seconds for the stage it is in.
    final poll = Timer.periodic(const Duration(seconds: 2), (_) => _pollSpeedProgress(client, slot));
    try {
      final raw = await _run(client, command).timeout(const Duration(seconds: 120));
      return parseSpeedResult(raw);
    } finally {
      poll.cancel();
      if (mounted) setState(() => _speedProgress.remove(slot));
    }
  }

  /// One reading of the running test's progress (ID-745). A failed or empty read leaves what was shown.
  Future<void> _pollSpeedProgress(SSHClient client, int slot) async {
    try {
      final raw = await _run(client, 'cat $kSpeedProgressFile 2>/dev/null');
      if (raw.isEmpty) return;
      if (mounted && _speedBusy == slot) setState(() => _speedProgress[slot] = parseSpeedProgress(raw).text);
    } catch (_) {}
  }

  void _keepSpeed(int slot, SpeedResult result) {
    if (!mounted) return;
    setState(() {
      _speed[slot] = result;
      _speedAt[slot] = (widget.clock ?? DateTime.now)();
    });
  }

  static String _speedAndTimingText(SpeedResult r) => '${_speedText(r)}'
      '${r.latencyMs == null ? '' : ', latency ${formatMs(r.latencyMs!)}'}'
      '${r.jitterMs == null ? '' : ', jitter ${formatMs(r.jitterMs!)}'}';

  static String _speedText(SpeedResult r) => currentL10n.netUpDown(formatMbit(r.downMbit!), formatMbit(r.upMbit!));

  static String _clockText(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _setTunnels(List<_TunnelRow>? rows, [String? error]) {
    _tunnels = rows;
    _tunnelError = error;
  }

  static Future<String> _run(SSHClient client, String command) async =>
      String.fromCharCodes(await client.run(command)).trim();

  /// The tunnels' login link: asks for the router login as ABOUT does, then looks the tunnels up.
  Future<void> _logInThenLookUp() async {
    final entered = await routerCredentials(context, SessionScope.of(context),
        helpAnchor: kHelpNetwork, reuse: false, testClientFactory: widget.testClientFactory);
    if (entered == null || !mounted) return;
    await _lookUp();
  }

  @override
  Widget build(BuildContext context) {
    final controller = SessionScope.of(context);
    // The first lookup has nothing to show yet; a REFRESH keeps the cards it is replacing.
    final firstLookup = !_looked || (_busy && _phone == null && _phoneError == null);
    // REFRESH and HOME side by side, ROUTER LOG's row, in place of the scaffold's own HOME.
    return Material(
      color: kBg,
      child: Column(
        children: [
          Expanded(
            child: AppScaffold(
              showClose: false,
              child: SelectionArea(
                child: SelectionContainer(
                  delegate: _selection,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      destinationHeading(AppDestination.network, key: const Key('network_heading')),
                      if (firstLookup)
                        const Padding(
                          padding: EdgeInsets.only(top: 32),
                          child: Center(child: CircularProgressIndicator(color: kHighlight)),
                        )
                      else
                        ..._results(controller),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: LogButtonRow(children: [
              logHelpButton(kHelpNetwork, keyValue: 'network_help'),
              LogButton(keyValue: 'network_refresh', label: currentL10n.buttonRefresh, busy: _busy, onPressed: _busy ? null : _lookUp),
              LogButton(
                keyValue: 'network_home',
                label: currentL10n.buttonHome,
                onPressed: () => navigateToDestination(context, controller, AppDestination.menu),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  /// The router's box (ID-706): its WAN address, DDNS name and domain only when it has them, its name and its
  /// LAN address.
  Widget _routerCard(RouterFacts r) => _card(
        key: const Key('network_router'),
        title: currentL10n.netRouter,
        extra: [
          _line(currentL10n.netWanIp, r.wanText),
          if (r.ddns.isNotEmpty) _line(currentL10n.netDdns, r.ddns),
          _line(currentL10n.netHostname, r.hostname),
          if (r.domain.isNotEmpty) _line(currentL10n.netDomain, r.domain),
          _line(currentL10n.netLanIp, r.lanIp),
          if (r.reconfigText.isNotEmpty) _line(currentL10n.netReconfigures, r.reconfigText),
          if (_speed[0] != null) ..._speedLines(_speed[0]!, _speedAt[0], wan: true),
          _wanSpeedButton(),
        ],
      );

  List<Widget> _results(SessionController controller) => [
        // "This device" first (ID-744), then the router, then each tunnel.
        _card(
          key: const Key('network_phone'),
          title: currentL10n.netThisDevice,
          facts: _phone,
          problem: _phoneError == null ? null : phoneLookupProblem(_phoneError!, service: _service, defaultTunnel: _defaultTunnel),
        ),
        if (_router != null) _routerCard(_router!),
        if (!controller.canReuseRouterSession && _tunnels == null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text.rich(
              TextSpan(text: kNetworkLoginPrompt, style: const TextStyle(color: kHighlight), recognizer: _loginRecogniser),
              key: const Key('network_login'),
            ),
          ),
        if (_tunnelError != null)
          _card(key: const Key('network_tunnels_error'), title: currentL10n.netTunnels, problem: currentL10n.netLookFailed(_tunnelError!)),
        if (_tunnels != null && _tunnels!.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(currentL10n.netNoTunnelUp, key: const Key('network_no_tunnels'), style: const TextStyle(color: kMuted, fontSize: 13)),
          ),
        for (final t in _tunnels ?? const <_TunnelRow>[])
          _card(
            key: Key('network_wgc${t.slot}'),
            title: slotLabel(t.slot, t.region),
            facts: t.result.facts,
            region: t.region,
            problem: switch (t.result.outcome) {
              TunnelLookupOutcome.found => null,
              TunnelLookupOutcome.noRoute => kNetworkNoRoute,
              TunnelLookupOutcome.failed => currentL10n.netNoAnswerTunnel,
              TunnelLookupOutcome.notChecked => currentL10n.netAddressNotChecked(t.result.why),
            },
            extra: _statusLines(t),
          ),
        // The whole line opens the service's own page (Andrew, 2026-10-25).
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: InkWell(
            key: const Key('network_source'),
            onTap: _openSource,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(currentL10n.netAddressData(_service.name), style: const TextStyle(color: kHighlight, fontSize: 13)),
            ),
          ),
        ),
        // Where the speed test's data comes from (ID-708), shown when a tunnel's card has TEST SPEED.
        if (_tunnels?.any((t) => t.result.outcome == TunnelLookupOutcome.found) ?? false)
          InkWell(
            key: const Key('network_speed_source'),
            onTap: _openSpeedSource,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(currentL10n.netSpeedData(kSpeedService.name), style: const TextStyle(color: kHighlight, fontSize: 13)),
            ),
          ),
      ];

  static Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: '$label: ', style: const TextStyle(color: kMuted)),
          TextSpan(text: value.isEmpty ? currentL10n.netNotGiven : leftToRight(value), style: const TextStyle(color: kText)),
        ])),
      );

  /// A tunnel's `wg show` lines (ID-600), its last speed test and the TEST SPEED button (ID-604).
  List<Widget> _statusLines(_TunnelRow t) {
    final speed = _speed[t.slot];
    return [
      ..._wgLines(t.status),
      if (speed != null) ..._speedLines(speed, _speedAt[t.slot]),
      if (t.result.outcome == TunnelLookupOutcome.found) _speedButton(t),
    ];
  }

  /// `wg show`'s lines (ID-600); a line the router couldn't give is left out. A tunnel with no handshake within
  /// kAnsweringWithinSeconds says so first, as the router read it (ID-844).
  static List<Widget> _wgLines(TunnelStatus s) => [
        if (!s.isEmpty && (s.handshakeAgeSeconds == null || s.handshakeAgeSeconds! > kAnsweringWithinSeconds))
          _line(currentL10n.netState, currentL10n.netUpNotAnswering),
        if (s.handshakeAgeSeconds != null) _line(currentL10n.netHandshake, formatAge(s.handshakeAgeSeconds!)),
        if (s.endpoint.isNotEmpty) _line(currentL10n.netServer, s.endpoint),
        if (s.bytesIn != null && s.bytesOut != null)
          _line(currentL10n.netTransferred, currentL10n.netInOut(formatBytes(s.bytesIn!), formatBytes(s.bytesOut!))),
        if (s.restarts != null) _line(currentL10n.netRestarts, currentL10n.netRestartsSince(s.restarts!)),
      ];

  /// A speed test's lines: its figures, then (ID-703) the latency and jitter when the timing gave them, or
  /// the reason there is no figure.
  List<Widget> _speedLines(SpeedResult speed, DateTime? at, {bool wan = false}) => switch (speed.outcome) {
        SpeedOutcome.done => [
            _line(currentL10n.netSpeed, '${_speedText(speed)} (${_clockText(at!)})'),
            if (speed.latencyMs != null) _line(currentL10n.netLatency, formatMs(speed.latencyMs!)),
            if (speed.jitterMs != null) _line(currentL10n.netJitter, formatMs(speed.jitterMs!)),
            if (speed.pingMs != null)
              _line(currentL10n.netTunnelPing, currentL10n.netPingJitter(formatMs(speed.pingMs!), formatMs(speed.pingJitterMs ?? 0))),
            if ((speed.stalledProbes ?? 0) > 0)
              _line(currentL10n.netStalled, currentL10n.netStalledOf(speed.stalledProbes!, kSpeedLatencyProbes)),
          ],
        SpeedOutcome.noRoute => [_warning(kSpeedNoRoute)],
        SpeedOutcome.failed => [_warning(wan ? kSpeedFailedWan : kSpeedFailed)],
        SpeedOutcome.refused => [_warning(speedRefusedText(speed))],
      };

  static Widget _warning(String text) =>
      Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: const TextStyle(color: kWarn)));

  /// A TEST SPEED button and, while its test runs, the stage the test has reached (ID-745).
  Widget _speedControl(int slot, String keyValue) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppButton(
            keyValue: keyValue,
            label: currentL10n.buttonTestSpeed,
            busy: _speedBusy == slot,
            onPressed: _speedBusy == null ? () => _testSpeed(slot) : null,
          ),
          if (_speedBusy == slot)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_speedProgress[slot] ?? parseSpeedProgress('').text,
                  key: Key('network_speed_progress_$slot'), style: const TextStyle(color: kHighlight, fontSize: 12)),
            ),
        ]),
      );

  Widget _speedButton(_TunnelRow t) => _speedControl(t.slot, 'network_speed_wgc${t.slot}');

  /// The Router card's TEST SPEED (ID-736): the same test over the internet connection, kept as slot 0.
  Widget _wanSpeedButton() => _speedControl(0, 'network_speed_wan');

  Widget _card({
    required Key key,
    required String title,
    NetworkFacts? facts,
    String? problem,
    String region = '',
    List<Widget> extra = const [],
  }) {
    Widget line(String label, String value) => _line(label, value);
    return Container(
      key: key,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kField, borderRadius: BorderRadius.circular(8), border: Border.all(color: kBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SlotText(title, style: const TextStyle(color: kHighlight, fontWeight: FontWeight.bold)),
          if (problem != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(problem, style: const TextStyle(color: kWarn))),
          if (facts != null) ...[
            line(currentL10n.netAddress, facts.ip),
            line(currentL10n.netPlace, facts.place),
            line(currentL10n.netProvider, facts.provider),
            // PIA's own name beside the database's estimate; they can disagree, and neither is chosen.
            if (region.isNotEmpty) line(currentL10n.netRegion, region),
          ],
          ...extra,
        ],
      ),
    );
  }
}
