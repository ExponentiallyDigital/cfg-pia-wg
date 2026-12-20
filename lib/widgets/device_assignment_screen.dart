// widgets/device_assignment_screen.dart - which LAN device goes through which tunnel.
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
// Design in `.claude/plans/plan_vpn_device_assignments.md` section 2.5. Two things about it are
// not obvious and both come from measurement rather than taste:
//
//   - The DEFAULT CONNECTION sits at the top with an explanation, because ARCHITECTURE.md "vpnc_dev_policy_list - the assignment"
//     makes it the setting that decides whether a dropped tunnel leaks or fails closed, and no
//     user would guess that from a list of devices.
//   - Changes are STAGED and applied together. One service call for N changes, and one
//     confirmation can carry every consequence rather than repeating it per row.
import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import 'app_button.dart';

import '../app_colors.dart';
import '../device_assignment.dart';
import '../device_assignment_service.dart';
import '../device_delete.dart' show DeviceDeleteException;
import '../device_liveness.dart';
import '../fail_closed_guard.dart' show GuardIncompleteException;
import '../firmware.dart';
import '../merlin_vpn_director.dart'
    show ForeignRule, RuleAction, VpnDirectorRule, applyRuleActions, foreignRules, indexForSlot, overridesOfPins, parseVpnDirectorRules, slotForIndex;
import '../router_slot_service.dart';
import '../router_session.dart' show routerConnectMessage;
import '../session_controller.dart';
import 'paywall.dart';
import 'app_scaffold.dart';
import 'applying_panel.dart';
import 'common_fields.dart';
import 'error_presenter.dart';
import 'slot_text.dart';
import '../help_anchors.dart';
import 'help_button.dart';

/// What DEVICES calls the router's default route, the one a device with no tunnel uses.
const String kDefaultConnectionLabel = 'Default connection';

/// The dismiss button's label in this screen's pop-ups.
const String _kCancel = 'CANCEL';

class DeviceAssignmentScreen extends StatefulWidget {
  const DeviceAssignmentScreen({
    super.key,
    this.testClientFactory,
    this.serviceFactory,
    this.slotServiceFactory,
    this.quietCheckInterval = const Duration(seconds: 15),
  });

  /// How often, while the screen is on top, it checks quietly which tunnels are running (ID-218).
  final Duration quietCheckInterval;

  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;
  final DeviceAssignmentService Function(SSHClient)? serviceFactory;
  final RouterSlotService Function(SSHClient)? slotServiceFactory;

  @override
  State<DeviceAssignmentScreen> createState() => _DeviceAssignmentScreenState();
}

class _DeviceAssignmentScreenState extends State<DeviceAssignmentScreen> {
  final _ipCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _sshVisible = false, _busy = false, _prefilled = false;

  late SessionController _c;
  DeviceAssignmentService? _service;
  RouterSlotService? _slotSvc;
  AssignmentState? _state;

  /// True from the first frame of a re-entry that will reconnect on its own, false once that
  /// attempt has either produced a device list or failed and left the form to be used.
  bool _autoConnecting = false;

  /// Staged, not yet written: device IP to the profile index it should use, null for the default.
  /// Staged, unwritten changes. These live on the SESSION, not on this State: the screen is built
  /// from scratch every time it is entered, so a glance at the log used to discard everything the
  /// user had staged. Aliases rather than copies, so there is no sync step to forget.
  Map<String, int?> get _staged => _c.stagedAssignments;
  int? get _stagedDefault => _c.stagedDefaultIndex;
  set _stagedDefault(int? v) => _c.stagedDefaultIndex = v;

  // ID-261: a device's own name, and its internet disabled, staged with the rest and written by the
  // same APPLY. Keyed by MAC: neither needs an address.
  Map<String, String> get _stagedNames => _c.stagedNames;
  Map<String, bool> get _stagedBlocks => _c.stagedBlocks;

  /// The device whose name is being edited, and the field it is edited in.
  String? _editingMac;
  final _nameCtrl = TextEditingController();
  String? _nameError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c = SessionScope.of(context);
    if (_prefilled) return;
    _prefilled = true;
    _ipCtrl.text = _c.routerIpPrefill;
    // Left BLANK when the session has no username yet, rather than defaulted to 'admin': a
    // password manager will not overwrite a field that already has content, so the default was
    // costing a manual clear before every autofill (B3 feedback 2026-09-08).
    _userCtrl.text = _c.sshUsername;
    _passCtrl.text = _c.sshPassword;
    // Without these the CONNECT button never re-evaluates: editing a field rebuilds the field, not
    // this widget, so `_canConnect` would stay at whatever it was when the screen was first built.
    for (final ctrl in [_ipCtrl, _userCtrl, _passCtrl]) {
      ctrl.addListener(() {
        if (mounted) setState(() {});
      });
    }

