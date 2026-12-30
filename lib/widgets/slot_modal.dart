// widgets/slot_modal.dart - Parameterised wgc1-5 slot management modal (spec 2.1.2 / 2.1.3 / 3.2).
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
// One screen serves both router destinations (spec 3.2), and [SlotModal.mode] picks which widget:
//   manage   -> _ManageSlots:   CREATE, ENABLE, EDIT, DISABLE, DELETE
//   watchdog -> _WatchdogSlots: CREATE/EDIT, ENABLE, DISABLE, DELETE, VIEW ROUTER WATCHDOG LOG
// What both share - the slot list and its badges, keeping it current, the processing overlay, the
// confirmations, the VPN limit - is _SlotModalState; each mode's actions and buttons are its own
// (ID-453). Every action runs on the session's shared SSH connection (router_session.dart) - it is
// never closed here; that would pull it out from under the next action. The slot list is refreshed
// after every action, and a processing overlay covers the screen while busy.

import 'app_alert.dart';
import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_button.dart';

import '../app_colors.dart';
import '../default_connection.dart' show isDefaultConnection;
import '../l10n.dart';
import '../log_search.dart';
import '../device_assignment.dart' show joinNames;
import '../firmware.dart';
import '../input_checks.dart';
import '../pia_service.dart';
import '../router_log_paging.dart' show WatchdogLogTone, watchdogLogTone;
import '../router_slot_service.dart';
import '../router_watchdog.dart';
import '../screens/slot_params_editor.dart';
import '../session_controller.dart';
import '../watchdog_dialog.dart';
import 'app_scaffold.dart';
import 'applying_panel.dart';
import 'common_fields.dart';
import 'error_presenter.dart';
import 'helper_offer.dart';
import 'log_buttons.dart';
import 'log_chunk.dart';
import 'log_copy.dart';
import 'log_frame.dart';
import 'paywall.dart';
import 'region_picker_sheet.dart';
import '../plain_error.dart';
import 'slot_text.dart';
import '../help_anchors.dart';
import 'help_button.dart';

/// Shown in the DIALOG when an ENABLE fails, and deliberately not written to the app log: an
/// explanation that helps at the moment of failure is noise in a log read later, and the log
/// already carries the error itself. Nearly every failed enable is this.
String get kStaleConfigHint => currentL10n.staleConfigHint;

/// True for the enable failures that mean "this configuration is no longer registered with PIA",
/// which is the one failure the app can fix from here by building the slot again (ID-094).
///
/// Matched on the three messages `enableSlot` raises for a tunnel that would not carry traffic -
/// the interface never came up, it came up with no handshake, or nothing answered through it -
/// rather than on a type, so a rewording has to come here too. A write that failed, a missing
/// binary or a refused service call is a different kind of problem and keeps the plain dialog.
bool looksLikeStaleConfig(String message) =>
    message.contains('did not come up') || message.contains('never answered it') || message.contains('Connectivity check failed');

enum SlotModalMode {
  manage,
  watchdog;

  /// Only the watchdog sends email.
  bool get needsMailsend => this == watchdog;
}

/// What DISABLE's confirmation says about the devices pinned to the slot: [names] when they could be
/// read, null when they could not, and nothing at all when there are none.
String? pinnedDeviceWarning(List<String>? names) {
  if (names == null) return currentL10n.pinnedUnknown;
  if (names.isEmpty) return null;
  return currentL10n.pinnedNames(names.length, joinNames(names));
}

/// What DELETE's confirmation says about the devices pinned to the slot, which it moves to the
/// Internet: [names] when they could be read, null when they could not, nothing when there are none.
/// They were listed only in APP LOG, after the fact (ID-289).
/// The part of [movedDeviceWarning] drawn in red, so it stands out from the amber around it (R4).
String get kMovedPhrase => currentL10n.movedPhrase;

String? movedDeviceWarning(List<String>? names) {
  if (names == null) return currentL10n.movedUnknown(kMovedPhrase);
  if (names.isEmpty) return null;
  final moved = names.length == 1 ? kMovedPhrase : currentL10n.movedPhraseMany;
  return currentL10n.movedNames(names.length, joinNames(names), moved);
}

/// What DISABLE's and DELETE's confirmations say about the devices that aren't pinned, when the slot is the default
/// connection: they carry on without a VPN (ID-1302). Null when it isn't the default, and an "if" when [isDefault] is
/// null, since it couldn't be read.
String? defaultConnectionWarning(bool? isDefault, {required bool deleting}) => switch (isDefault) {
  false => null,
  true => deleting ? currentL10n.defaultDeleting : currentL10n.defaultDisabling,
  null => deleting ? currentL10n.defaultDeletingUnknown : currentL10n.defaultDisablingUnknown,
};

/// What DISABLE's and DELETE's confirmations say when the slot lists a DNS address the router also uses for its own
/// lookups, on Merlin (ID-636). A stopped slot's route is gone, and Merlin's own WAN route would carry those
/// lookups from the home address (465 connections in 30 s, measured 2026-11-22); the guard refuses them instead, so
/// while the slot is down the router, and any device that relies on its resolver, can't look names up. DELETE ends
/// the sharing, and then nothing carries them but the internet connection. Null on stock, and when nothing is shared.
String? routerDnsWarning({required String slotDns, required Set<String> routerDns, required bool deleting}) {
  if (isStockFirmware) return null;
  final shared = dnsSharedWithRouter(slotDns, routerDns).toList()..sort();
  if (shared.isEmpty) return null;
  return deleting
      ? currentL10n.routerDnsDeleting(shared.length, joinNames(shared))
      : currentL10n.routerDnsDisabling(shared.length, joinNames(shared));
}

/// The warnings that are there, one after another, or null when there are none.
String? joinWarnings(List<String?> parts) {
  final there = parts.whereType<String>().toList();
  return there.isEmpty ? null : there.join('\n\n');
}

class SlotModal extends StatelessWidget {
  final SlotModalMode mode;
  final SessionController controller;
  final Future<SSHClient> Function() connect;
  final RouterSlots initialSlots;

  /// Whether the helper programs stock needs were looked for on connecting, and found. False while the app is locked, and then
  /// the first paid button makes the check (ID-1290).
  final bool helpersChecked;
  final PiaService piaService;
  // Test seams.
  final RouterSlotService Function(SSHClient)? slotServiceFactory;
  final RouterWatchdog Function(SSHClient)? watchdogServiceFactory;

  const SlotModal({
    super.key,
    required this.mode,
    required this.controller,
    required this.connect,
    required this.initialSlots,
    required this.helpersChecked,
    required this.piaService,
    this.slotServiceFactory,
    this.watchdogServiceFactory,
    this.quietRefreshInterval = const Duration(seconds: 30),
  });

  /// How often, while the screen is on top, the slot list is read again without a word in the app
  /// log, so a tunnel that drops while the screen is open loses its badge (ID-122). Null: never,
  /// for tests whose fake router answers nothing like the slots they start with.
  final Duration? quietRefreshInterval;

  @override
  Widget build(BuildContext context) => mode == SlotModalMode.manage ? _ManageSlots(this) : _WatchdogSlots(this);
}

/// One mode's screen. [spec] is the [SlotModal] it was built from, which holds everything both need.
abstract class _SlotScreen extends StatefulWidget {
  const _SlotScreen(this.spec);
  final SlotModal spec;
}

class _ManageSlots extends _SlotScreen {
  const _ManageSlots(super.spec);
  @override
  State<_ManageSlots> createState() => _ManageSlotsState();
}

class _WatchdogSlots extends _SlotScreen {
  const _WatchdogSlots(super.spec);
  @override
  State<_WatchdogSlots> createState() => _WatchdogSlotsState();
}

/// What both modes share. A subclass gives the heading, the menu item it belongs to, and its buttons.
abstract class _SlotModalState<T extends _SlotScreen> extends State<T> {
  SlotModal get _spec => widget.spec;

  late RouterSlots _slots = _spec.initialSlots;
  int _selected = -1;
  bool _processing = false;

  /// Set with [_processing] while only reading, so the plain spinner shows instead of "Applying"
  /// (ID-246). Every other use of [_processing] is an action that changes the router.
  bool _reading = false;
  bool get _applying => _processing && !_reading;

  SessionController get _c => _spec.controller;
  SlotInfo? get _selectedInfo => _selected == -1 ? null : _slots.slots[_selected];

  // ── Keeping the badges current (ID-122) ──────────────────────────────────────────
  //
  // The list was read on entry and after each action, so a tunnel that dropped a moment later kept
  // its ACTIVE badge while the screen stayed open. Now it is read again when the screen comes back
  // into view (back from another screen, or the app back from the background) and every
  // [SlotModal.quietRefreshInterval] while it stays there. Never while an action runs, and never
  // into the app log: a service with no onLog, so no "Reading router configuration..." every 30 s.
  // The same shape as DEVICE ASSIGNMENT's (ID-218): a local one-second tick decides when.
  Timer? _ticker;
  bool _wasVisible = true;
  bool _quietReading = false;
  int _sinceRead = 0;
  int _reads = 0; // bumped by every read an action makes, so an older quiet read cannot land after it

  @override
  void initState() {
    super.initState();
    if (_spec.quietRefreshInterval != null) _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  bool get _visible {
    final life = WidgetsBinding.instance.lifecycleState;
    return (ModalRoute.of(context)?.isCurrent ?? true) && (life == null || life == AppLifecycleState.resumed);
  }

  void _tick() {
    if (!mounted) return;
    final visible = _visible;
    final cameBack = visible && !_wasVisible;
    _wasVisible = visible;
    _sinceRead++;
    if (!visible || _processing || _quietReading) return;
    if (cameBack || _sinceRead >= _spec.quietRefreshInterval!.inSeconds) unawaited(_quietRefresh());
  }

  /// [_refresh] without the app log. A failure changes nothing: the next tick tries again.
  Future<void> _quietRefresh() async {
    _quietReading = true;
    _sinceRead = 0;
    final started = _reads;
    try {
      final client = await _spec.connect();
      // Its own service, never the factory's: one with no onLog is what keeps this out of the app log.
      final s = await RouterSlotService(client).fetchSlots();
      // An action that started meanwhile reads the list itself when it finishes; this one is stale.
      if (mounted && !_processing && started == _reads) setState(() => _slots = s);
    } catch (_) {
      // left as it was on purpose
    } finally {
      _quietReading = false;
    }
  }

  RouterSlotService _slotSvc(SSHClient c) => _spec.slotServiceFactory?.call(c) ?? RouterSlotService(c, onLog: _c.onLog);
  RouterWatchdog _wdSvc(SSHClient c) => _spec.watchdogServiceFactory?.call(c) ?? RouterWatchdog(c, onLog: _c.onLog);

  // ── Connection helpers ──────────────────────────────────────────────────────────
  Future<void> _refresh() async {
    _sinceRead = 0;
    _reads++;
    try {
      final client = await _spec.connect();
      final s = await _slotSvc(client).fetchSlots();
      if (mounted) setState(() => _slots = s);
    } catch (_) {
      // Non-fatal: keep the previous list.
    }
  }

  // Runs [op] with a new slot service over the shared connection, refreshes the slot list, then
  // (with the processing overlay already cleared) surfaces any error — the spinner must not
  // animate under an awaited modal.
  /// Returns true when [op] completed. The caller needs to know: this reports the error itself,
  /// so a caller that went on to announce success was announcing it after a failure.
  Future<bool> _runSlot(Future<void> Function(RouterSlotService) op) async {
    setState(() => _processing = true);
    Object? error;
    try {
      final client = await _spec.connect();
      await op(_slotSvc(client));
    } catch (e) {
      error = e;
    }
    await _refresh();
    if (mounted) setState(() => _processing = false);
    if (error != null && mounted) await AppErrors.system(context, _c, plainError(error));
    return error == null;
  }

  // ── Generic dialog helpers ────────────────────────────────────────────────────────
  Future<bool> _confirm(
    String title, {
    String? message,
    String? warning,
    String? confirmLabel,
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppAlert(
        title: SlotText(title, style: const TextStyle(color: kText, fontSize: 15)),
        content: _confirmBody(message, warning),
        actions: dialogActions(_helpAnchor, [
          AppButton(label: context.l10n.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(ctx, false)),
          AppButton(
            label: confirmLabel ?? context.l10n.buttonConfirm,
            role: destructive ? ButtonRole.destructive : ButtonRole.action,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ]),
      ),
    );
    return result ?? false;
  }

  /// A question that already names the slot and its region needs no explanatory body. A [warning] is
  /// what the action does to something other than the slot, so it stands apart.
  Widget? _confirmBody(String? message, String? warning) {
    if (message == null && warning == null) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message != null) SlotText(message, style: const TextStyle(color: kMuted, fontSize: 13)),
        if (message != null && warning != null) const SizedBox(height: 10),
        if (warning != null) _confirmWarning(warning),
      ],
    );
  }

  String _movedIn(String warning) => warning.contains(currentL10n.movedPhraseMany) ? currentL10n.movedPhraseMany : kMovedPhrase;

  /// Amber, with DELETE's "moved to the Internet" in red: the one effect that can't be undone.
  Widget _confirmWarning(String warning) => Text.rich(
    TextSpan(
      children: [
        for (final (i, part) in warning.split(_movedIn(warning)).indexed) ...[
          if (i > 0)
            TextSpan(
              text: _movedIn(warning),
              style: const TextStyle(color: kError),
            ),
          TextSpan(text: part),
        ],
      ],
    ),
    key: const Key('confirm_warning'),
    style: const TextStyle(color: kWarn, fontSize: 13),
  );

  Future<void> _info(String title, String message) => showDialog<void>(
    context: context,
    builder: (ctx) => AppAlert(
      title: SlotText(title, style: const TextStyle(color: kHighlight, fontSize: 15)),
      content: SlotText(message, style: const TextStyle(color: kText, fontSize: 13)),
      actions: dialogActions(_helpAnchor, [AppButton(label: context.l10n.buttonOk, onPressed: () => Navigator.pop(ctx))]),
    ),
  );

  /// What a DISABLE or DELETE of [slot] does to anything other than the slot, for its confirmation: the devices pinned
  /// to it, by VPN Fusion's list on stock and VPN Director's rules on Merlin (ID-213, ID-567), those that aren't pinned
  /// when it is the default connection (ID-1302), and the router's own lookups. What can't be read is still warned of.
  Future<String?> _effectsOf(int slot, SlotInfo? info, {required bool deleting}) async {
    List<String>? pinned;
    bool? isDefault;
    try {
      final client = await _spec.connect();
      pinned = await _slotSvc(client).pinnedDeviceNames(slot);
      isDefault = await isDefaultConnection(client, slot);
    } catch (_) {
      // Both stay null, which each warning words as an "any device" or an "if".
    }
    return joinWarnings([
      deleting ? movedDeviceWarning(pinned) : pinnedDeviceWarning(pinned),
      defaultConnectionWarning(isDefault, deleting: deleting),
      routerDnsWarning(slotDns: info?.dns ?? '', routerDns: _slots.routerDotServers, deleting: deleting),
    ]);
  }

  // Slots run side by side, but stock caps how many (vpnc_max_conn); Merlin reports no limit.
  // Counted from interfaces that are actually up, since that is what the router's cap applies to.
  // Shared by MANAGE ENABLE and by the watchdog paths, which bring a tunnel up as a side effect.
  Future<bool> _withinVpnLimit(int slot) async {
    var maxActive = _slots.maxActiveSlots;
    // Read again now, not taken from when the list was loaded: SETTINGS changes it, and coming back
    // from there kept the old limit until the screen was left and entered again (ID-147).
    if (maxActive != null) {
      try {
        maxActive = await _slotSvc(await _spec.connect()).readMaxActiveVpns();
      } catch (_) {
        // keep the value from the last read
      }
    }
    final othersUp = _slots.activeSlots.where((i) => i != slot).length;
    if (maxActive == null || othersUp < maxActive) return true;
    await _info(currentL10n.vpnLimitTitle, currentL10n.vpnLimitBody(othersUp, maxActive, slot));
    return false;
  }

  String get _heading;
  AppDestination get _destination;

  /// The README section for this screen's popups: MANAGE's or WATCHDOG's (ID-993).
  String get _helpAnchor => kDestinationHelp[_destination]!;
  List<Widget> _buttons();

  // ── UI ────────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    // A full screen, not a dialog. Until 418 this was a `Dialog` sitting on top of the connect
    // form it had finished with - a modal says "this is a detour, you will come back", and MANAGE
    // and WATCHDOG are destinations. It also cost the whole viewport: the slot list, the buttons
    // and the spinner shared a card while a spent form filled the space behind it.
    //
    // AppScaffold is what every other destination uses, which is also the fix for the HOME button
    // being inconsistent here - it now sits pinned at the bottom, full width, outside the scroll
    // view, exactly as it does on the device assignment screen.
    // Back is blocked while the router is being changed, as on DEVICE ASSIGNMENT (ID-246).
    return PopScope(
      canPop: !_applying,
      child: Stack(
        children: [
          AppScaffold(
            // 480 is the width the card had. Full width leaves a slot row stranded at the far left of
            // a tablet line; a phone is narrower than the cap, so nothing changes there.
            maxContentWidth: kFormMaxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The heading carries the colour of the menu item that opened this screen (ID-112).
                ScreenHeading(_heading, colour: destinationColour(_destination)),
                const SizedBox(height: 16),
                _slotList(),
                const SizedBox(height: 20),
                ..._buttons(),
              ],
            ),
          ),
          // Covers the HOME button too, which the old overlay did not - it was inside the card. While
          // the router is being changed it says so, as DEVICE ASSIGNMENT does (ID-246).
          if (_processing)
            Positioned.fill(
              child: ColoredBox(
                color: const Color(0x99000000),
                child: Center(child: _applying ? const ApplyingPanel() : const CircularProgressIndicator(color: kHighlight)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _slotList() {
    return Container(
      decoration: BoxDecoration(
        color: kField,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        // Highest slot first, wgc5 down to wgc1 (ID-101). Display order only - nothing reads the
        // list's order. It matches the router's own web interface, which creates wgc5 first, and
        // the advice to make the highest slot the one carrying the router's own DNS: among slots
        // sharing a DNS address the lowest routing table wins, and that is the highest slot.
        children: [
          for (final entry in _slots.slots.entries.toList()..sort((a, b) => b.key.compareTo(a.key)))
            _slotRow(entry.key, entry.value),
        ],
      ),
    );
  }

  Widget _slotRow(int slotNum, SlotInfo info) {
    final desc = info.isEmpty ? currentL10n.emptySlot : info.desc;
    final badges = _slotBadges(slotNum, info);
    return InkWell(
      key: Key('slot_row_$slotNum'),
      onTap: _processing ? null : () => setState(() => _selected = slotNum),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          children: [
            Icon(_selected == slotNum ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: kHighlight, size: 20),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // One line, `wgc1:pia-region_name`, the way every log line and dialog names a slot (ID-035),
                  // all of it in the slot's colour (ID-515); an empty slot says so in grey after its name.
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'wgc$slotNum',
                          style: TextStyle(color: slotColour(slotNum), fontFamily: 'monospace', fontWeight: FontWeight.bold),
                        ),
                        info.isEmpty
                            ? TextSpan(
                                text: ' $desc',
                                style: const TextStyle(color: kMuted, fontSize: 12),
                              )
                            : TextSpan(
                                text: ':${desc.trim()}',
                                style: TextStyle(color: slotColour(slotNum)),
                              ),
                      ],
                    ),
                  ),
                  if (badges.isNotEmpty) ...[const SizedBox(height: 5), Wrap(spacing: 6, runSpacing: 4, children: badges)],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A slot row's badges, none for a slot with nothing to say. A watchdog whose schedule has been
  /// removed still has its settings on the router, so it gets a badge of its own rather than
  /// disappearing.
  List<Widget> _slotBadges(int slotNum, SlotInfo info) {
    // Up AND answered recently is ACTIVE; up with nothing coming back gets said out loud rather than
    // badged the same way (ID-123). An expired PIA registration looks exactly like a healthy tunnel
    // from the link flag alone.
    final isActive = _slots.activeSlots.contains(slotNum);
    final isAnswering = _slots.answeringSlots.contains(slotNum);
    return [
      // Amber for "up, no answer": it is not a healthy tunnel and it is not a stopped one either, and
      // calling it ACTIVE was the old lie (ID-123).
      if (isActive)
        SlotBadge(
          label: isAnswering ? currentL10n.badgeActive : currentL10n.badgeNoAnswer,
          text: isAnswering ? kHighlight : kWarn,
          border: isAnswering ? kHighlight : kWarn,
          bg: isAnswering ? const Color(0xFF0F3D2E) : const Color(0xFF2A1F0E),
        ),
      if (info.killSwitch) SlotBadge(label: currentL10n.badgeKillSwitch, text: kWarn, border: kWarn, bg: const Color(0xFF2A1F0E)),
      if (info.watchdogActive)
        SlotBadge(label: currentL10n.badgeWatchdogActive, text: kHighlight, border: kHighlight, bg: const Color(0xFF0F2E3D)),
      // Shown next to WATCHDOG ACTIVE when the watchdog will send email alerts.
      if (info.watchdogActive && info.emailAlerting)
        SlotBadge(label: currentL10n.badgeEmail, text: kHighlight, border: kHighlight, bg: const Color(0xFF0F2E3D)),
      // Configured but unscheduled: DISABLE keeps the settings, so ENABLE can put the schedule straight
      // back. Muted, not teal - nothing is running.
      if (info.watchdogConfigured && !info.watchdogActive && !info.isEmpty)
        SlotBadge(label: currentL10n.badgeWatchdogPaused, text: kMuted, border: kMuted, bg: const Color(0xFF1F242D)),
    ];
  }

  /// Gated is CREATE or CHANGE; free is REMOVE. A locked user can't build, and can't move a pinned device in DEVICES
  /// either: DELETE is what frees it (Andrew's decision, 2026-12-26).
  ///
  /// An action that is ALREADY null stays null: it is greyed for a reason of its own - nothing to
  /// stop, no slot selected - and turning that into a sales pitch would be answering a question the
  /// user did not ask. The paywall is only ever the answer to a deliberate tap.
  ///
  /// Decided when the button is tapped, not when it is drawn: an unlock or a refund can arrive from the store while this
  /// screen is open, and it isn't redrawn for one (ID-1290).
  VoidCallback? _gated(String pitch, VoidCallback? action) {
    if (action == null) return null;
    return () async {
      if (!_c.isUnlocked && !await Paywall.show(context, _c, pitch: pitch)) return;
      if (!mounted || (!_helpersChecked && !await _helpersReady())) return;
      if (mounted) action();
    };
  }

  late bool _helpersChecked = _spec.helpersChecked;

  /// The check connecting leaves out while the app is locked: whether the helper programs are there, offering what is
  /// missing. False when they aren't, and then the slot list stays with nothing opened.
  ///
  /// [justInstalled] is what an install has just written, so the log can say so once the router is read again, as on connecting.
  Future<bool> _helpersReady({List<String> justInstalled = const []}) async {
    final missing = await _readMissingHelpers();
    if (missing == null || !mounted) return false;
    if (!missing.isEmpty) return _offerMissing(missing);
    if (justInstalled.isNotEmpty) {
      _c.logEntry(currentL10n.installedAll(justInstalled.reduce(currentL10n.listAnd)), isSuccess: true);
    }
    return _helpersChecked = true;
  }

  /// Offers [missing], and looks at the router again when that may have changed it.
  Future<bool> _offerMissing(MissingHelpers missing) async {
    final outcome = await offerHelpers(context, _c, missing, connect: _spec.connect, busy: (on) {
      if (mounted) setState(() => _processing = on);
    });
    if (!mounted) return false;
    return switch (outcome) {
      HelperOutcome.installed => _helpersReady(justInstalled: missing.paths),
      HelperOutcome.askAgain => _helpersReady(),
      HelperOutcome.declined || HelperOutcome.failed => false,
    };
  }

  /// What the router lacks, or null after saying why it couldn't be read.
  Future<MissingHelpers?> _readMissingHelpers() async {
    setState(() => _processing = _reading = true);
    MissingHelpers? missing;
    Object? error;
    try {
      missing = await MissingHelpers.read(_slotSvc(await _spec.connect()), needMailsend: _spec.mode.needsMailsend);
    } catch (e) {
      error = e;
    }
    if (!mounted) return null;
    setState(() => _processing = _reading = false);
    if (error != null) await AppErrors.system(context, _c, plainError(error));
    return missing;
  }

  Widget _btn(String key, String verb, String label, VoidCallback? onTap) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      width: double.infinity,
      // DELETE is the one destructive action in either set; everything else here does something.
      // The verb's colour comes from the shared map (ID-118); a disabled button ignores it.
      child: AppButton(
        keyValue: key,
        label: label,
        role: key == 'slot_delete' ? ButtonRole.destructive : ButtonRole.action,
        colour: slotActionColour(verb),
        onPressed: _processing ? null : onTap,
      ),
    ),
  );
}