    // Already connected this session? Go straight to the list, as MANAGE and WATCHDOG do. Without
    // this the user had to press CONNECT every time they opened the screen while the other two
    // walked straight in (B8n feedback 2026-09-08).
    if (_c.routerConnected && _canConnect) {
      // Set synchronously, so the FIRST frame shows the reconnect placeholder instead of a login
      // form asking for credentials the app already has and is already using.
      _autoConnecting = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _connect();
      });
    }
  }

  // ── Keeping "which tunnels are running" current (ID-218) ──────────────────────────
  //
  // Read once at connect, the notes under the pickers went stale: straight after a reboot every
  // device read "not running - no internet" while MANAGE showed every tunnel up, and going to MANAGE
  // and back changed nothing, because back returns to this same State. So the state is re-read
  // when the screen comes back into view, and every [quietCheckInterval] while it stays there -
  // one round trip, `tunnelHealth`, which writes nothing to the app log. A local one-second tick
  // decides when; it costs nothing until it asks the router.
  Timer? _ticker;
  bool _wasVisible = true;
  bool _checking = false;
  int _sinceCheck = 0;

  // ── Which devices are online now (ID-965) ─────────────────────────────────────────
  //
  // The same quiet round trip reads the router's live tables, and REFRESH asks the router to scan first. What earlier reads
  // saw on Wi-Fi is kept here, so a phone that has left stays off while its neighbour entry fades.
  final _liveMemory = LivenessMemory();
  bool _refreshing = false;

  /// What the router said to the last REFRESH when it did not scan, under the heading; null otherwise.
  String? _refreshNote;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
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
    _sinceCheck++;
    if (!visible || _state == null || _service == null || _busy || _checking || _refreshing) return;
    if (cameBack || _sinceCheck >= widget.quietCheckInterval.inSeconds) unawaited(_checkRunning());
  }

  /// Which WireGuard tunnels are up, into the notes and the sort order, and on stock which devices are online. A failure
  /// changes nothing: the next tick tries again, and the list must not flicker or complain on a dropped read.
  Future<void> _checkRunning() async {
    final svc = _service;
    if (svc == null || _state == null) return;
    final slots = {for (final p in _wireguardProfiles) if (p.slot != null) p.slot!};
    _checking = true;
    _sinceCheck = 0;
    try {
      final read = await svc.quietRead(slots);
      if (!mounted) return;
      _applyHealth(read.health.entries.where((e) => e.value.up).map((e) => e.key).toSet(), slots);
      _applyLiveness(read.evidence);
    } catch (_) {
      // left as it was on purpose
    } finally {
      _checking = false;
    }
  }

  void _applyHealth(Set<int> up, Set<int> slots) {
    if (slots.isEmpty) return;
    final changed = !(_activeSlots != null &&
        _activeSlots!.where(slots.contains).toSet().length == up.length &&
        up.every(_activeSlots!.contains));
    if (changed) {
      setState(() => _activeSlots = {...?_activeSlots?.where((s) => !slots.contains(s)), ...up});
    }
  }

  /// Online dots, dimming and the `offline` note change in place. The rows are put in order again only with nothing staged and
  /// no name being edited, so a row never moves under a finger or a pending change; the full read does it otherwise (ID-965).
  void _applyLiveness(LivenessEvidence? evidence) {
    final state = _state;
    if (evidence == null || state == null) return;
    final tables = LiveTables(evidence, memory: _liveMemory);
    final next = [for (final d in state.devices) d.withOnline(tables.online(d.mac, d.ip), address: tables.address(d.mac))];
    _liveMemory.observe(evidence);
    var changed = false;
    for (var i = 0; i < next.length; i++) {
      changed = changed || next[i].online != state.devices[i].online || next[i].ip != state.devices[i].ip;
    }
    if (!changed) return;
    final settled = _pendingCount == 0 && _editingMac == null;
    setState(() => _state = state.withDevices(settled ? sortDevicesForDisplay(next) : next, evidence: evidence));
  }

  /// REFRESH, and pulling the list down: on stock the router is asked to scan its network first, then the device list and the
  /// tunnels are read again. Staged changes are kept.
  Future<void> _refresh() async {
    final svc = _service;
    if (svc == null || _busy || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      final note = await _scanFirst(svc);
      final fresh = await svc.read(memory: _liveMemory);
      final evidence = fresh.liveness;
      if (evidence != null) _liveMemory.observe(evidence);
      if (mounted) {
        setState(() {
          _state = fresh;
          _refreshNote = note;
        });
      }
    } catch (e) {
      if (mounted) await AppErrors.system(context, _c, 'Could not read the device list: $e');
      return;
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
    await _checkRunning();
  }

  /// Asks the router to scan, on stock, and says what to show about it: nothing when it scanned. A scan that could not be
  /// asked for does not stop the list being read.
  Future<String?> _scanFirst(DeviceAssignmentService svc) async {
    if (_state?.merlin ?? true) return null;
    try {
      return switch (await svc.refreshScan()) {
        ScanOutcome.scanned => null,
        ScanOutcome.declined => 'ASUS blocks a refresh more than once every ten minutes, below is the current state:',
        ScanOutcome.notRunning => "The router's network scanner is not running, so this is the router's current state.",
      };
    } catch (_) {
      // The service has written the failure to both logs.
      return "The router could not be asked to scan, so this is the router's current state.";
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _nameCtrl.dispose();
    _ipCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  bool get _canConnect =>
      _ipCtrl.text.trim().isNotEmpty && _userCtrl.text.trim().isNotEmpty && _passCtrl.text.isNotEmpty;

  Future<void> _connect() async {
    setState(() => _busy = true);
    // The work is a method returning the failure text, if any, rather than presenting it inline.
    // Two reasons, and both bit: the CONNECT spinner animates for as long as _busy holds, so a
    // dialog raised from inside leaves it spinning behind (and pumpAndSettle never settles); and
    // an early `return` from a try/finally exits the METHOD, so anything after the block is
    // skipped. A method of its own makes the early exits return a value instead of jumping past
    // the code that shows it.
    String? failure, failureDetail;
    try {
      failure = await _attemptConnect();
    } catch (e) {
      // Plain English on screen, the raw exception in the log (ID-108).
      failure = routerConnectMessage(e, _ipCtrl.text) ?? 'Could not read the device list: $e';
      failureDetail = routerConnectMessage(e, _ipCtrl.text) == null ? null : e.toString();
    } finally {
      // Both flags together: past this point a failure leaves the user needing the form, so it
      // stops being a lie to show it.
      if (mounted) {
        setState(() {
          _busy = false;
          _autoConnecting = false;
        });
      }
    }
    if (failure != null && mounted) await AppErrors.system(context, _c, failure, logDetail: failureDetail);
  }

  /// Connects with the form's login and reads the devices: the failure text, if any. Merlin is read
  /// as stock is (ID-557); until build 579 (2026-11-15) it was refused here and sent to HOME (ID-359),
  /// and that branch stayed behind unreachable until ID-852.
  Future<String?> _attemptConnect() async {
    final ip = _ipCtrl.text.trim(), user = _userCtrl.text.trim(), pass = _passCtrl.text;
    // The credentials have to be on the controller before asking for the session: it keys the
    // shared connection on them, and a stale key would hand back a session pointed at the
    // previous router.
    _c.routerIp = ip;
    _c.sshUsername = user;
    _c.sshPassword = pass;

    // The SHARED session, not a fresh SSHClient. Holding a raw client meant the screen kept a
    // connection that had already gone: six minutes elapsed between connect and APPLY on
    // 2026-09-08 and the write failed with `errno 103, software caused connection abort`. The app
    // drops the connection after kBackgroundSessionGrace in the background, and the router can
    // drop it at any time. RouterSession reopens and retries; a raw client cannot.
    final SSHClient client = _c.routerSession(
        () => widget.testClientFactory != null ? widget.testClientFactory!(ip, user, pass) : openSshClient(ip, user, pass));
    // Force the connection before anything else, so a wrong address or a refused login reports
    // as itself rather than as whatever the next command happens to be doing (build 413).
    await client.authenticated;

    final slotSvc = widget.slotServiceFactory?.call(client) ?? RouterSlotService(client);
    final refusal = await _firmwareRefusal(slotSvc);
    if (refusal != null) return refusal;

    final svc = _assignmentService(client);
    final state = await svc.read(memory: _liveMemory);
    final evidence = state.liveness;
    if (evidence != null) _liveMemory.observe(evidence);
    final (slots, active) = await _slotsIfReadable(slotSvc);
    if (!mounted) return null;
    _c.routerConnected = true;
    setState(() {
      _service = svc;
      _slotSvc = slotSvc;
      _state = state;
      _slotInfo = slots;
      _activeSlots = active;
      _sinceCheck = 0;
      // Staged changes survive leaving the screen and coming back - they live on the session,
      // not on this State, which is rebuilt from scratch on every entry. Losing a dozen staged
      // assignments to a glance at the log was the reported bug.
      // Deliberately NOT cleared here: the staged changes are the user's, and a reconnect is
      // not a decision to throw them away. apply() re-reads and refuses on a conflict, so
      // carrying them across a reconnect cannot write anything based on a stale view.
    });
    return null;
  }

  /// Why DEVICES can't work with this router, or null when it can.
  ///
  /// Detect the firmware HERE. `routerFirmware` defaults to Merlin until something probes it, so a
  /// user who opens this screen first - rather than passing through MANAGE - was told their stock
  /// router was Merlin. Reported from B1 on 2026-09-08.
  Future<String?> _firmwareRefusal(RouterSlotService slotSvc) async {
    if (!firmwareDetected) {
      final detected = classifyFirmwareTag(await slotSvc.readFirmwareTag());
      if (detected == null) return 'This router reports a firmware this app does not support.';
      setRouterFirmware(detected);
      _c.logEntry('Router firmware detected: ${detected.name}.');
    }
    // Merlin works too, through VPN Director's rules (ID-557): the service reads them into the same
    // state, so nothing below needs to know which firmware it is.
    return null;
  }

  DeviceAssignmentService _assignmentService(SSHClient client) =>
      widget.serviceFactory?.call(client) ??
      DeviceAssignmentService(client,
          merlin: !isStockFirmware,
          onLog: (m, {isError = false, isSuccess = false, isWarning = false}) =>
              _c.logEntry(m, isError: isError, isSuccess: isSuccess, isWarning: isWarning));

  /// Watchdog state for the picker. A tolerated failure: the notes go blank rather than the whole
  /// screen failing, because assignment does not depend on knowing them.
  Future<(Map<int, SlotInfo>, Set<int>?)> _slotsIfReadable(RouterSlotService slotSvc) async {
    try {
      final fetched = await slotSvc.fetchSlots();
      return (fetched.slots, fetched.activeSlots);
    } catch (_) {
      return (const <int, SlotInfo>{}, null);
    }
  }

  // ── Staging ──────────────────────────────────────────────────────────────────────

  /// The profile index a device will be on once APPLY runs - staged value if any, else current.
  int? _effectiveIndex(LanDevice d) {
    final ip = d.ip;
    if (ip == null) return null;
    if (_staged.containsKey(ip)) return _staged[ip];
    return assignedIndexFor(_state!.policies, ip);
  }

  int get _pendingCount =>
      _staged.length +
      (_stagedDefault != null ? 1 : 0) +
      _stagedNames.length +
      _stagedBlocks.length +
      _c.stagedRules.length +
      _stagedDeletes.length;

  /// Whether [d] will have no internet once APPLY runs: a staged change, else the router's own state.
  bool _blocked(LanDevice d) => _stagedBlocks[d.mac] ?? _state!.isBlocked(d);

  /// The name [d] will have once APPLY runs. An emptied name shows the detected one, as the router will.
  String _nameOf(LanDevice d) {
    final staged = _stagedNames[d.mac];
    if (staged == null) return d.displayName;
    if (staged.isNotEmpty) return staged;
    final detected = d.detectedName?.trim() ?? '';
    return detected.isEmpty ? d.mac : detected;
  }

  // ── Renaming (ID-261) ─────────────────────────────────────────────────────────────
  //
  // Tap the name, edit it in place, Enter to keep it. Nothing reaches the router before APPLY, and
  // DISCARD CHANGES puts the old name back. Tapping away leaves the name as it was.

  void _startRename(LanDevice d) {
    setState(() {
      _editingMac = d.mac;
      _nameError = null;
      _nameCtrl.text = _stagedNames[d.mac] ?? d.customName?.trim() ?? '';
      _nameCtrl.selection = TextSelection(baseOffset: 0, extentOffset: _nameCtrl.text.length);
    });
  }

  void _submitRename(LanDevice d) {
    final error = checkDeviceName(_nameCtrl.text);
    if (error != null) {
      setState(() => _nameError = error);
      return;
    }
    final name = _nameCtrl.text.trim();
    setState(() {
      // Back to the name the router already has: not a change any more.
      if (name == (d.customName?.trim() ?? '')) {
        _stagedNames.remove(d.mac);
      } else {
        _stagedNames[d.mac] = name;
      }
      _editingMac = null;
    });
  }

  void _cancelRename() {
    if (_editingMac == null) return;
    setState(() {
      _editingMac = null;
      _nameError = null;
    });
  }

  /// WireGuard slots only. A record naming an OpenVPN or PPTP profile is never offered - the app
  /// manages WireGuard, and writing to another VPN's profile is not ours to do.
  /// Active tunnels first, then disabled ones, each group in wgcN order.
  ///
  /// The list came back in `vpnc_clientlist` order, which is creation order - so a user who built
  /// wgc1 then wgc5 then wgc2 saw wgc4 above wgc3 and had to read every line to find one. Slot
  /// number is the only order anyone thinks in, highest first: wgc5 down to wgc1, the order the
  /// router's own web interface creates them in and the order MANAGE and WATCHDOG list them
  /// (ID-101). A running tunnel still sorts above a stopped one - that is what someone picking a
  /// connection needs to see first.
  List<VpncRecord> get _wireguardProfiles {
    final out = _state!.profiles.where((p) => p.protocol == 'WireGuard' && p.vpncStateIndex != null).toList();
    out.sort((a, b) {
      final aUp = _slotActive(a) ?? false, bUp = _slotActive(b) ?? false;
      if (aUp != bUp) return aUp ? -1 : 1;
      return (b.slot ?? 0).compareTo(a.slot ?? 0);
    });
    return out;
  }

  bool _isForeign(LanDevice d) => _isForeignIndex(_effectiveIndex(d));

  /// What the DEFAULT CONNECTION panel shows. An unset `vpnc_default_wan` means the plain
  /// internet, the same as an explicit 0 - without this it read 'default', which says nothing.
  String get _defaultLabel => _labelForIndex((_stagedDefault ?? _state!.defaultIndex) ?? 0);

  /// What a DEVICE row shows. A device with no pin of its own follows the default, so the row
  /// names it: "default - Internet", "default - wgc1 - pia-aus_melbourne". Reading just "default"
  /// meant knowing what the default was and holding it in your head while you read the list.
  ///
  /// Uses the STAGED default when one is pending, so the list says where these devices will be
  /// after APPLY rather than where they are now - which is what the panel above it also says.
  String _labelForDevice(int? idx) => idx == null ? 'default - $_defaultLabel' : _labelForIndex(idx);

  String _labelForIndex(int? idx) {
    if (idx == null) return 'default';
    // Index 0 is the WAN, and no vpnc_clientlist record carries it - so without this the default
    // connection read 'profile 0' whenever it was set to the plain internet, which is what B8 saw
    // on 2026-09-08. The picker has always OFFERED this as 'Internet'; only the label lagged.
    if (idx == 0) return 'Internet';
    for (final p in _state!.profiles) {
      if (p.vpncStateIndex != idx) continue;
      if (p.protocol != 'WireGuard') {
        // Named, never offered, never rewritten. Showing it as "default" would be a lie that
        // destroys the user's assignment on the next apply.
        return '${p.protocol.isEmpty ? 'Another VPN' : p.protocol}, not app managed';
      }
      final slot = p.slot;
      // `wgc1:pia-aus_melbourne`, the same shape slotLabel() produces and every log line in the app
      // already uses. It read `wgc1 - pia-aus_melbourne` here, which made the same tunnel look like
      // two different things depending on which screen you were on.
      return slot == null ? p.desc : slotLabel(slot, p.desc);
    }
    // No profile carries this index any more. It happens when a VPN is deleted from somewhere
    // else while a device or the default connection still names it. Kept SHORT: this renders inside
    // a device row on a phone, where anything longer wraps or clips. Never the index itself, which
    // is the app's own number: on Merlin it names a slot, so the slot is said; on stock it names
    // nothing the user has seen (ID-606, where a row read "profile 7 (deleted)" for wgc3).
    final slot = _state!.merlin ? slotForIndex(idx) : null;
    return slot == null ? 'deleted VPN' : 'wgc$slot (deleted)';
  }

  Future<void> _pick(LanDevice d) async {
    // A centred dialog rather than a bottom sheet. On a tall phone the sheet opened hard against
    // the bottom edge, far from the row that was tapped, and the row itself was hidden behind it
    // (B2 feedback 2026-09-08). The title carries the device name, since a centred dialog loses
    // the positional context a sheet anchored to the row would have had.
    final chosen = await showDialog<Object?>(
      context: context,
      builder: (ctx) => _PickerDialog(
        title: d.displayName,
        children: [
          _pickerTile(ctx,
              key: 'pick_default',
              label: 'default - $_defaultLabel',
              note: 'follows the default connection, whatever you set it to',
              value: 'default'),
          // Pinning to the plain internet is a DIFFERENT choice from following a default that
          // happens to be the internet: a pinned device ignores the default from then on. The
          // router models both (`1>IP>>0>` versus `0>IP>>0>`), the app only offered one, and with
          // a single tunnel configured the picker read as the same profile listed twice.
          _pickerTile(ctx,
              key: 'pick_internet',
              label: 'Internet',
              note: 'no VPN, and ignores the default connection',
              value: 0),
          for (final p in _wireguardProfiles)
            _pickerTile(ctx,
                key: 'pick_${p.vpncStateIndex}',
                label: _labelForIndex(p.vpncStateIndex),
                // The watchdog state belongs here rather than in a warning: the user sees it while
                // choosing, which is when it can still change the decision.
                note: _watchdogNote(p),
                active: _slotActive(p),
                value: p.vpncStateIndex),
          // Last, and in red: the one choice that takes a device off the internet altogether. Its
          // VPN assignment is kept (Andrew's decision), so choosing a connection again brings it back
          // to where it was, or to wherever that choice says (ID-261).
          _pickerTile(ctx,
              key: 'pick_disabled',
              label: 'Disabled',
              labelColour: kError,
              note: 'no Internet or VPN access',
              value: 'disabled'),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      final blockedNow = _state!.isBlocked(d);
      void stageBlock(bool block) {
        if (block == blockedNow) {
          _stagedBlocks.remove(d.mac); // back to where it started
        } else {
          _stagedBlocks[d.mac] = block;
        }
      }

      if (chosen == 'disabled') {
        stageBlock(true);
        return;
      }
      stageBlock(false);
      final ip = d.ip!;
      final next = chosen == 'default' ? null : chosen as int;
      if (next == assignedIndexFor(_state!.policies, ip)) {
        _staged.remove(ip); // back to where it started - not a change any more
      } else {
        _staged[ip] = next;
      }
    });
  }

  // One entry in a picker: the choice, and a note under it. Built here rather than inline so the
  // device picker and the default picker cannot drift apart.
  /// Whether the profile's tunnel is UP, or null when the slot state could not be read.
  ///
  /// A tunnel that is down accepts an assignment perfectly happily and then carries no traffic,
  /// which is a slow thing to work out from the outside. Reported after assigning a device to a
  /// disabled wgc5 and finding it still on wgc1.
  bool? _slotActive(VpncRecord p) {
    final slot = p.slot;
    if (slot == null) return null;
    return _activeSlots?.contains(slot);
  }

  Set<int>? _activeSlots;

  /// Whether the tunnel behind a profile index is up: null for a VPN this app does not manage, or a
  /// slot state that could not be read.
  bool? _isUpIndex(int index) {
    for (final p in _wireguardProfiles) {
      if (p.vpncStateIndex == index) return _slotActive(p);
    }
    return null;
  }

  /// A device the router has pinned to a tunnel but whose fail-closed guard it does not hold (ID-319).
  ///
  /// The notes below say "no internet until it is enabled" for a pinned device whose tunnel is down.
  /// That was worked out from the tunnel's state and the assumption that the guard was there; now the
  /// guard's rules are read with the lists, and a device without them is said to be unguarded. Only
  /// for the assignment already applied: a pin staged but not yet applied has no guard yet by design.
  String? _guardNote(LanDevice d) {
    final ip = d.ip;
    final state = _state;
    if (ip == null || state == null) return null;
    final applied = assignedIndexFor(state.policies, ip);
    if (applied == null || applied != _effectiveIndex(d)) return null;
    // Pinned to a profile deleted in the web interface, which leaves the pin behind. Index 0 is
    // Internet, never a profile.
    if (applied != 0 && !state.profiles.any((p) => p.vpncStateIndex == applied)) {
      final held = state.guardRules == null ? null : blackholeHeld(state.guardRules!, ip);
      if (held == null) return null;
      return held
          ? 'pinned to a VPN profile that no longer exists, so it has no internet. Pick a tunnel or Internet, and APPLY'
          : 'pinned to a VPN profile that no longer exists, and not guarded: it can reach the internet through the '
              'default connection. Pick a tunnel or Internet, and APPLY';
    }
    if (!_wireguardProfiles.any((p) => p.vpncStateIndex == applied)) return null;
    if (state.isGuarded(ip, applied) != false) return null;
    return 'fail-closed guard missing - while ${_labelForIndex(applied)} is down, this device can reach the '
        'internet outside it. APPLY puts it back';
  }

  /// The note under a picker whose tunnel is not running: where the traffic really goes. Null when it
  /// goes where the picker says, or that cannot be told. [pinned] is the device's own assignment, null
  /// when it follows the default; the default connection panel passes null with [forDefault].
  String? _exitNote(int? pinned, {bool forDefault = false}) {
    final def = _stagedDefault ?? _state!.defaultIndex;
    final exit = actualExitIndex(pinned: pinned, defaultIndex: def, isUp: _isUpIndex);
    if (exit == null) return null;
    final tunnel = _labelForIndex(pinned ?? def ?? 0);
    // Pinned: the fail-closed guard holds it (ID-213). It used to read "traffic uses Internet, with
    // no VPN", which was true before the guard and is exactly the leak the guard closes.
    if (exit == kExitBlocked) return '$tunnel is not running - no internet until it is enabled';
    final where = exit == 0 ? 'Internet, with no VPN' : _labelForIndex(exit);
    return '$tunnel is not running - ${forDefault ? 'unassigned devices use' : 'traffic uses'} $where';
  }

  Widget _pickerTile(BuildContext ctx,
          {required String key,
          required String label,
          required String note,
          required Object? value,
          bool? active,
          Color labelColour = kText}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        // A bordered, filled tile rather than a bare ListTile. Three plain rows of text read as a
        // paragraph, not as three things you could tap (B3 feedback 2026-09-08).
        child: OutlinedButton(
          key: Key(key),
          style: OutlinedButton.styleFrom(
            backgroundColor: kField,
            foregroundColor: kText,
            side: const BorderSide(color: kBorder),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => Navigator.pop(ctx, value),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                SlotText(label, style: TextStyle(color: labelColour, fontSize: 14)), // a tunnel in its slot's colour (ID-515)
                if (active != null || note.isNotEmpty) _pickerNote(active, note),
              ]),
            ),
            const Icon(Icons.chevron_right, size: 18, color: kMuted),
          ]),
        ),
      );

  /// Teal ACTIVE / amber DISABLED, the colours the slot modal uses for the same facts - amber being
  /// the app's "configured but not doing anything" colour, as on a paused watchdog and on a
  /// staged-but-unapplied change.
  Widget _pickerNote(bool? active, String note) => Row(children: [
        if (active != null) ...[
          Text(active ? 'Active' : 'Disabled',
              style: TextStyle(color: active ? kHighlight : kWarn, fontSize: 12, fontWeight: FontWeight.w700)),
          if (note.isNotEmpty) const Text(' - ', style: TextStyle(color: kMuted, fontSize: 12)),
        ],
        if (note.isNotEmpty)
          Flexible(
            child: Text(note, style: TextStyle(color: note == kWatchdogActiveNote ? kHighlight : kMuted, fontSize: 12)),
          ),
      ]);

  String _watchdogNote(VpncRecord p) {
    final slot = p.slot;
    if (slot == null) return '';
    final info = _slotInfo[slot];
    if (info == null) return '';
    if (info.watchdogActive) return kWatchdogActiveNote;
    if (info.watchdogConfigured) return 'watchdog paused';
    return 'no watchdog';
  }

  // Read alongside the assignment state so the picker can show watchdog state. Blank if that read
  // fails - the note disappears, the screen still works.
  Map<int, SlotInfo> _slotInfo = const {};

  // ── Apply ────────────────────────────────────────────────────────────────────────

  Future<void> _apply() async {
    // The gate for this screen. Reading the device list, tapping through the pickers and staging
    // changes are all free - seeing your own devices is the most persuasive thing this screen can
    // do. APPLY is the moment something changes on the router, so it is the moment that is gated.
    if (!_c.isUnlocked) {
      if (!await Paywall.show(context, _c, pitch: Pitch.assign) || !mounted) return;
    }
    // A device staged for deletion that came back online is dropped first: the scanner would add it again (ID-971).
    await _dropOnlineDeletions();
    if (!mounted || _pendingCount == 0) return;
    final state = _state!;
    final reservations = _reservationsToCreate(state);

    // Reservations of devices leaving a tunnel, which the user may remove (ID-811). CANCEL there cancels the APPLY.
    final asked = await _askReservationRemovals(state);
    if (asked == null || !mounted) return;
    // A deleted device's reservation goes with it: the DELETE popup said so (ID-971).
    final removals = {...asked, ..._deletedReservations(state)};

    // The tunnels this apply moves devices onto, read now rather than trusted from connect time.
    final tunnelWarnings = await _tunnelWarnings(state);
    if (!mounted) return;
    final ok = await _confirmApply(state, reservations, tunnelWarnings);
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    final dismissProgress = _showProgress();
    final failure = await _refreshAfterApply(await _runApply(state, reservations, removals));
    dismissProgress();
    if (mounted) setState(() => _busy = false);
    if (failure != null && mounted) await AppErrors.system(context, _c, failure);
  }

  /// The staged deletes of a device that is online now, read afresh, are put back and reported (ID-971): a record the scanner sees
  /// again is written back by it, so deleting it would only look done.
  Future<void> _dropOnlineDeletions() async {
    if (_stagedDeletes.isEmpty) return;
    await _checkRunning();
    final back = [for (final d in _state?.devices ?? const <LanDevice>[]) if (d.online && _stagedDeletes.contains(d.mac)) d];
    if (back.isEmpty || !mounted) return;
    setState(() => _stagedDeletes.removeAll([for (final d in back) d.mac]));
    await _showBackOnline(back);
  }

  Future<void> _showBackOnline(List<LanDevice> back) {
    final one = back.length == 1;
    return showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Not deleted', style: TextStyle(color: kText, fontSize: 16)),
        content: Text(
          '${joinNames([for (final d in back) _nameOf(d)])} ${one ? 'is' : 'are'} online again, so the router would list '
          "${one ? 'it' : 'them'} again. ${one ? 'It was' : 'They were'} taken off the list of deletes.",
          key: const Key('delete_back_text'),
          style: const TextStyle(color: kMuted, fontSize: 12),
        ),
        actions: dialogActions(kHelpDevicesDelete, [AppButton(keyValue: 'delete_back_ok', label: 'OK', onPressed: () => Navigator.pop(context))]),
      ),
    );
  }

  /// MAC to name and address, for the DHCP reservations the staged deletes take with them.
  Map<String, String> _deletedReservations(AssignmentState state) => {
        for (final mac in _stagedDeletes)
          if (_byMac(state, mac).reserved) mac: '${_byMac(state, mac).displayName} (${_byMac(state, mac).reservedIp ?? _byMac(state, mac).ip})',
      };

  /// A device gains a reservation when it has none: the policy record is keyed by IP, and an
  /// address that is not pinned will eventually move to another device.
  Map<String, String> _reservationsToCreate(AssignmentState state) {
    final reservations = <String, String>{};
    for (final d in state.devices) {
      final ip = d.ip;
      if (ip == null || !_staged.containsKey(ip)) continue;
      if (_staged[ip] != null && !d.reserved) reservations[d.mac] = ip;
    }
    return reservations;
  }

  /// The removal popup when the APPLY moves a device that holds a reservation off a tunnel (ID-811): MAC to the device's name and
  /// address for the logs, for the ticked ones; empty with no popup needed; null when the user cancelled.
  Future<Map<String, String>?> _askReservationRemovals(AssignmentState state) async {
    final choices = _reservationChoices(state);
    if (choices.isEmpty) return const {};
    final ticked = await showDialog<Set<String>>(context: context, builder: (_) => ReservationRemovalDialog(choices: choices));
    if (ticked == null) return null;
    return {for (final c in choices) if (ticked.contains(c.mac)) c.mac: '${c.name} (${c.ip})'};
  }

  /// A choice for each reserved device the staged changes move off a tunnel (ID-811).
  List<ReservationChoice> _reservationChoices(AssignmentState state) => [
        for (final e in _staged.entries)
          if (leavesATunnel(assignedIndexFor(state.policies, e.key), e.value))
            for (final d in state.devices)
              if (d.ip == e.key && d.reserved)
                ReservationChoice(mac: d.mac, name: d.displayName, ip: d.reservedIp ?? e.key, appShaped: d.reservationAppShaped),
      ];

  LanDevice _byMac(AssignmentState state, String mac) =>
      state.devices.firstWhere((d) => d.mac == mac, orElse: () => LanDevice(mac: mac));

  LanDevice _byIp(AssignmentState state, String ip) =>
      state.devices.firstWhere((d) => d.ip == ip, orElse: () => LanDevice(mac: ip));

  /// The confirmation: every staged change, line by line, and what the user should know first.
  Future<bool?> _confirmApply(AssignmentState state, Map<String, String> reservations, List<String> tunnelWarnings) {
    final disabling = _disabling(state);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => _ApplyDialog(
        tunnelWarnings: tunnelWarnings,
        lines: _changeLines(state),
        reservationNames: [for (final mac in reservations.keys) _byMac(state, mac).displayName],
        // On Merlin the default is a VPN Director rule, and changing it restarts no tunnel.
        restartsTunnels: _stagedDefault != null && isStockFirmware,
        scheduleWarning: _scheduleWarning(state, disabling),
        randomMacNames: [for (final d in disabling) if (d.hasRandomisedMac) _nameOf(d)],
        foreignNames: _foreignNames(state),
        deletesRecords: _stagedDeletes.isNotEmpty,
      ),
    );
  }

  /// Each staged change as the confirmation lists it: names, then disabling, then moves, then the
  /// default connection.
  List<_ChangeLine> _changeLines(AssignmentState state) {
    LanDevice byMac(String mac) => _byMac(state, mac);
    String pinLabel(LanDevice d) => _labelForDevice(d.ip == null ? null : _effectiveIndex(d));
    const blockedLabel = 'disabled - no Internet or VPN access';
    return [
      for (final e in _stagedNames.entries)
        _ChangeLine(
          name: byMac(e.key).displayName,
          from: 'name ${byMac(e.key).displayName}',
          to: e.value.isEmpty ? 'name ${_nameOf(byMac(e.key))}, detected by the router' : 'name ${e.value}',
        ),
      for (final e in _stagedBlocks.entries)
        _ChangeLine(
          name: _nameOf(byMac(e.key)),
          from: e.value ? pinLabel(byMac(e.key)) : blockedLabel,
          to: e.value ? blockedLabel : pinLabel(byMac(e.key)),
        ),
      for (final entry in _staged.entries)
        _ChangeLine(
          name: _byIp(state, entry.key).displayName,
          from: _labelForDevice(assignedIndexFor(state.policies, entry.key)),
          to: _labelForDevice(entry.value),
        ),
      for (final e in _c.stagedRules.entries)
        _ChangeLine(
          name: _ruleName(_rulesNow[e.key]),
          from: '${_ruleText(_rulesNow[e.key])}, ${_rulesNow[e.key].enabled ? 'switched on' : 'switched off'}',
          to: _stagedText(e.value, confirm: true),
        ),
      ..._deleteLines(state),
      if (_stagedDefault != null)
        _ChangeLine(
          name: kDefaultConnectionLabel,
          from: _labelForIndex(state.defaultIndex ?? 0),
          to: _labelForIndex(_stagedDefault ?? 0),
        ),
    ];
  }

  /// What the confirmation says becomes of each deleted device: the record, and whatever [_deleteExtras] lists going with it.
  List<_ChangeLine> _deleteLines(AssignmentState state) => [
        for (final mac in _stagedDeletes)
          _ChangeLine(
            name: _nameOf(_byMac(state, mac)),
            from: "a record in your router's device list",
            to: _deleteExtras(_byMac(state, mac)).isEmpty ? 'deleted' : 'deleted, with ${_deleteExtras(_byMac(state, mac)).join(', ')}',
          ),
      ];

  /// The devices this apply disables.
  List<LanDevice> _disabling(AssignmentState state) =>
      [for (final e in _stagedBlocks.entries) if (e.value) _byMac(state, e.key)];

  /// Disabling turns the router's Time Scheduling on. Andrew's decision: when that also brings
  /// schedules someone set up and left switched off into force, APPLY names them first (ID-261).
  String? _scheduleWarning(AssignmentState state, List<LanDevice> disabling) {
    final parentalAfter = applyBlocks(state.parental, Map.of(_stagedBlocks));
    final switchedOn = schedulesSwitchedOn(state.parental, parentalAfter, _stagedBlocks.keys.toSet());
    if (switchedOn.isEmpty) return null;
    return "Time Scheduling is off in your router. Disabling ${joinNames([for (final d in disabling) _nameOf(d)])} "
        'turns it on, which also puts the schedules already set there for '
        '${joinNames([for (final e in switchedOn) e.name.isEmpty ? e.mac : e.name])} into force.';
  }

  /// Devices whose assignment to a VPN this app doesn't manage the apply replaces.
  List<String> _foreignNames(AssignmentState state) => [
        for (final entry in _staged.entries)
          if (_isForeignIndex(assignedIndexFor(state.policies, entry.key))) _byIp(state, entry.key).displayName
      ];

  /// What APPLY asks of the router. The service knows IP addresses and profile indexes; only the
  /// screen knows what the user calls them, and naming the change here is what makes the app log
  /// readable a week later.
  ApplyRequest _applyRequest(AssignmentState state, Map<String, String> reservations, [Map<String, String> removals = const {}]) {
    LanDevice byMac(String mac) => _byMac(state, mac);
    // A deleted device is first unpinned and enabled, as the web page's own delete does (ID-971), then its records are removed.
    final (moves, blocks) = _withDeletions(state);
    return ApplyRequest(
      changes: moves,
      reservationsToCreate: reservations,
      reservationsToRemove: removals,
      newDefaultIndex: _stagedDefault,
      deletions: {for (final mac in _stagedDeletes) mac: byMac(mac).displayName},
      changeDescriptions: [
        for (final entry in moves.entries)
          '${_byIp(state, entry.key).displayName}: '
              '${_labelForDevice(assignedIndexFor(state.policies, entry.key))} -> ${_labelForDevice(entry.value)}',
      ],
      defaultFrom: _labelForIndex(state.defaultIndex ?? 0),
      defaultTo: _labelForIndex(_stagedDefault ?? 0),
      renames: Map.of(_stagedNames),
      deviceTypes: {
        for (final mac in _stagedNames.keys)
          if (byMac(mac).type != null) mac: byMac(mac).type!,
      },
      renameDescriptions: [
        for (final e in _stagedNames.entries)
          e.value.isEmpty
              ? '${byMac(e.key).displayName}: its name cleared, so the router shows ${_nameOf(byMac(e.key))}'
              : '${byMac(e.key).displayName} renamed to ${e.value}',
      ],
      blocks: blocks,
      blockNames: {for (final mac in blocks.keys) mac: _nameOf(byMac(mac))},
      blockDescriptions: [
        for (final e in blocks.entries) '${_nameOf(byMac(e.key))}: internet access ${e.value ? 'disabled' : 'enabled again'}',
      ],
      ruleActions: Map.of(_c.stagedRules),
      ruleDescriptions: [
        for (final e in _c.stagedRules.entries) '${_actionText(e.value)} ${_ruleName(_rulesNow[e.key])}: ${_ruleText(_rulesNow[e.key])}',
      ],
    );
  }

  /// The staged moves and enables with each deleted device's unpin and enable added: its address to null (back to the default) when
  /// it holds a pin, and its MAC to false when it is disabled (ID-971).
  (Map<String, int?>, Map<String, bool>) _withDeletions(AssignmentState state) {
    final moves = Map<String, int?>.of(_staged);
    final blocks = Map<String, bool>.of(_stagedBlocks);
    for (final mac in _stagedDeletes) {
      final d = _byMac(state, mac);
      final ip = d.ip;
      if (ip != null && assignedIndexFor(state.policies, ip) != null) moves[ip] = null;
      if (state.isBlocked(d)) blocks[mac] = false;
    }
    return (moves, blocks);
  }

  /// Shows "Applying" and returns what closes it.
  ///
  /// A centred modal, not a spinner inside the button. Putting it in the button left a grey blob
  /// at the bottom of the screen where the label had been, which read as the button having broken
  /// rather than as work in progress (B8n feedback 2026-09-08). This also blocks input, which is
  /// right: changing the default connection stops the tunnels and must not be interrupted.
  ///
  /// Closed by its own route, never by popping whatever is on top (ID-285). The drawer sits above
  /// the navigator, so it opens over this dialog, and a screen picked from it is pushed on top. A
  /// plain pop at the end then closed THAT screen and left this dialog up for good, over a DEVICES
  /// that had finished. Removing the route itself works whatever is above it, and whether or not
  /// this screen is still mounted.
  void Function() _showProgress() {
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ProgressDialog(),
    );
    unawaited(Navigator.of(context, rootNavigator: true).push(progress));
    return () {
      if (progress.isActive) progress.navigator?.removeRoute(progress);
    };
  }

  /// Sends the changes, and returns what went wrong, or null.
  Future<String?> _runApply(AssignmentState state, Map<String, String> reservations, Map<String, String> removals) async {
    try {
      await _service!.apply(base: state, request: _applyRequest(state, reservations, removals));
      return null;
    } on AssignmentConflictException catch (e) {
      return e.toString();
    } on GuardIncompleteException catch (e) {
      // Written, and not held: it says so itself (ID-931).
      return e.toString();
    } on DeviceDeleteException catch (e) {
      // A refusal or a scanner that did not return, in words that say what was and was not done (ID-971).
      return e.toString();
    } catch (e) {
      return 'Could not apply the changes: $e';
    }
  }

  /// Re-reads the router after an APPLY, and returns [failure], or what this read could not do.
  ///
  /// Re-read either way. On success it shows what was written; after a conflict it replaces the
  /// base that caused the refusal, which otherwise made every later APPLY refuse as well and left
  /// leaving the screen as the only way out.
  Future<String?> _refreshAfterApply(String? failure) async {
    try {
      final fresh = await _service!.read(memory: _liveMemory);
      final evidence = fresh.liveness;
      if (evidence != null) _liveMemory.observe(evidence);
      if (mounted) {
        setState(() {
          _state = fresh;
          _c.clearStagedAssignments();
        });
      }
    } catch (e) {
      failure ??= 'Applied, but could not re-read the router: $e';
    }
    // Tunnel state too: a default-connection change stops and restarts the tunnels, and the notes
    // under the pickers are only as current as this.
    try {
      final fetched = await _slotSvc?.fetchSlots();
      if (fetched != null && mounted) {
        setState(() {
          _slotInfo = fetched.slots;
          _activeSlots = fetched.activeSlots;
        });
      }
    } catch (_) {
      // The notes keep what they had; the assignment itself is unaffected.
    }
    return failure;
  }

  /// What APPLY's confirmation says about the tunnels this apply moves devices onto.
  ///
  /// Warnings, never a block: assigning a device to a disabled slot is legitimate. The device has no
  /// internet until the slot is enabled - the fail-closed guard holds it (ID-213). The same read
  /// refreshes the row notes.
  Future<List<String>> _tunnelWarnings(AssignmentState state) async {
    final plan = _tunnelsToCheck(state);
    final slots = {for (final idx in plan.onto.keys) plan.slotOf[idx]!, if (plan.checkDefault) plan.slotOf[plan.defaultAfter]!};
    if (slots.isEmpty) return const [];

    setState(() => _busy = true);
    try {
      final health = await _service!.tunnelHealth(slots);
      if (mounted) {
        setState(() => _activeSlots = {
              ...?_activeSlots?.where((s) => !health.containsKey(s)),
              for (final e in health.entries)
                if (e.value.up) e.key,
            });
      }
      return _warningsFrom(health, plan);
    } catch (e) {
      return ['The tunnels could not be checked before applying, so whether they are running is not known: $e'];
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Which tunnels this apply moves devices onto, by profile index, and whether the default
  /// connection's tunnel needs checking too.
  ({Map<int, int> slotOf, Map<int, List<String>> onto, bool checkDefault, int defaultAfter}) _tunnelsToCheck(
      AssignmentState state) {
    final slotOf = <int, int>{
      for (final p in _wireguardProfiles)
        if (p.slot != null) p.vpncStateIndex!: p.slot!,
    };
    final defaultAfter = _stagedDefault ?? state.defaultIndex ?? 0;
    // Devices pinned onto each tunnel, by profile index, in the order they were staged.
    final onto = <int, List<String>>{};
    for (final e in _staged.entries) {
      final idx = e.value;
      if (idx != null && slotOf.containsKey(idx)) onto.putIfAbsent(idx, () => []).add(_byIp(state, e.key).displayName);
    }
    // The default connection's tunnel, when this apply changes the default or sends a device to it.
    final checkDefault = slotOf.containsKey(defaultAfter) && (_stagedDefault != null || _staged.containsValue(null));
    return (slotOf: slotOf, onto: onto, checkDefault: checkDefault, defaultAfter: defaultAfter);
  }

  List<String> _warningsFrom(
      Map<int, TunnelHealth> health,
      ({Map<int, int> slotOf, Map<int, List<String>> onto, bool checkDefault, int defaultAfter}) plan) {
    final warnings = <String>[];
    for (final e in plan.onto.entries) {
      final h = health[plan.slotOf[e.key]];
      if (h == null) continue;
      // Pinned devices wait for their own tunnel; they no longer fall through to the default.
      final w = tunnelWarning(h, tunnel: _labelForIndex(e.key), who: joinNames(e.value), blocked: true);
      if (w != null) warnings.add(w);
    }
    if (plan.checkDefault) {
      final h = health[plan.slotOf[plan.defaultAfter]];
      final w = h == null ? null : tunnelWarning(h, tunnel: _labelForIndex(plan.defaultAfter), who: 'devices on the default connection');
      if (w != null) warnings.add(w);
    }
    return warnings;
  }

  bool _isForeignIndex(int? idx) =>
      idx != null && idx != 0 && !_wireguardProfiles.any((p) => p.vpncStateIndex == idx);

  // ── The rules the app does not own (ID-596) ─────────────────────────────────────────

  List<VpnDirectorRule> get _rulesNow => parseVpnDirectorRules(_state!.rawPolicyList);

  /// The rules with what is staged done to them, a deleted one kept in its place as a switched-off one so an index is still
  /// the index in the router's file.
  List<VpnDirectorRule> get _rulesStaged => applyRuleActions(_rulesNow, {
        for (final e in _c.stagedRules.entries) e.key: e.value == RuleAction.delete ? RuleAction.switchOff : e.value,
      });

  /// Pinned address -> the indexes of the rules that may override its pin, as the rules will be once APPLY runs.
  Map<String, List<int>> get _overrides => _state!.merlin ? overridesOfPins(_rulesStaged, _state!.lanSubnet) : const {};

  String _ruleName(VpnDirectorRule r) => r.desc.isEmpty ? 'a rule with no name' : r.desc;

  String _actionText(RuleAction a) => switch (a) {
        RuleAction.switchOn => 'Switch on',
        RuleAction.switchOff => 'Switch off',
        RuleAction.delete => 'Delete',
      };

  /// Where a rule sends its traffic, in words.
  String _ruleVia(VpnDirectorRule r) {
    if (r.toWan) return 'the internet';
    final slot = r.wgSlot;
    if (slot != null) return _labelForIndex(indexForSlot(slot));
    final ovpn = RegExp(r'^OVPN([1-5])$').firstMatch(r.iface);
    return ovpn == null ? r.iface : 'OpenVPN ${ovpn.group(1)}';
  }

  /// `Name (192.168.1.87) -> everything, through the internet`.
  String _ruleText(VpnDirectorRule r) {
    return '${_ruleFrom(r)} -> ${r.remote.isEmpty ? 'everything' : r.remote}, through ${_ruleVia(r)}';
  }

  String _ruleFrom(VpnDirectorRule r) {
    if (r.local.isEmpty) return 'all devices';
    final named = _state!.devices.where((d) => d.ip == r.local);
    return named.isEmpty ? r.local : '${named.first.displayName} (${r.local})';
  }

  /// What a staged action says on the rule's tile, or in APPLY's confirmation.
  String _stagedText(RuleAction a, {bool confirm = false}) => switch (a) {
        RuleAction.switchOn => confirm ? 'switched on' : 'Will be switched on',
        RuleAction.switchOff => confirm ? 'switched off' : 'Will be switched off',
        RuleAction.delete => confirm ? 'deleted, which cannot be undone' : 'Will be deleted',
      };

  /// Whether a rule will be switched on once APPLY runs.
  bool _shownEnabled(ForeignRule f) => switch (_c.stagedRules[f.index]) {
        RuleAction.switchOn => true,
        RuleAction.switchOff || RuleAction.delete => false,
        null => f.rule.enabled,
      };

  /// A tile's border: dashed-looking grey for OpenVPN's, amber for a rule that may override a pin, else the quiet one.
  Color _tileBorder({required bool openVpn, required bool flagged}) {
    if (openVpn) return kHint;
    return flagged ? kWarn : kBorder;
  }

  /// A pinned device's row says so when a rule it did not make may override the pin.
  String? _overrideNote(LanDevice d) {
    final ip = d.ip;
    final hits = ip == null ? null : _overrides[ip];
    if (hits == null || hits.isEmpty) return null;
    final rules = _rulesNow;
    return "A rule you didn't make (${[for (final i in hits) _ruleName(rules[i])].join(', ')}) may override this pin: "
        'see Other VPN Director rules, below.';
  }

  void _switchRule(int index, bool on) => setState(() {
        if (on == _rulesNow[index].enabled) {
          _c.stagedRules.remove(index);
        } else {
          _c.stagedRules[index] = on ? RuleAction.switchOn : RuleAction.switchOff;
        }
      });

  void _toggleDeleteRule(int index) => setState(() {
        if (_c.stagedRules[index] == RuleAction.delete) {
          _c.stagedRules.remove(index);
        } else {
          _c.stagedRules[index] = RuleAction.delete;
        }
      });

  /// Every switched-off rule, DEVICES' own among them, which DEVICES leaves behind when a device is set back to the default.
  List<int> _switchedOffRules() {
    final rules = _rulesNow;
    return [for (var i = 0; i < rules.length; i++) if (!rules[i].enabled && _c.stagedRules[i] != RuleAction.delete) i];
  }

  Widget _otherRules(AssignmentState state) {
    final rules = _rulesNow;
    final foreign = foreignRules(rules, state.lanSubnet);
    final off = _switchedOffRules();
    if (foreign.isEmpty && off.isEmpty) return const SizedBox.shrink();
    final overriddenBy = <int, List<String>>{};
    for (final e in _overrides.entries) {
      for (final i in e.value) {
        overriddenBy.putIfAbsent(i, () => []).add(_byIp(state, e.key).displayName);
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _Panel(
        background: kConfigBg,
        borderColour: kHighlight,
        child: Column(key: const Key('other_rules'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Other VPN Director rules (${foreign.length})', style: const TextStyle(color: kHighlight, fontSize: 12)),
          const SizedBox(height: 4),
          const Text(
            'Rules in VPN Director that this app did not make. A change here is made when you press APPLY.',
            style: TextStyle(color: kMuted, fontSize: 12),
          ),
          for (final f in foreign) ...[const SizedBox(height: 10), _ruleTile(f, overriddenBy[f.index])],
          if (off.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                key: const Key('rules_delete_switched_off'),
                onTap: _busy ? null : () => setState(() {
                      for (final i in off) {
                        _c.stagedRules[i] = RuleAction.delete;
                      }
                    }),
                child: Text('Delete switched-off rules (${off.length})',
                    style: const TextStyle(color: kHighlight, fontSize: 12, decoration: TextDecoration.underline)),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  /// The lines under a rule's own text: that OpenVPN's are listed only, the pins [flaggedBy] it acts before, and what is staged.
  List<Widget> _ruleNotes(ForeignRule f, RuleAction? staged, {required bool openVpn, List<String>? flaggedBy}) => [
        if (openVpn)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Listed only: OpenVPN rules are not changed here.', style: TextStyle(color: kMuted, fontSize: 10, fontWeight: FontWeight.w600)),
          ),
        if (flaggedBy != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              key: Key('rule_flag_${f.index}'),
              'Acts before the pin of ${joinNames(flaggedBy)}: it may leave by ${_ruleVia(f.rule)}.',
              style: const TextStyle(color: kWarn, fontSize: 12),
            ),
          ),
        if (staged != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              key: Key('rule_staged_${f.index}'),
              _stagedText(staged),
              style: const TextStyle(color: kWarn, fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
      ];

  Widget _ruleTile(ForeignRule f, List<String>? overrides) {
    final staged = _c.stagedRules[f.index];
    final deleted = staged == RuleAction.delete;
    final enabled = _shownEnabled(f);
    final openVpn = f.rule.iface.startsWith('OVPN');
    final flagged = overrides != null && enabled && !deleted;
    return Container(
      key: Key('rule_${f.index}'),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        border: Border.all(color: _tileBorder(openVpn: openVpn, flagged: flagged)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(_ruleName(f.rule),
                style: TextStyle(color: enabled && !deleted && !openVpn ? kHighlight : kMuted, fontSize: 13)),
          ),
          if (!openVpn)
            Switch(
              key: Key('rule_switch_${f.index}'),
              value: enabled && !deleted,
              activeThumbColor: kOnPrimary,
              activeTrackColor: kHighlight,
              onChanged: _busy || deleted ? null : (v) => _switchRule(f.index, v),
            ),
        ]),
        Text(_ruleText(f.rule), style: const TextStyle(color: kMuted, fontSize: 12)),
        ..._ruleNotes(f, staged, openVpn: openVpn, flaggedBy: flagged ? overrides : null),
        if (!openVpn) _ruleDeleteButton(f.index, deleted: deleted),
      ]),
    );
  }

  /// DELETE at the right of a rule's tile, or KEEP once it is marked for deletion.
  Widget _ruleDeleteButton(int index, {required bool deleted}) => Align(
        alignment: Alignment.centerRight,
        child: AppButton(
          keyValue: 'rule_delete_$index',
          label: deleted ? 'KEEP' : 'DELETE',
          role: deleted ? ButtonRole.dismiss : ButtonRole.destructive,
          fontSize: 11,
          onPressed: _busy ? null : () => _toggleDeleteRule(index),
        ),
      );

  // ── Build ────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_state == null && _autoConnecting) {
      return const AppScaffold(fillViewport: true, child: ReconnectingBody());
    }
    return AppScaffold(
      onRefresh: _state == null ? null : _refresh,
      header: _header(),
      child: _state == null ? _buildConnect() : _buildList(),
    );
  }

  /// The screen's name, in its menu item's colour (ID-112), above both the login form and the device list so it is named before
  /// it is connected, and held there while the list scrolls. REFRESH sits at its right on stock, once connected (ID-965, option A
  /// of the mock-up Andrew chose on 2026-12-20); under it, what the router said when it declined to scan.
  Widget _header() {
    final refresh = _state != null && !_state!.merlin;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: destinationHeading(AppDestination.deviceAssignment, key: const Key('device_assignment_heading'))),
        if (refresh)
          AppButton(
            keyValue: 'device_refresh',
            label: 'REFRESH',
            fontSize: 12,
            compact: true,
            busy: _refreshing,
            onPressed: _busy || _refreshing ? null : _refresh,
          ),
      ]),
      if (_refreshNote != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_refreshNote!, key: const Key('refresh_note'), style: const TextStyle(color: kMuted, fontSize: 12)),
        ),
    ]);
  }

  Widget _buildConnect() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RouterIpField(controller: _ipCtrl),
        const SizedBox(height: 12),
        // Both fields in ONE group, as the other router screens do. Separately, a manager fills the
        // username and never offers the password - which is what B3 saw.
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SshUsernameField(controller: _userCtrl),
            const SizedBox(height: 12),
            SshPasswordField(
                controller: _passCtrl, visible: _sshVisible, onToggle: () => setState(() => _sshVisible = !_sshVisible)),
          ]),
        ),
        const SizedBox(height: 24),
        // Same widget, label and spinner as RouterSlotsScreen. This screen had a FilledButton
        // reading 'CONNECT', so it sat differently and read differently from the two router
        // screens beside it in the menu (B8n feedback 2026-09-08).
        SizedBox(
          width: double.infinity,
          child: AppButton(
            keyValue: 'device_connect',
            label: 'CONNECT TO ROUTER',
            busy: _busy,
            onPressed: _busy || !_canConnect ? null : _connect,
          ),
        ),
      ]);

  Widget _buildList() {
    final state = _state!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Two panels on different grounds. The default connection is a router-wide setting and the
      // list below it is per-device; read as one continuous column they were indistinguishable,
      // which is what B1 reported on 2026-09-08.
      _defaultPanel(),
      if (state.ipv6On) ...[
        const SizedBox(height: 12),
        // ID-317: the app does not support IPv6. The guard and the firmware's pins are IPv4 only.
        const Text(
          'IPv6 is on in your router, and this app does not support IPv6: a device assigned to a tunnel can '
          'still reach the internet over IPv6, outside the tunnel, whether the tunnel is up or down. To keep '
          'assigned devices in their tunnels, turn IPv6 off in the router (IPv6, Connection type: Disable).',
          key: Key('ipv6_warning'),
          style: TextStyle(color: kWarn, fontSize: 12),
        ),
      ],
      const SizedBox(height: 12),
      _Panel(
        background: kConfigBg,
        borderColour: kHighlight,
        // Built into a Column rather than an inner ListView: AppScaffold already wraps the body in
        // a SingleChildScrollView, and a scrollable inside a scrollable has no bounded height.
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final d in state.devices) ...[
            if (d != state.devices.first) const Divider(color: kBorder, height: 20),
            _deviceRow(d),
          ],
        ]),
      ),
      if (policiesWithoutDevice(state.devices, state.policies).isNotEmpty) ...[
        const SizedBox(height: 8),
        _orphanRulesNote(state, policiesWithoutDevice(state.devices, state.policies)),
      ],
      if (state.merlin) _otherRules(state),
      const SizedBox(height: 8),
      const Text("Names come from your router's client list. Tap a name to change it.",
          textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 11)),
      const SizedBox(height: 8),
      _applyRow(),
      // AppScaffold pins HOME to the bottom over the scroll view, which clipped APPLY when the
      // list was scrolled fully down (B1 screenshot 2026-09-08).
      const SizedBox(height: 16),
    ]);
  }

  /// The default connection, above the device list.
  ///
  /// Same ground as the device list with a teal border on both, so the two panels read as one family
  /// rather than two unrelated boxes. Not kSurface - that is the header colour, and the panel
  /// disappeared into it (B2 and B3 feedback 2026-09-08).
  Widget _defaultPanel() {
    final defaultNote = _exitNote(null, forDefault: true);
    return _Panel(
      background: kConfigBg,
      borderColour: kHighlight,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(kDefaultConnectionLabel, style: TextStyle(color: kHighlight, fontSize: 12)),
        const SizedBox(height: 4),
        _PickerButton(
          keyValue: 'default_picker',
          label: _defaultLabel,
          changed: _stagedDefault != null,
          muted: defaultNote != null,
          onTap: _busy ? null : _pickDefault,
        ),
        if (defaultNote != null) ...[
          const SizedBox(height: 4),
          Text(defaultNote, key: const Key('default_exit'), style: const TextStyle(color: kWarn, fontSize: 12)),
        ],
        const SizedBox(height: 6),
        // Until build 480 this said assigned devices fall back to the default when their tunnel
        // drops. With the fail-closed guard they do not: they have no internet (ID-340).
        const Text(
          'Devices set to "default" use this. A device assigned to a tunnel never falls back to it: while '
          'that tunnel is down, the device has no internet.',
          style: TextStyle(color: kMuted, fontSize: 12),
        ),
      ]),
    );
  }

  /// ID-644: the rules no device matches, so a pin can't sit on an address with nothing to show it. Each has a REMOVE
  /// (ID-784): until then the only way to clear one was editing the router by hand. It stages the address to the
  /// default, as unpinning a device does, so APPLY's confirmation lists it and the same apply takes the rule out.
  Widget _orphanRulesNote(AssignmentState state, List<DevicePolicy> rules) {
    final list = rules.map((p) => '${p.ip} (${_labelForDevice(assignedIndexFor(state.policies, p.ip))})').join(', ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Rules for addresses no device has: $list. A rule keeps applying to whatever device is given that address.',
        key: const Key('orphan_rules_note'),
        style: const TextStyle(color: kWarn, fontSize: 12),
      ),
      for (final p in rules) _orphanRuleRow(state, p),
    ]);
  }

  /// One ownerless rule: its address and tunnel, and REMOVE, or once staged, that it goes at APPLY and KEEP (ID-784).
  Widget _orphanRuleRow(AssignmentState state, DevicePolicy p) {
    final staged = _staged.containsKey(p.ip);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Expanded(
          child: Text(
            staged
                ? '${p.ip}: removed when you APPLY'
                : '${p.ip}: ${_labelForDevice(assignedIndexFor(state.policies, p.ip))}',
            style: TextStyle(color: staged ? kWarn : kText, fontSize: 12),
          ),
        ),
        const SizedBox(width: 8),
        AppButton(
          keyValue: 'orphan_remove_${p.ip}',
          label: staged ? 'KEEP' : 'REMOVE',
          role: staged ? ButtonRole.dismiss : ButtonRole.destructive,
          fontSize: 12,
          onPressed: _busy ? null : () => setState(() => staged ? _staged.remove(p.ip) : _staged[p.ip] = null),
        ),
      ]),
    );
  }

  /// A row's note: where a stopped tunnel sends the traffic, then the address warning (ID-644).
  String? _rowNote(LanDevice d) {
    // Where a stopped tunnel sends the traffic says nothing about a device with none.
    final route = d.assignable && !_blocked(d) ? _guardNote(d) ?? _exitNote(_effectiveIndex(d)) : null;
    final pinned = d.ip != null && assignedIndexFor(_state!.policies, d.ip!) != null;
    final parts = [route, addressMismatchNote(d, pinned: pinned), _overrideNote(d)].whereType<String>().toList();
    return parts.isEmpty ? null : parts.join(' ');
  }

  Widget _deviceRow(LanDevice d) {
    final editing = _editingMac == d.mac;
    return _DeviceRow(
      device: d,
      name: _nameOf(d),
      nameChanged: _stagedNames.containsKey(d.mac),
      label: _labelForDevice(_effectiveIndex(d)),
      changed: _staged.containsKey(d.ip) || _stagedBlocks.containsKey(d.mac),
      blocked: _blocked(d),
      foreign: _isForeign(d),
      note: _rowNote(d),
      onTap: _busy || !d.assignable || _stagedDeletes.contains(d.mac) ? null : () => _pick(d),
      editing: editing,
      nameController: _nameCtrl,
      nameError: editing ? _nameError : null,
      onNameTap: _busy || _stagedDeletes.contains(d.mac) ? null : () => _startRename(d),
      onNameSubmitted: () => _submitRename(d),
      onNameCancel: _cancelRename,
      deleted: _stagedDeletes.contains(d.mac),
      // Stock only (ID-973 is Merlin), and only a device the live tables find offline (ID-971).
      onDelete: _busy || d.online || _state!.merlin ? null : () => _toggleDelete(d),
    );
  }

  // ── Deleting a stale record (ID-971) ─────────────────────────────────────────────
  //
  // Staged like a rename and written by APPLY. A device that holds a pin, a DHCP reservation or a Disabled setting is asked about
  // first, since the delete takes them with it (Andrew, 2026-12-20): CANCEL stages nothing. APPLY puts the unpin, the enable and the
  // reservation removal into the same request.

  Set<String> get _stagedDeletes => _c.stagedDeletes;

  /// What deleting [d] takes with it besides its record, in words for the popup and the confirmation.
  List<String> _deleteExtras(LanDevice d) {
    final ip = d.ip;
    final pinned = ip == null ? null : assignedIndexFor(_state!.policies, ip);
    return [
      if (pinned != null) 'its pin to ${_labelForIndex(pinned)}',
      if (d.reserved) 'its DHCP reservation${d.reservedIp == null ? '' : ' (${d.reservedIp})'}',
      if (_state!.isBlocked(d)) 'its Disabled setting, so it is no longer cut off from the internet',
    ];
  }

  Future<void> _toggleDelete(LanDevice d) async {
    if (_stagedDeletes.contains(d.mac)) {
      setState(() => _stagedDeletes.remove(d.mac));
      return;
    }
    final extras = _deleteExtras(d);
    if (extras.isNotEmpty) {
      final ok = await showDialog<bool>(context: context, builder: (_) => _DeleteDialog(name: _nameOf(d), extras: extras));
      if (ok != true || !mounted) return;
    }
    setState(() {
      // A delete replaces every other change staged for the device.
      _stagedDeletes.add(d.mac);
      _stagedNames.remove(d.mac);
      _stagedBlocks.remove(d.mac);
      final ip = d.ip;
      if (ip != null) _staged.remove(ip);
      if (_editingMac == d.mac) _editingMac = null;
    });
  }

  /// One row, two equal halves, both buttons at HOME's height so the three read as one set rather
  /// than three sizes stacked up the screen.
  ///
  /// Both are always shown and follow the pending state: with changes staged, DISCARD is red and
  /// APPLY teal; with none, both are grey and disabled. It was a Wrap, which put them side by side
  /// once a change was staged and stacked them before that - the widest label the screen ever shows
  /// is the idle APPLY 0 CHANGES, so the pair reflowed exactly when nothing was happening (ID-090).
  /// Expanded halves at the smaller label size hold the row at every width.
  Widget _applyRow() {
    final idle = _busy || _pendingCount == 0;
    return Row(children: [
      Expanded(
        child: AppButton(
          keyValue: 'device_discard',
          label: 'DISCARD CHANGES',
          role: ButtonRole.destructive,
          fullWidth: true,
          fontSize: 12,
          onPressed: idle ? null : () => setState(_c.clearStagedAssignments),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: AppButton(
          keyValue: 'device_apply',
          // 'APPLY 1' read as a step number rather than a count (B3 feedback).
          label: _pendingCount == 1 ? 'APPLY 1 CHANGE' : 'APPLY $_pendingCount CHANGES',
          fullWidth: true,
          fontSize: 12,
          onPressed: idle ? null : _apply,
        ),
      ),
    ]);
  }

  Future<void> _pickDefault() async {
    final chosen = await showDialog<Object?>(
      context: context,
      builder: (ctx) => _PickerDialog(
        title: kDefaultConnectionLabel,
        children: [
          _pickerTile(ctx, key: 'default_pick_internet', label: 'Internet', note: 'no VPN', value: 0),
          for (final p in _wireguardProfiles)
            _pickerTile(ctx,
                key: 'default_pick_${p.vpncStateIndex}',
                label: _labelForIndex(p.vpncStateIndex),
                note: _watchdogNote(p),
                active: _slotActive(p),
                value: p.vpncStateIndex),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _stagedDefault = chosen == _state!.defaultIndex ? null : chosen as int);
  }
}

/// The one picker note worth spotting in a list, so it is the one that is not grey.
const String kWatchdogActiveNote = 'watchdog active';

/// One device: `Name - IP` over the picker. The MAC stands in for a missing name rather than
/// occupying a line of its own, and only exceptional states earn a tag.
class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.name,
    required this.label,
    required this.changed,
    required this.foreign,
    required this.onTap,
    required this.nameController,
    required this.onNameSubmitted,
    required this.onNameCancel,
    this.note,
    this.nameChanged = false,
    this.blocked = false,
    this.editing = false,
    this.nameError,
    this.onNameTap,
    this.onDelete,
    this.deleted = false,
  });

  final LanDevice device;

  /// DELETE, or KEEP once staged (ID-971): null when the row is not offered one, which is every online row, and every row on Merlin.
  final VoidCallback? onDelete;

  /// Staged for deletion: the name is amber with a tag, and the picker is put away.
  final bool deleted;

  /// The name shown: a staged rename when there is one (ID-261).
  final String name;
  final String label;
  final bool changed, foreign, nameChanged, blocked, editing;
  final VoidCallback? onTap;

  final TextEditingController nameController;
  final String? nameError;
  final VoidCallback? onNameTap;
  final VoidCallback onNameSubmitted, onNameCancel;

  /// Where the traffic really goes when the tunnel is not running; null when it goes where the picker
  /// says.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final tags = _tags;
    // The name and its exceptions on the first line, the address and MAC on the second (ID-032). The MAC is what
    // tells apart two devices the router gives the same name, and what matches the router's own client list.
    final head = tags.isEmpty ? name : '$name - ${tags.join(' | ')}';
    final address = [if (device.ip != null) device.ip!, device.mac].join(' ');
    // The offline row is dimmed in two parts with DELETE between them, at the right of the name and address and level with their
    // middle, as Andrew placed it (2026-12-21): a button dimmed with its row reads as disabled.
    final dim = device.online ? 1.0 : 0.55;
    final top = Opacity(
      opacity: dim,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Teal, not the body grey: on a phone the whole screen read as one undifferentiated block
        // and the device names are what the eye needs to land on first (B1 feedback 2026-09-08).
        if (editing)
          _nameEditor()
        else
          GestureDetector(
            key: Key('name_${device.mac}'),
            behavior: HitTestBehavior.opaque,
            onTap: onNameTap,
            // Amber for a staged rename, as a staged picker is: not yet written.
            child: Text(head, style: TextStyle(color: nameChanged || deleted ? kWarn : kHighlight, fontSize: 13)),
          ),
        Text(
          address,
          key: Key('addr_${device.mac}'),
          style: const TextStyle(color: kMuted, fontSize: 12, fontFamily: 'monospace'),
        ),
      ]),
    );
    final heading = onDelete == null
        ? top
        : Row(crossAxisAlignment: CrossAxisAlignment.center, children: [Expanded(child: top), const SizedBox(width: 8), _deleteButton()]);
    final rest = Opacity(
      opacity: dim,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 4),
        if (device.assignable)
          _PickerButton(
              keyValue: 'row_${device.mac}',
              label: label,
              changed: changed,
              muted: note != null,
              blocked: blocked,
              onTap: onTap)
        else
          // The address line's colour, dimmed with the rest of an offline row. kHint, on top of that
          // dimming, was almost unreadable (ID-283).
          const Text('connect this device once to assign it', style: TextStyle(color: kMuted, fontSize: 12)),
        // Where the traffic really goes. The picker keeps naming the assignment - the pin is intact, and
        // enabling the tunnel restores it - so this is a note, never a change of value.
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(note!, key: Key('exit_${device.mac}'), style: const TextStyle(color: kWarn, fontSize: 12)),
        ],
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [heading, rest]);
  }

  /// The exceptions on the first line: the tags after the name.
  List<String> get _tags => [
        if (!device.reserved && device.assignable) 'DHCP',
        if (!device.online) 'offline',
        if (device.hasRandomisedMac) 'random MAC',
        if (deleted) 'deleted when you APPLY',
      ];

  /// DELETE, red and at the right of the name and address, and KEEP in grey once the delete is staged.
  Widget _deleteButton() => AppButton(
        keyValue: 'delete_${device.mac}',
        label: deleted ? 'KEEP' : 'DELETE',
        role: deleted ? ButtonRole.dismiss : ButtonRole.destructive,
        fontSize: 12,
        compact: true,
        onPressed: onDelete,
      );

  /// Edited in place (ID-261). Enter keeps the name; tapping anywhere else leaves it as it was.
  Widget _nameEditor() => TapRegion(
        onTapOutside: (_) => onNameCancel(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            enableIMEPersonalizedLearning: false,
            key: Key('name_field_${device.mac}'),
            controller: nameController,
            autofocus: true,
            textInputAction: TextInputAction.done,
            style: const TextStyle(color: kText, fontSize: 13),
            decoration: const InputDecoration(isDense: true, hintText: 'empty shows the name the router detected'),
            onSubmitted: (_) => onNameSubmitted(),
          ),
          if (nameError != null)
            Text(nameError!, key: Key('name_error_${device.mac}'), style: const TextStyle(color: kError, fontSize: 12))
          else
            const Text('Enter to keep it, up to $kMaxDeviceNameLength characters.', style: TextStyle(color: kMuted, fontSize: 11)),
        ]),
      );
}