class _ManageSlotsState extends _SlotModalState<_ManageSlots> {
  @override
  String get _heading => currentL10n.headingManageConfig;
  @override
  AppDestination get _destination => AppDestination.manageRouter;

  // Region picker that returns the chosen id (or null if dismissed).
  /// Returns the region RECORD, not just its id. `generateConfig` would otherwise fetch the server
  /// list a second time and resolve the id against that - and a region with no WireGuard servers in
  /// the second snapshot is dropped, which failed a CREATE on a region the picker had just offered.
  Future<Region?> _pickRegion() async {
    Region? chosen;
    try {
      final regions = await _spec.piaService.fetchRegions(onProgress: _c.onLog);
      if (!mounted) return null;
      // Today's list failed PIA's signature check and the last one that passed is in use (ID-325).
      final fallback = _spec.piaService.fallbackListDate;
      if (fallback != null) {
        await AppErrors.warning(context, _c, serverListFallbackNotice(fallback));
        if (!mounted) return null;
      }
      await RegionPickerSheet.show(
        context,
        regions: regions,
        helpAnchor: kHelpManage,
        onSelected: (id) => chosen = regions.firstWhere((r) => r.id == id),
      );
    } catch (e) {
      if (mounted) await AppErrors.system(context, _c, currentL10n.loadRegionsFailedSlot(plainError(e)));
    }
    return chosen;
  }

  // ── Manage-mode actions ──────────────────────────────────────────────────────────
  Future<void> _create() async {
    final slot = _selected;
    final info = _slots.slots[slot]!;
    if (!info.isEmpty && !await _confirmOverwrite(slot, info)) return;
    final region = await _pickRegion();
    if (region == null) return;
    final regionId = region.id;
    final generated = await _generateWithLogin(region);
    if (generated == null) return;

    var stopped = false;
    final created = await _runSlot((svc) async {
      stopped = await svc.createConfigToSlot(slot: slot, config: generated, regionId: regionId);
    });
    // Only on success. This used to fire whatever happened, so a failed generate was followed by
    // "wgc5 has been created" over the top of the error saying it had not been.
    if (created && mounted) {
      await _info(currentL10n.slotCreatedTitle, stopped ? currentL10n.slotCreatedStopped(slot) : currentL10n.slotCreated(slot));
    }
  }

  /// The title names what is being overwritten - wgcN:region - so the body does not have to say it
  /// a second time (ID-113). The same shape the watchdog and the delete prompts use.
  Future<bool> _confirmOverwrite(int slot, SlotInfo info) {
    // The service stops a running tunnel before it writes (createConfigToSlot); say so up front.
    final running = info.enabled || _slots.activeSlots.contains(slot);
    // The profile survives an overwrite, so its index 6 does too, and so does every pin naming it.
    // Those devices follow the new region without being asked.
    final message = [
      currentL10n.overwriteBody,
      if (running) currentL10n.overwriteStopped,
      if (isStockFirmware) running ? currentL10n.overwritePinsLater : currentL10n.overwritePinsNow,
    ].join('\n\n');
    return _confirm(currentL10n.overwriteTitle(slotLabel(slot, info.desc)), message: message);
  }

  /// The PIA login, then the config, or null when the user backed out.
  ///
  /// Generated while the credentials dialog is still open, so the PIA login is proven before it
  /// closes: a refusal is shown there, where it can be corrected, and a login that worked is
  /// offered to the password manager, as STANDALONE does (ID-286). The dialog's autofill context
  /// is cancelled when it closes, so the offer could never be made afterwards.
  Future<String?> _generateWithLogin(Region region) async {
    String? config;
    final creds = await _piaCredsDialog(
      submit: (user, pass, dns) async {
        _c.logEntry(currentL10n.generatingFor(region.id));
        try {
          config = await _spec.piaService.generateConfig(
            region: region.id,
            selected: region,
            username: user,
            password: pass,
            dns: dns,
            onProgress: _c.onLog,
          );
          return null;
        } catch (e) {
          final msg = plainError(e);
          _c.logEntry(msg, isError: true);
          return msg;
        }
      },
    );
    return creds == null ? null : config;
  }

  Future<void> _enableManage() async {
    final slot = _selected;
    // Settings but no schedule is the paused state DISABLE leaves behind, so ENABLE puts the
    // schedule back with the tunnel (ID-095). A slot with no watchdog settings has nothing to
    // resume, and neither has one whose watchdog is already scheduled.
    final resumeWatchdog = (_selectedInfo?.watchdogConfigured ?? false) && !(_selectedInfo?.watchdogActive ?? false);

    // 1) Concurrency gate FIRST. It needs no router round trip, so refusing here spares the user
    //    a ping-target prompt for an enable that was never going to happen.
    if (!await _withinVpnLimit(slot)) return;
    if (!mounted) return;

    // 2) Read stored ping targets (brief processing window).
    final stored = await _readPingTargets(slot);
    if (stored == null) return;
    var (primary, secondary) = stored;
    final haveTargets = primary.isNotEmpty && secondary.isNotEmpty;

    // 3) Prompt for targets if none are stored (spinner is off while the prompt is open).
    if (!haveTargets) {
      final targets = await _promptPingTargets(primary.isEmpty ? '8.8.8.8' : primary, secondary.isEmpty ? '1.1.1.1' : secondary);
      if (targets == null) return;
      (primary, secondary) = targets;
    }

    // 4) Write targets if prompted, then enable with the connectivity check. Other slots are left
    //    running - they no longer have to be torn down first.
    setState(() => _processing = true);
    final error = await _enable(slot, (primary, secondary), writeTargets: !haveTargets, resumeWatchdog: resumeWatchdog);
    await _refresh();
    if (mounted) setState(() => _processing = false);
    if (error != null && mounted) await _reportEnableFailure(error);
  }

  /// Writes the targets when they were just chosen, enables the slot with its connectivity check, and
  /// puts a paused watchdog back. Returns what failed, or null.
  Future<Object?> _enable(int slot, (String, String) targets, {required bool writeTargets, required bool resumeWatchdog}) async {
    final (primary, secondary) = targets;
    try {
      final client = await _spec.connect();
      final svc = _slotSvc(client);
      if (writeTargets) await svc.writeWatchdogPingTargets(slot, primary, secondary);
      await svc.enableSlot(slot, primaryIp: primary, secondaryIp: secondary);
      // After the tunnel is up: a schedule put back on a tunnel that failed its check would start
      // by rebuilding what the app has just reverted.
      if (resumeWatchdog) await _wdSvc(client).enableWatchdog(slot);
      return null;
    } catch (e) {
      return e;
    }
  }