class _PickerButton extends StatelessWidget {
  const _PickerButton(
      {required this.keyValue,
      required this.label,
      required this.changed,
      required this.onTap,
      this.muted = false,
      this.blocked = false});

  final String keyValue, label;

  /// [muted] greys a label whose tunnel is not running, so the note beneath it reads first.
  /// [blocked] shows "disabled" in red, whatever the assignment, which is kept underneath (ID-261).
  final bool changed, muted, blocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        key: Key(keyValue),
        style: OutlinedButton.styleFrom(
          // Amber for a staged change, never teal. The device name above is already teal, so a
          // teal picker made the whole row one colour and the pending state disappeared into it
          // (B2 feedback 2026-09-08). Amber also carries the right meaning: not yet written.
          foregroundColor: _foreground,
          // Grey, not kBorder: at kBorder the outline all but vanished and the picker read as text.
          side: BorderSide(color: changed ? kWarn : kMuted),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          alignment: Alignment.centerLeft,
        ),
        onPressed: onTap,
        child: Row(children: [
          Expanded(child: _labelWidget()),
          const Icon(Icons.arrow_drop_down, size: 18),
        ]),
      );

  Color get _foreground {
    if (changed) return kWarn;
    return muted ? kMuted : kText;
  }

  Widget _labelWidget() {
    if (blocked) {
      return Text.rich(
          const TextSpan(children: [
            TextSpan(text: 'disabled', style: TextStyle(color: kError)),
            TextSpan(text: ' - no Internet or VPN access', style: TextStyle(color: kMuted)),
          ]),
          key: Key('${keyValue}_disabled'),
          overflow: TextOverflow.ellipsis);
    }
    // A slot shows in its own colour, `default - wgc5:...` included (ID-515); Internet keeps the
    // button's colour, as does a staged change, in amber, and a muted row, in grey.
    if (changed || muted) return Text(label, overflow: TextOverflow.ellipsis);
    return SlotText(label, overflow: TextOverflow.ellipsis);
  }
}