  /// The slot's stored check targets, empty when it has none, or null when they could not be read,
  /// which has been reported.
  Future<(String, String)?> _readPingTargets(int slot) async {
    setState(() => _processing = true);
    Object? readError;
    (String, String)? targets;
    try {
      final client = await _spec.connect();
      targets = await _slotSvc(client).readWatchdogPingTargets(slot);
    } catch (e) {
      readError = e;
    }
    if (mounted) setState(() => _processing = false);
    if (readError != null) {
      if (mounted) await AppErrors.system(context, _c, plainError(readError));
      return null;
    }
    return targets;
  }

  /// A tunnel that came up and was never answered, or one that never came up at all, is almost
  /// always a PIA registration that has gone stale - and rebuilding it is the fix. Offer it here
  /// rather than describing it and leaving the user to work out which button that is (ID-094).
  Future<void> _reportEnableFailure(Object error) async {
    final message = plainError(error);
    // Matched on the error's own text, which stays English.
    if (looksLikeStaleConfig('$error')) {
      final rebuild = await AppErrors.systemWithAction(context, _c, message, actionLabel: currentL10n.buttonRecreate, detail: kStaleConfigHint);
      if (rebuild && mounted) await _create();
      return;
    }
    await AppErrors.system(context, _c, message, detail: kStaleConfigHint);
  }

  // Asks first, as DELETE does and as the watchdog screen's DISABLE does. It used to take a tunnel down,
  // and any watchdog running on it, on a single tap - the one action in either set that did not ask.
  Future<void> _disableManage() async {
    final slot = _selected;
    final info = _selectedInfo;
    final wdActive = info?.watchdogActive ?? false;
    final effects = await _effectsOf(slot, info, deleting: false);
    final ok = await _confirm(
      currentL10n.disableVpnTitle(slotLabel(slot, info?.desc ?? '')),
      message: wdActive ? currentL10n.disableVpnWatchdog : currentL10n.disableVpnPlain,
      warning: effects,
      confirmLabel: currentL10n.buttonDisable,
    );
    if (!ok) return;
    var wentDown = true;
    await _runSlot((svc) async {
      // PAUSE, not remove (ID-095). `stopWatchdog` tears down the schedule, the script and the
      // settings, which is DELETE's job - and on the last watchdog it takes the PIA credentials
      // with it, leaving nothing for an ENABLE to restore.
      // Only once the guard is known to hold every pinned device: a DISABLE that stops there leaves
      // the tunnel up, and its watchdog with it (ID-931).
      wentDown = await svc.disableSlot(slot, onceHeld: wdActive ? () => _wdSvc(svc.client).disableWatchdog(slot) : null);
    });
    // The router took the setting and the interface stayed up, so the refresh behind this dialog
    // badges the slot as still running. Saying nothing would leave that reading as a tap that did
    // not work, rather than as what it is (ID-124).
    if (!wentDown && mounted) {
      await AppErrors.system(
        context,
        _c,
        currentL10n.stillUp(slot),
        detail: currentL10n.stillUpDetail,
      );
    }
  }

  Future<void> _editManage() async {
    final slot = _selected;
    final params = await _readSlotParams(slot);
    if (params == null || !mounted) return;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => SlotParamsEditor(
        slot: slot,
        initial: params,
        desc: _slots.slots[slot]?.desc ?? '',
        routerDotServers: _slots.routerDotServers,
        watchdogDohServers: _slots.watchdogDohServers,
        confirmSave: () => _confirmSaveRestart(slot),
        onSave: (editable) => _saveSlotParams(slot, editable),
      ),
    );
    if (saved == true) await _refresh();
  }

  /// The slot's settings for EDIT, or null when they could not be read, which has been reported.
  Future<Map<String, String>?> _readSlotParams(int slot) async {
    Map<String, String>? params;
    setState(() => _processing = true);
    Object? error;
    try {
      final client = await _spec.connect();
      params = await _slotSvc(client).readSlotParams(slot);
    } catch (e) {
      error = e;
    } finally {
      if (mounted) setState(() => _processing = false);
    }
    if (error != null && mounted) await AppErrors.system(context, _c, plainError(error));
    return params;
  }

  /// EDIT's SAVE, for a running tunnel: it keeps its old settings until it is restarted, which MAN-11
  /// found the hard way on 2026-09-19. So SAVE restarts it, and says so first (ID-203). The editor
  /// asks this before it shows that it is saving (ID-611). True for a slot that isn't running.
  Future<bool> _confirmSaveRestart(int slot) async {
    if (!_slots.activeSlots.contains(slot)) return true;
    return _confirm(
      currentL10n.saveRestartTitle(slotLabel(slot, _slots.slots[slot]?.desc ?? '')),
      message: currentL10n.saveRestartBody(slot),
      confirmLabel: currentL10n.buttonSave,
    );
  }

  /// EDIT's SAVE, once agreed ([_confirmSaveRestart]): the values, then the restart a running slot needs.
  Future<bool> _saveSlotParams(int slot, Map<String, String> editable) async {
    final running = _slots.activeSlots.contains(slot);
    if (!await _runSlot((svc) => svc.writeSlotParams(slot, editable))) return false;
    // Saved either way from here: a restart that fails is reported, and the editor closes.
    if (running) await _runSlot((svc) => svc.restartSlot(slot));
    return true;
  }

  Future<void> _deleteManage() async {
    final slot = _selected;
    final info = _selectedInfo;
    final wdActive = info?.watchdogActive ?? false;
    // Names both, because it removes both: the watchdog's script, schedule and settings go with
    // the slot, and neither comes back from an ENABLE afterwards (ID-095).
    final hasWatchdog = wdActive || (info?.watchdogConfigured ?? false);
    final effects = await _effectsOf(slot, info, deleting: true);
    final ok = await _confirm(
      currentL10n.deleteVpnTitle(slotLabel(slot, info?.desc ?? '')),
      message: hasWatchdog ? currentL10n.deleteVpnWatchdog : currentL10n.deleteVpnPlain,
      warning: effects,
      confirmLabel: currentL10n.buttonDelete,
      destructive: true,
    );
    if (!ok) return;
    await _runSlot((svc) async {
      // stopWatchdog, not disableWatchdog: DELETE is the path that takes the script and the
      // settings away too. Run for a PAUSED watchdog as well, or MANAGE DELETE leaves the script
      // and the SMTP password on the router (ID-066).
      await svc.deleteSlot(slot, onceHeld: hasWatchdog ? () => _wdSvc(svc.client).stopWatchdog(slot) : null);
    });
  }

  // ── Sub-dialogs ─────────────────────────────────────────────────────────────────
  // PIA username/password/DNS form (prefilled from session) for CREATE.
  //
  // [submit] runs on CONTINUE with the dialog still open, and returns an error to show in it, or
  // null to close it.
  Future<(String, String, String)?> _piaCredsDialog({
    required Future<String?> Function(String user, String pass, String dns) submit,
  }) async {
    final result = await showDialog<(String, String, String)?>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _PiaCredsDialog(
        submit: submit,
        initialUsername: _c.piaUsername,
        initialPassword: _c.piaPassword,
        initialDns: _c.dns,
        routerDotServers: _slots.routerDotServers,
        watchdogDohServers: _slots.watchdogDohServers,
      ),
    );
    if (result != null) {
      _c.piaUsername = result.$1;
      _c.piaPassword = result.$2;
      _c.dns = result.$3;
      return result;
    }
    return null;
  }

  // Editable primary/secondary ping targets for the manage ENABLE check.
  Future<(String, String)?> _promptPingTargets(String primary, String secondary) async {
    return await showDialog<(String, String)?>(
      context: context,
      builder: (ctx) => _PingTargetsDialog(primary: primary, secondary: secondary),
    );
  }

  @override
  List<Widget> _buttons() {
    final info = _selectedInfo;
    final hasDesc = info != null && !info.isEmpty;
    final enabled = info?.enabled ?? false;
    // There is something to stop if the flag says so OR the interface is up. The two can disagree,
    // and gating on the flag alone would strand a user with a running tunnel and a greyed DISABLE.
    final stoppable = enabled || (info != null && _slots.activeSlots.contains(info.index));
    return [
      _btn('slot_create', 'CREATE', currentL10n.buttonCreate, _gated(Pitch.create, info == null ? null : _create)),
      // ENABLE is greyed when the slot is already active (only one interface active at a time).
      _btn('slot_enable', 'ENABLE', currentL10n.buttonEnable, _gated(Pitch.enable, (hasDesc && !enabled) ? _enableManage : null)),
      _btn('slot_edit', 'EDIT', currentL10n.buttonEdit, _gated(Pitch.edit, hasDesc ? _editManage : null)),
      // DISABLE and DELETE are free even without the entitlement. Greyed once the slot is down -
      // nothing left to stop.
      _btn('slot_disable', 'DISABLE', currentL10n.buttonDisable, (hasDesc && stoppable) ? _disableManage : null),
      _btn('slot_delete', 'DELETE', currentL10n.buttonDelete, hasDesc ? _deleteManage : null),
    ];
  }
}