class _ChangeLine {
  const _ChangeLine({required this.name, required this.from, required this.to});
  final String name, from, to;
}

/// The single confirmation. Every consequence appears here rather than being repeated per row, and
/// only the paragraphs that actually apply are shown.
class _ApplyDialog extends StatelessWidget {
  const _ApplyDialog({
    required this.lines,
    required this.reservationNames,
    required this.foreignNames,
    required this.restartsTunnels,
    this.tunnelWarnings = const [],
    this.scheduleWarning,
    this.randomMacNames = const [],
    this.deletesRecords = false,
  });

  /// Device records are being deleted (ID-971): the router's network scanner may be restarted for it.
  final bool deletesRecords;

  /// Schedules in the router's Time Scheduling that disabling a device would switch on (ID-261).
  final String? scheduleWarning;

  /// Devices being disabled whose MAC looks randomised: a new one gets their internet back.
  final List<String> randomMacNames;

  final List<_ChangeLine> lines;
  final List<String> reservationNames, foreignNames;

  /// What the tunnel check found about the tunnels this apply moves devices onto.
  final List<String> tunnelWarnings;

  /// True when the default connection is being changed. That is the one operation on this screen
  /// with a real cost - see DeviceAssignmentService._setDefaultConnection.
  final bool restartsTunnels;

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: kSurface,
        title: Text('Apply ${lines.length} change${lines.length == 1 ? '' : 's'}',
            style: const TextStyle(color: kText, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            for (final l in lines) ...[
              Text(l.name, style: const TextStyle(color: kText, fontSize: 13)),
              SlotText('${l.from} -> ${l.to}', style: const TextStyle(color: kMuted, fontSize: 12)),
              const SizedBox(height: 6),
            ],
            for (final w in tunnelWarnings) ...[
              const SizedBox(height: 8),
              Text(w, style: const TextStyle(color: kWarn, fontSize: 12)),
            ],
            if (reservationNames.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${reservationNames.join(', ')} will also be given a fixed address, because an '
                'assignment follows the address rather than the device. That reservation stays on '
                'your router afterwards; when you move the device off its tunnel, the app offers to remove it.',
                style: const TextStyle(color: kWarn, fontSize: 12),
              ),
            ],
            if (restartsTunnels) ...[
              const SizedBox(height: 8),
              const Text(
                'Changing the default connection stops and restarts your VPN tunnels, so anything '
                'using them loses its connection for about a minute. Assigning a device on its own '
                'does not do this.',
                style: TextStyle(color: kWarn, fontSize: 12),
              ),
            ],
            if (deletesRecords) ...[
              const SizedBox(height: 8),
              const Text(
                "Deleting a record stops and restarts the router's network scanner when the router holds it, which leaves the router's "
                'own network map empty for about 30 seconds while this app waits. The device comes back by itself if it connects again. '
                'Entries it may have in the router\'s QoS, wake-on-LAN and wireless MAC filter lists are left as they are.',
                key: Key('apply_delete_note'),
                style: TextStyle(color: kWarn, fontSize: 12),
              ),
            ],
            if (scheduleWarning != null) ...[
              const SizedBox(height: 8),
              Text(scheduleWarning!, key: const Key('apply_schedule_warning'), style: const TextStyle(color: kWarn, fontSize: 12)),
            ],
            if (randomMacNames.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${joinNames(randomMacNames)} ${randomMacNames.length == 1 ? 'uses' : 'use'} a random MAC address. '
                'Disabling follows the address, so when it changes, the internet comes back.',
                style: const TextStyle(color: kWarn, fontSize: 12),
              ),
            ],
            if (foreignNames.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${foreignNames.join(', ')} is currently on a VPN this app does not manage. '
                'Continuing replaces that assignment.',
                style: const TextStyle(color: kWarn, fontSize: 12),
              ),
            ],
          ]),
        ),
        actions: dialogActions(kHelpDevices, [
          AppButton(label: _kCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(context, false)),
          AppButton(keyValue: 'apply_confirm', label: 'APPLY', onPressed: () => Navigator.pop(context, true)),
        ]),
      );
}