class _WatchdogSlotsState extends _SlotModalState<_WatchdogSlots> {
  @override
  String get _heading => currentL10n.headingWatchdogConfig;
  @override
  AppDestination get _destination => AppDestination.watchdog;

  // ── Watchdog-mode actions ────────────────────────────────────────────────────────
  // CREATE/EDIT: the dialog both creates (region pick on an empty slot) and updates, and its SAVE
  // deploys via RouterWatchdog.deployWatchdog — there is no separate enable step.
  Future<void> _editWatchdog() async {
    final slot = _selected;
    // Deploying brings the slot's tunnel up, so it counts against the same limit ENABLE does.
    // Checked before the dialog, so the user is not made to fill it in for nothing.
    if (!(_slots.activeSlots.contains(slot)) && !await _withinVpnLimit(slot)) return;
    if (!mounted) return;
    // Pushed as a page for the same reason the slot list is (418), and with more at stake: it is a
    // long form, and as a card its height was wrong twice over, leaving SAVE and its spinner below
    // a fold that would not scroll. The route name matches the screen underneath so the drawer
    // keeps highlighting WATCHDOG.
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: RouteSettings(name: AppDestination.watchdog.routeName),
        builder: (ctx) => WatchdogDialog(
          slotIndex: slot,
          regionDesc: _slots.slots[slot]?.desc ?? '',
          slotIsEmpty: _slots.slots[slot]?.isEmpty ?? true,
          controller: _c,
          piaUsername: _c.piaUsername,
          piaPassword: _c.piaPassword,
          connect: _spec.connect,
          piaService: _spec.piaService,
          serviceFactory: _spec.watchdogServiceFactory,
          routerDotServers: _slots.routerDotServers,
          // The other slots' only: this slot's own is on the form, and its picker says when it clashes.
          otherWatchdogDohServers: {
            for (final e in _slots.watchdogDohServers.entries)
              if (e.key != slot) e.key: e.value,
          },
          otherSlotDns: {
            for (final s in _slots.slots.values)
              if (s.index != slot && !s.isEmpty) s.index: s.dns,
          },
        ),
      ),
    );
    await _refresh();
  }

  // DISABLE: stop supervising, keep the settings. Only the cron entries go, so ENABLE can put
  // the schedule straight back without asking for the configuration again.
  Future<void> _disableWatchdog() async {
    final slot = _selected;
    final ok = await _confirm(
      currentL10n.disableWatchdogTitle(slot),
      message: currentL10n.disableWatchdogBody,
      confirmLabel: currentL10n.buttonDisable,
    );
    if (!ok) return;
    await _runSlot((svc) => _wdSvc(svc.client).disableWatchdog(slot));
  }

  // ENABLE: re-add the cron entries from the settings already in NVRAM.
  Future<void> _enableWatchdog() async {
    final slot = _selected;
    await _runSlot((svc) => _wdSvc(svc.client).enableWatchdog(slot));
  }

  Future<void> _deleteWatchdog() async {
    // Taken before the wait, so a row tapped during it can't change which tunnel is named (ID-1181).
    final slot = _selected;
    final info = _selectedInfo;
    // "and VPN": DELETE here tears down the underlying slot too, which the old wording buried.
    final effects = await _effectsOf(slot, info, deleting: true);
    final ok = await _confirm(
      currentL10n.deleteWatchdogTitle(slotLabel(slot, info?.desc ?? '')),
      warning: effects,
      confirmLabel: currentL10n.buttonDelete,
      destructive: true,
    );
    if (!ok) return;
    setState(() => _processing = true);
    Object? error;
    try {
      final client = await _spec.connect();
      await _slotSvc(client).deleteSlot(slot, onceHeld: () => _wdSvc(client).stopWatchdog(slot));
    } catch (e) {
      error = e;
    }
    await _refresh();
    if (mounted) setState(() => _processing = false);
    if (error != null && mounted) await AppErrors.system(context, _c, plainError(error));
  }

  Future<void> _viewWatchdogLog() async {
    _reading = true;
    final slot = _selected;
    String? log;
    setState(() => _processing = true);
    Object? error;
    try {
      final client = await _spec.connect();
      log = await _wdSvc(client).getWatchdogLog(slot);
    } catch (e) {
      error = e;
    } finally {
      if (mounted) setState(() => _processing = _reading = false);
    }
    if (error != null && mounted) await AppErrors.system(context, _c, plainError(error));
    if (log == null || !mounted) return;
    final logText = log;
    // A PAGE, not a dialog. Reported 2026-09-10: selecting the whole log put Android's own
    // "Copy / Share" toolbar directly over the action row at the bottom of the card, and a tap
    // meant for Copy landed on CLEAR. A full screen gives the text room to be selected without
    // the selection's toolbar and the app's buttons competing for the same 48 pixels.
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: RouteSettings(name: AppDestination.watchdog.routeName),
        builder: (ctx) => _WatchdogLogScreen(
          slot: slot,
          desc: _slots.slots[slot]?.desc ?? '',
          text: logText,
          // Not a secret: copying a log must not arm the 60s auto-clear, which would count down on
          // the config screen and then wipe the log the user has just copied.
          onCopy: (text) => copyScrubbedLog(context, _c, text, helpAnchor: kHelpWatchdog),
          onClear: () => _clearWatchdogLog(slot),
          // The log is read once on entry; REFRESH reads it again without leaving the screen (ID-211).
          onRefresh: () async {
            return _wdSvc(await _spec.connect()).getWatchdogLog(slot);
          },
          controller: _c,
        ),
      ),
    );
  }

  Future<void> _clearWatchdogLog(int slot) async {
    setState(() => _processing = true);
    Object? error;
    try {
      await _wdSvc(await _spec.connect()).clearWatchdogLog(slot);
    } catch (e) {
      error = e;
    } finally {
      if (mounted) setState(() => _processing = false);
    }
    if (error != null && mounted) {
      await AppErrors.system(context, _c, plainError(error));
    } else {
      _c.logEntry(currentL10n.watchdogLogCleared(slot), isSuccess: true);
    }
  }

  /// Watchdog mode: CREATE/EDIT creates-or-updates and deploys, so it is live for an empty slot too;
  /// DELETE and VIEW LOG still require a non-empty slot (spec round-2).
  ///
  /// ENABLE / DISABLE act on the SCHEDULE, not the tunnel: DISABLE drops the cron entries and keeps
  /// the settings, so ENABLE only lights up for a slot that has settings but no schedule.
  @override
  List<Widget> _buttons() {
    final info = _selectedInfo;
    final hasDesc = info != null && !info.isEmpty;
    final wdActive = info?.watchdogActive ?? false;
    final wdConfigured = info?.watchdogConfigured ?? false;
    return [
      _btn('slot_edit', 'CREATE/EDIT', currentL10n.buttonCreateEdit, _gated(Pitch.watchdog, info != null ? _editWatchdog : null)),
      _btn(
        'slot_wd_enable',
        'ENABLE',
        currentL10n.buttonEnable,
        _gated(Pitch.watchdogEnable, (hasDesc && wdConfigured && !wdActive) ? _enableWatchdog : null),
      ),
      // Stopping and removing stay free: never trap a script on someone's router behind a purchase.
      _btn('slot_wd_disable', 'DISABLE', currentL10n.buttonDisable, (hasDesc && wdActive) ? _disableWatchdog : null),
      _btn('slot_delete', 'DELETE', currentL10n.buttonDelete, hasDesc ? _deleteWatchdog : null),
      // Configured is enough: /tmp/watchdog_wgcN.log outlives the schedule, and the log of the
      // run that prompted a DISABLE is exactly what you want to read afterwards.
      _btn('slot_view_log', 'VIEW ROUTER WATCHDOG LOG', currentL10n.buttonViewWatchdogLog, (hasDesc && (wdActive || wdConfigured)) ? _viewWatchdogLog : null),
    ];
  }
}

class _PiaCredsDialog extends StatefulWidget {
  final String initialUsername;
  final String initialPassword;
  final String initialDns;

  /// The router's own encrypted-DNS servers, so the DNS field can say when the two overlap (ID-005).
  final Set<String> routerDotServers;

  /// Each slot's watchdog's encrypted-DNS addresses, for the DNS field's other note (ID-609).
  final Map<int, Set<String>> watchdogDohServers;

  final Future<String?> Function(String user, String pass, String dns) submit;

  const _PiaCredsDialog({
    required this.submit,
    required this.initialUsername,
    required this.initialPassword,
    required this.initialDns,
    this.routerDotServers = const {},
    this.watchdogDohServers = const {},
  });

  @override
  State<_PiaCredsDialog> createState() => _PiaCredsDialogState();
}

class _PiaCredsDialogState extends State<_PiaCredsDialog> {
  late final TextEditingController _userCtrl = TextEditingController(text: widget.initialUsername);
  late final TextEditingController _passCtrl = TextEditingController(text: widget.initialPassword);
  late final TextEditingController _dnsCtrl = TextEditingController(text: widget.initialDns);
  bool _visible = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _dnsCtrl.dispose();
    super.dispose();
  }

  Future<void> _onContinue() async {
    final username = _userCtrl.text.trim();
    final password = _passCtrl.text.trim();
    final dns = _dnsCtrl.text.trim();
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = currentL10n.piaBothRequired);
      return;
    }
    // Blank takes the default servers; anything typed has to be one or two addresses (ID-237).
    if (checkIpv4List(dns, field: currentL10n.fieldDnsServers, required: false) case final e?) {
      setState(() => _error = e);
      return;
    }
    // iOS offers to save a login only when its fields leave the screen, and Flutter's iOS engine puts
    // a still-focused field's view straight back after the save request, so let go of the keyboard
    // while PIA is asked. The autofill context survives it (ID-441).
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.submit(username, password, dns);
    if (!mounted) return;
    if (failure != null) {
      setState(() {
        _busy = false;
        _error = failure;
      });
      return;
    }
    // PIA accepted the login: offer it to the password manager before the dialog, and with it the
    // autofill context, goes (ID-286).
    TextInput.finishAutofillContext();
    Navigator.of(context).pop((username, password, dns));
  }

  @override
  Widget build(BuildContext context) {
    // A Dialog with its own scroll view rather than an AlertDialog: an AlertDialog puts its content
    // in a Flexible, and inside the app chrome - where the Scaffold has already taken the
    // keyboard's height off the body - that Flexible collapses to zero and the fields spill out of
    // the card. Same structure as SlotParamsEditor, which lays out correctly there.
    return _FormDialog(
      helpAnchor: kHelpManage,
      title: currentL10n.piaCredsTitle,
      fields: [
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PiaUsernameField(controller: _userCtrl),
              const SizedBox(height: 10),
              PiaPasswordField(controller: _passCtrl, visible: _visible, onToggle: () => setState(() => _visible = !_visible)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // These servers become the slot's, and stock sends an assigned device to the first one only.
        DnsField(
          controller: _dnsCtrl,
          firstServerNote: isStockFirmware,
          routerDotServers: widget.routerDotServers,
          watchdogDohServers: widget.watchdogDohServers,
        ),
        if (_busy) ...[
          const SizedBox(height: 14),
          const LinearProgressIndicator(key: Key('pia_creds_busy'), color: kHighlight, backgroundColor: kBorder),
          const SizedBox(height: 6),
          Text(context.l10n.piaChecking, style: const TextStyle(color: kMuted, fontSize: 12)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(
            _error!,
            key: const Key('pia_creds_error'),
            style: const TextStyle(color: kError, fontSize: 12),
          ),
        ],
      ],
      confirmLabel: context.l10n.buttonContinue,
      onConfirm: _busy ? null : _onContinue,
      cancelEnabled: !_busy,
    );
  }
}

class _PingTargetsDialog extends StatefulWidget {
  final String primary;
  final String secondary;

  const _PingTargetsDialog({required this.primary, required this.secondary});

  @override
  State<_PingTargetsDialog> createState() => _PingTargetsDialogState();
}

class _PingTargetsDialogState extends State<_PingTargetsDialog> {
  late final TextEditingController _primaryCtrl = TextEditingController(text: widget.primary);
  late final TextEditingController _secondaryCtrl = TextEditingController(text: widget.secondary);
  String? _error;

  @override
  void dispose() {
    _primaryCtrl.dispose();
    _secondaryCtrl.dispose();
    super.dispose();
  }

  void _onEnable() {
    // The watchdog reads these same two values, and one it cannot ping made it decide the WAN was
    // down and never repair anything (ID-237).
    final errors = [
      ?checkIpv4(_primaryCtrl.text, field: currentL10n.primaryPing),
      ?checkIpv4(_secondaryCtrl.text, field: currentL10n.secondaryPing),
    ];
    if (errors.isNotEmpty) {
      setState(() => _error = errors.join('\n'));
      return;
    }
    Navigator.of(context).pop((_primaryCtrl.text.trim(), _secondaryCtrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return _FormDialog(
      helpAnchor: kHelpManage, // MANAGE's ENABLE is what asks for these (ID-993)
      title: context.l10n.pingTargetsTitle,
      fields: [
        TextField(
          enableIMEPersonalizedLearning: false,
          autocorrect: false,
          enableSuggestions: false,
          key: const Key('enable_primary_ip'),
          controller: _primaryCtrl,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: kText, fontFamily: 'monospace'),
          decoration: InputDecoration(labelText: context.l10n.primaryPing),
        ),
        const SizedBox(height: 10),
        TextField(
          enableIMEPersonalizedLearning: false,
          autocorrect: false,
          enableSuggestions: false,
          key: const Key('enable_secondary_ip'),
          controller: _secondaryCtrl,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: kText, fontFamily: 'monospace'),
          decoration: InputDecoration(labelText: context.l10n.secondaryPing),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            key: const Key('enable_targets_error'),
            style: const TextStyle(color: kError, fontSize: 12),
          ),
        ],
      ],
      confirmLabel: context.l10n.buttonEnable,
      onConfirm: _onEnable,
    );
  }
}