/// DELETE's popup, for a device that holds a pin, a DHCP reservation or a Disabled setting (ID-971): the delete takes them with it, and
/// CANCEL stages nothing. A plain stale record is staged without asking, and APPLY's confirmation lists it.
class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog({required this.name, required this.extras});

  final String name;

  /// What goes with the record, in words that finish "It also removes ...".
  final List<String> extras;

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: kSurface,
        title: Text('Delete $name?', style: const TextStyle(color: kText, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text(
              "Deleting takes this device's record out of your router's lists, as the ASUS app's delete does. It comes back by itself "
              'if the device connects again.',
              style: TextStyle(color: kMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            const Text('It also removes:', style: TextStyle(color: kText, fontSize: 13)),
            for (final e in extras) SlotText('- $e', key: Key('delete_extra_${extras.indexOf(e)}'), style: const TextStyle(color: kWarn, fontSize: 12)),
          ]),
        ),
        actions: dialogActions(kHelpDevicesDelete, [
          AppButton(keyValue: 'delete_cancel', label: _kCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(context, false)),
          AppButton(keyValue: 'delete_confirm', label: 'DELETE', role: ButtonRole.destructive, onPressed: () => Navigator.pop(context, true)),
        ]),
      );
}

/// A device an APPLY moves off a tunnel that holds a reservation, as the removal popup offers it (ID-811).
class ReservationChoice {
  const ReservationChoice({required this.mac, required this.name, required this.ip, required this.appShaped});
  final String mac, name, ip;