/// A dialog holding a form, laid out so the on-screen keyboard cannot squash it.
///
/// Deliberately NOT an `AlertDialog`: that puts its content in a `Flexible`, and inside the app
/// chrome - where the Scaffold has already taken the keyboard's height off the body - the Flexible
/// collapses to zero height and the fields spill out of the card, leaving only the buttons visible.
/// This is the structure `SlotParamsEditor` uses, which lays out correctly in both places.
class _FormDialog extends StatelessWidget {
  final String title;
  final List<Widget> fields;
  final String confirmLabel;
  final VoidCallback? onConfirm;
  final bool cancelEnabled;

  /// The README section HELP opens (ID-739).
  final String helpAnchor;
  const _FormDialog({
    required this.title,
    required this.fields,
    required this.confirmLabel,
    required this.onConfirm,
    required this.helpAnchor,
    this.cancelEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return FormCard(
      children: [
        SlotText(title, style: const TextStyle(color: kHighlight, fontSize: 14)),
        const SizedBox(height: 16),
        ...fields,
        const SizedBox(height: 16),
        dialogButtons(helpAnchor, [
          AppButton(
            label: context.l10n.buttonCancel,
            role: ButtonRole.dismiss,
            onPressed: cancelEnabled ? () => Navigator.pop(context, null) : null,
          ),
          AppButton(label: confirmLabel, onPressed: onConfirm),
        ]),
      ],
    );
  }
}

/// The colour of one line of the watchdog's own log (ID-117, ID-158).
///
/// The same scheme as ROUTER LOG, where these lines also appear: lavender for the watchdog, and red
/// for a fault by ROUTER LOG's own rule, so a line is red on both screens or on neither. One
/// addition, teal for a rebuild that worked, because that is what someone opens this screen to find.
///
/// It used to have a scheme of its own: amber for the steps of a rebuild, which everywhere else in
/// this app means a warning, and red for "Not connected yet", which is what a first deploy says
/// before its tunnel has come up.
Color watchdogLogLineColour(String line) => switch (watchdogLogTone(line)) {
      WatchdogLogTone.error => kError,
      WatchdogLogTone.success => kHighlight,
      WatchdogLogTone.normal => kWatchdogText,
    };

/// The watchdog log, full screen.
///
/// A dialog until 423. Selecting the whole log put Android's own "Copy / Share" toolbar directly
/// over the action row at the bottom of the card, and a tap meant for Copy landed on CLEAR
/// (reported 2026-09-10). A full screen gives the text room to be selected without the selection's
/// toolbar and the app's buttons competing for the same 48 pixels.
class _WatchdogLogScreen extends StatefulWidget {
  const _WatchdogLogScreen({
    required this.slot,
    required this.desc,
    required this.text,
    required this.onCopy,
    required this.onClear,
    required this.onRefresh,
    required this.controller,
  });

  final int slot;

  /// The slot's region, so the heading reads wgc1:aus_melbourne rather than a bare wgc1.
  final String desc;
  final String text;
  final Future<void> Function(String text) onCopy;
  final Future<void> Function() onClear;

  /// Reads the log again; the text to show. Throws when the router cannot be read.
  final Future<String> Function() onRefresh;
  final SessionController controller;

  @override
  State<_WatchdogLogScreen> createState() => _WatchdogLogScreenState();
}

class _WatchdogLogScreenState extends State<_WatchdogLogScreen> {
  final _scroll = ScrollController();

  late String text = widget.text;
  late List<LogChunk> _chunks = _chunked(widget.text);
  final _selection = LineJoiningSelectionDelegate();

  /// Lines a block, as APP LOG's are cut.
  static const int _blockLines = 200;

  static List<LogChunk> _chunked(String log) {
    if (log.isEmpty) return const [];
    return logBlocks(log.split('\n'), _blockLines, _logLine);
  }

  static LogLine _logLine(String line) {
    final (kind, icon) = switch (watchdogLogTone(line)) {
      WatchdogLogTone.error => (LogKind.error, Icons.error_outline),
      WatchdogLogTone.success => (LogKind.success, null),
      WatchdogLogTone.normal => (LogKind.routine, null),
    };
    return LogLine(line, kind, colour: watchdogLogLineColour(line), icon: icon);
  }
  bool _refreshing = false;
  int _reload = 0;

  int get slot => widget.slot;
  String get label => slotLabel(widget.slot, widget.desc);
  Future<void> Function() get onClear => widget.onClear;

  @override
  void initState() {
    super.initState();
    _toNewest();
  }

  /// The newest entry is the reason this screen was opened, or refreshed. After the layout, so the
  /// extent is real; the log is a single text block, so one jump is enough.
  void _toNewest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      final fresh = await widget.onRefresh();
      if (!mounted) return;
      setState(() {
        text = fresh;
        _chunks = _chunked(fresh);
        _reload++;
      });
      _toNewest();
    } catch (e) {
      if (mounted) {
        await AppErrors.system(
          context,
          widget.controller,
          currentL10n.readWatchdogLogFailed(plainError(e)),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _selection.dispose();
    super.dispose();
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AppAlert(
            title: SlotText(context.l10n.clearWatchdogLogTitle(label), style: const TextStyle(color: kText, fontSize: 15)),
            content: Text(leftToRight(context.l10n.clearWatchdogLogBody(slot)), style: const TextStyle(color: kMuted, fontSize: 13)),
            actions: dialogActions(kHelpWatchdog, [
              AppButton(label: context.l10n.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(ctx, false)),
              AppButton(
                keyValue: 'watchdog_log_clear_confirm',
                label: context.l10n.buttonClear,
                role: ButtonRole.destructive,
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ]),
          ),
        ) ??
        false;
    if (!ok || !context.mounted) return;
    Navigator.pop(context);
    await onClear();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kBg,
      child: Column(
        children: [
          // Laid out exactly as the app log and the router log are: padded like them, with the text
          // STRETCHED across the width. It was neither. A SelectableText in a plain Column is centred, so on a
          // tablet the lines sat in a narrow strip with a wide empty seam either side.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: LogFrame(
                title: ScreenHeading(context.l10n.watchdogLogTitle, colour: kWatchdogColour),
                subtitle: label,
                kinds: kWatchdogLogKinds,
                chunks: _chunks,
                reload: _reload,
                scroll: _scroll,
                helpAnchor: kHelpWatchdog,
                // Room below the last line for Android's selection toolbar to land on. It is placed relative to the
                // selection rather than the layout, so this helps rather than fixes - the in-app COPY below is what
                // makes the system toolbar unnecessary.
                bottomPadding: 72,
                saving: LogSaving(
                  prefix: 'watchdog-log_$label',
                  text: () => text,
                  logged: (where) => currentL10n.logDownloadedWatchdog(label, where),
                ),
                empty: _chunks.isEmpty
                    ? Align(
                        alignment: AlignmentDirectional.topStart,
                        child: Text(context.l10n.watchdogLogEmpty, style: const TextStyle(color: kWatchdogText, fontSize: 11)),
                      )
                    : null,
                // Across the width: it was a narrow centred strip on a tablet.
                content: (marks) => SizedBox(
                  key: const Key('watchdog_log_text'),
                  width: double.infinity,
                  child: SelectionArea(
                    child: SelectionContainer(
                      delegate: _selection,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final (i, chunk) in _chunks.indexed)
                          chunk.text(LogLook(size: marks.size, direction: TextDirection.ltr), hits: marks.of(i), present: marks.presentIn(i)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: LogButtonRow(
              children: [
                LogButton(keyValue: 'watchdog_log_copy', label: context.l10n.buttonCopy, onPressed: _chunks.isEmpty ? null : () => widget.onCopy(text)),
                LogButton(
                  keyValue: 'watchdog_log_refresh',
                  label: context.l10n.buttonRefresh,
                  busy: _refreshing,
                  onPressed: _refreshing ? null : _refresh,
                ),
                LogButton(
                  keyValue: 'watchdog_log_clear',
                  label: context.l10n.buttonClear,
                  destructive: true,
                  onPressed: () => _confirmClear(context),
                ),
                LogButton(keyValue: 'watchdog_log_close', label: context.l10n.buttonClose, onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