  /// In the app's own form, so pre-ticked; one made in the router's web page usually has a name and starts unticked.
  final bool appShaped;
}

/// The removal popup (ID-811): every device leaving a tunnel that holds a reservation, a tick box each. OK returns the ticked
/// MACs, which may be none; CANCEL returns null, which cancels the whole APPLY.
class ReservationRemovalDialog extends StatefulWidget {
  const ReservationRemovalDialog({super.key, required this.choices});
  final List<ReservationChoice> choices;

  @override
  State<ReservationRemovalDialog> createState() => _ReservationRemovalDialogState();
}

class _ReservationRemovalDialogState extends State<ReservationRemovalDialog> {
  late final Set<String> _ticked = {for (final c in widget.choices) if (c.appShaped) c.mac};

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: kSurface,
        title: Text('Remove ${widget.choices.length == 1 ? 'its fixed address' : 'their fixed addresses'}?',
            style: const TextStyle(color: kText, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(
              '${widget.choices.length == 1 ? 'This device is' : 'These devices are'} leaving a VPN tunnel. A tunnel needs a '
              'fixed address (a DHCP reservation) on your router, and the default connection and Internet do not. Ticked ones '
              'are removed when you apply; a device keeps its address until its lease renews.',
              style: const TextStyle(color: kMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (final c in widget.choices)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Checkbox(
                  key: Key('release_reservation_${c.mac}'),
                  value: _ticked.contains(c.mac),
                  activeColor: kHighlight,
                  checkColor: kOnPrimary,
                  side: const BorderSide(color: kMuted),
                  onChanged: (v) => setState(() => v == true ? _ticked.add(c.mac) : _ticked.remove(c.mac)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name, style: const TextStyle(color: kText, fontSize: 13)),
                      Text('${c.ip}, ${c.appShaped ? 'made by this app' : 'made on your router'}',
                          style: const TextStyle(color: kMuted, fontSize: 12)),
                    ]),
                  ),
                ),
              ]),
          ]),
        ),
        actions: dialogActions(kHelpDevices, [
          AppButton(
              keyValue: 'release_reservations_cancel', label: _kCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(context)),
          AppButton(keyValue: 'release_reservations_ok', label: 'OK', onPressed: () => Navigator.pop(context, Set.of(_ticked))),
        ]),
      );
}

/// A grouped block on its own ground, so the router-wide setting and the per-device list read as
/// two things rather than one long column of text.
class _Panel extends StatelessWidget {
  const _Panel({required this.background, required this.child, this.borderColour = kBorder});

  final Color background, borderColour;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: borderColour),
          borderRadius: BorderRadius.circular(8),
        ),
        child: child,
      );
}

/// A centred picker. Scrolls internally and is capped, so a router with five slots and a long
/// region name still fits on a small screen with a large system font.
class _PickerDialog extends StatelessWidget {
  const _PickerDialog({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: kSurface,
        title: SlotText(title, style: const TextStyle(color: kHighlight, fontSize: 15)),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: children),
        ),
        actions: dialogActions(kHelpDevices, [AppButton(label: _kCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(context))]),
      );
}

/// Shown for the duration of an apply. Centred and non-dismissible, because changing the default
/// connection stops the tunnels and takes several seconds - long enough that a static screen
/// reads as nothing having happened.
class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog();

  @override
  Widget build(BuildContext context) => const PopScope(canPop: false, child: ApplyingPanel());
}
