// widgets/router_slots_screen.dart - Shared SSH-credentials form + CONNECT for the two router screens.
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
// Both the "Manage router" (2.1.2) and "Watchdog WireGuard management" (2.1.3) screens reduce to: collect
// the router IP / SSH credentials (pre-filled from the shared session), connect, fetch the slots,
// then open the parameterised SlotModal in the appropriate mode.

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import 'app_button.dart';
import 'package:flutter/services.dart';

import '../firmware.dart';
import '../l10n.dart';
import '../default_connection.dart' show defaultConnectionOf;
import '../pia_service.dart';
import '../router_slot_service.dart';
import '../router_watchdog.dart';
import '../router_session.dart' show routerConnectMessage;
import '../session_controller.dart';
import 'app_drawer.dart' show navigateToDestination;
import 'app_scaffold.dart';
import 'common_fields.dart';
import 'error_presenter.dart';
import 'firmware_notice.dart';
import 'helper_offer.dart';
import 'slot_modal.dart';
import '../plain_error.dart';

/// Outcome of the firmware gate. Carries what to show rather than showing it, so the connect
/// spinner can be cleared before any dialog is awaited.
class _FirmwareGate {
  final bool passed;
  final String? errorMessage; // system error (detection failed)
  final MissingHelpers missing; // stock helper binaries that are absent, or older than the app's pin

  /// False when the look for the helpers was left out, which is while the app is locked (ID-1290).
  final bool helpersChecked;

  const _FirmwareGate.ok({this.helpersChecked = true})
      : passed = true,
        errorMessage = null,
        missing = MissingHelpers.none;
  const _FirmwareGate.error(this.errorMessage)
      : passed = false,
        helpersChecked = false,
        missing = MissingHelpers.none;
  const _FirmwareGate.unsupported()
      : passed = false,
        helpersChecked = false,
        errorMessage = null,
        missing = MissingHelpers.none;
  const _FirmwareGate.missingHelpers(this.missing)
      : passed = false,
        helpersChecked = true,
        errorMessage = null;

  /// Explains a failure the app can do nothing about. Missing helpers are offered instead ([offerHelpers]).
  Future<void> present(BuildContext context, SessionController c) =>
      errorMessage != null ? AppErrors.system(context, c, errorMessage!) : showUnsupportedFirmwareNotice(context, c);
}

class RouterSlotsScreen extends StatefulWidget {
  final SlotModalMode mode;
  // Test seams.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;
  final PiaService? piaService;
  final RouterSlotService Function(SSHClient)? slotServiceFactory;
  final RouterWatchdog Function(SSHClient)? watchdogServiceFactory;

  const RouterSlotsScreen({
    super.key,
    required this.mode,
    this.testClientFactory,
    this.piaService,
    this.slotServiceFactory,
    this.watchdogServiceFactory,
  });

  @override
  State<RouterSlotsScreen> createState() => _RouterSlotsScreenState();
}

class _RouterSlotsScreenState extends State<RouterSlotsScreen> {
  final _ipCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _sshVisible = false, _connecting = false, _prefilled = false;

  /// Null until CONNECT succeeds; the slot list once it has. This screen IS the slot list
  /// afterwards - it does not push one - so the back button leaves for the menu rather than
  /// returning the user to a login form that has already done its job.
  RouterSlots? _slots;

  /// Whether the helpers were looked for when it did, which the slot list needs to know (ID-1290).
  bool _helpersChecked = false;

  /// True from the first frame of a re-entry that will reconnect on its own, false once that
  /// attempt has either produced a slot list or failed and left the form to be used.
  bool _autoConnecting = false;

  late SessionController _c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c = SessionScope.of(context);
    if (!_prefilled) {
      _prefilled = true;
      // Defaults for a fresh session; never overwrite values the user already entered.
      // routerIpPrefill is session value, then the address remembered from a previous session,
      // then the ASUS factory default.
      _ipCtrl.text = _c.routerIpPrefill;
      // Left BLANK when the session has no username yet. A password manager will not overwrite a
      // field that already has content, so prefilling 'admin' cost a manual clear before every
      // autofill. Reported on the assignment screen (B3, 2026-09-08), fixed there, and it came
      // back here in 414 - the two screens had the same line and only one of them was changed.
      _userCtrl.text = _c.sshUsername;
      _passCtrl.text = _c.sshPassword;
      _c.routerIp = _ipCtrl.text;
      _c.sshUsername = _userCtrl.text;
      _ipCtrl.addListener(_sync);
      _userCtrl.addListener(_sync);
      _passCtrl.addListener(_sync);

      // If we already connected this session, re-connect and go straight to the slot list. The
      // flag is set HERE, synchronously, so the very first frame shows the reconnect placeholder
      // rather than a login form asking for credentials the app already holds and is already using.
      if (_c.routerConnected && _canConnect) {
        _autoConnecting = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onConnect();
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_ipCtrl, _userCtrl, _passCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  // Mirror SSH credentials into the shared session so the other router screen pre-fills them.
  void _sync() {
    _c.routerIp = _ipCtrl.text;
    _c.sshUsername = _userCtrl.text;
    _c.sshPassword = _passCtrl.text;
    setState(() {});
  }

  bool get _canConnect => _ipCtrl.text.trim().isNotEmpty && _userCtrl.text.trim().isNotEmpty && _passCtrl.text.trim().isNotEmpty;

  // The shared session, not a fresh client: one handshake and one dropbear login line per app
  // session instead of per action. A dropped connection used to self-heal by virtue of the next
  // action reconnecting; RouterSession.run now does that explicitly, with one retry.
  Future<SSHClient> _connect() async {
    final ip = _ipCtrl.text.trim(), user = _userCtrl.text.trim(), pass = _passCtrl.text;
    return _c.routerSession(
        () => widget.testClientFactory != null ? widget.testClientFactory!(ip, user, pass) : openSshClient(ip, user, pass));
  }

  RouterSlotService _slotSvc(SSHClient c) => widget.slotServiceFactory?.call(c) ?? RouterSlotService(c, onLog: _c.onLog);

  // Firmware detection + the stock precondition checks. Pure SSH work: the outcome is reported
  // back so the caller can present it once the connect spinner has been cleared.
  //
  // Detection runs once per app session; any failure leaves the flag unset so the next navigation
  // to a router screen retries it.
  Future<_FirmwareGate> _checkFirmware(RouterSlotService svc) async {
    if (!firmwareDetected) {
      final String tag;
      try {
        tag = await svc.readFirmwareTag();
      } catch (e) {
        return _FirmwareGate.error(currentL10n.firmwareUnknown(plainError(e)));
      }
      final detected = classifyFirmwareTag(tag);
      if (detected == null) return const _FirmwareGate.unsupported();
      setRouterFirmware(detected);
      _c.logEntry(currentL10n.firmwareDetected(detected.name));
    }

    if (!isStockFirmware) return const _FirmwareGate.ok();

    // ENTITLEMENT BEFORE DEPENDENCIES. A locked user is welcome to look at their router, but must
    // never be told "jq is missing" or offered an install: that is work on their hardware, for a
    // feature they cannot use, in answer to a question they did not ask. They see the paywall when
    // they reach for something instead. Do not reorder - a later refactor will want to. The slot list makes the check once
    // they have bought it (ID-1290).
    if (!_c.isUnlocked) return const _FirmwareGate.ok(helpersChecked: false);

    // The manage screen never sends email, so it does not need the mail binary.
    final missing = await MissingHelpers.read(svc, needMailsend: widget.mode.needsMailsend);
    return missing.isEmpty ? const _FirmwareGate.ok() : _FirmwareGate.missingHelpers(missing);
  }

  /// [justInstalled] carries the binary paths an install has just written, so a gate that now
  /// passes can say so. Without it the app log ended a successful install with the red "Unable to
  /// locate" notice from before it and nothing afterwards (ID-097).
  Future<void> _onConnect({List<String>? justInstalled}) async {
    // Nothing here is typed into, and a dialog closing restores focus to whatever had it last -
    // so without this the keyboard reopens over the connect spinner on a field the user has
    // finished with.
    FocusScope.of(context).unfocus();
    setState(() => _connecting = true);
    _c.logEntry(currentL10n.connectingSsh(_ipCtrl.text.trim()));
    RouterSlots? slots;
    _FirmwareGate? gate;
    String? connectError, connectErrorDetail;
    try {
      (gate, slots) = await _connectAndRead(justInstalled);
    } catch (e) {
      // Plain English on screen, the raw exception in the log (ID-108).
      connectErrorDetail = routerConnectMessage(e, _ipCtrl.text) == null ? null : e.toString();
      connectError = routerConnectMessage(e, _ipCtrl.text) ??
          currentL10n.sshError(plainError(e));
    } finally {
      // Both flags together: on the failure paths below the user needs the form, and this is the
      // point at which it stops being a lie to show it.
      if (mounted) {
        setState(() {
          _connecting = false;
          _autoConnecting = false;
        });
      }
    }
    if (!mounted) return;

    // Spinner is off, so it is safe to await a modal (see .claude/CONTEXT.md, "Async + UI").
    if (connectError != null) return AppErrors.system(context, _c, connectError, logDetail: connectErrorDetail);
    if (gate != null && !gate.passed) return _gateFailed(gate);
    if (slots == null) return;

    // Shown IN PLACE, not pushed and not in a dialog. This screen is the connect form until it has
    // connected and the slot list afterwards, which is exactly how the device assignment screen
    // works - and it is what makes the back button leave for the menu rather than dropping the
    // user back on a spent login form. 418 pushed a second route and got that wrong; 419 does not
    // navigate at all, so there is no extra route to name, to observe, or to go back to.
    //
    // enterModal/exitModal are deliberately not called: modalDepth says something is stacked OVER
    // a screen, and this is the screen.
    setState(() {
      _slots = slots;
      _helpersChecked = gate?.helpersChecked ?? false;
    });
  }

  /// Connects, proves the login, checks the firmware and helpers, and reads the slots when the
  /// check passed. Throws on a connection failure, which the caller reports.
  Future<(_FirmwareGate, RouterSlots?)> _connectAndRead(List<String>? justInstalled) async {
    final client = await _connect();
    // Force the connection HERE, so a bad address or a refused login is reported as what it is.
    // RouterSession connects lazily, so `_connect()` does no I/O - the first command did, which
    // meant a connection failure surfaced inside _checkFirmware and was relabelled "Unable to
    // determine router firmware type". Only on the first connect of a session, since after that
    // the firmware is cached and the probe is skipped - which is why the same mistake reported
    // two different errors depending on what had happened earlier.
    await client.authenticated;
    // The login is proven here, whatever the firmware and helper checks below decide: remember the
    // address and offer to save the credentials now. After the checks, a NOT NOW at the helper
    // install prompt stored neither (ID-201). A wrong address still never gets this far.
    await _c.rememberRouterIp(_ipCtrl.text.trim());
    TextInput.finishAutofillContext();
    final svc = _slotSvc(client);
    // Detection has to precede fetchSlots: on stock the slot list comes from vpnc_clientlist.
    final gate = await _checkFirmware(svc);
    if (!gate.passed) return (gate, null);
    if (justInstalled != null && justInstalled.isNotEmpty) {
      _c.logEntry(currentL10n.installedAll(justInstalled.reduce(currentL10n.listAnd)), isSuccess: true);
    }
    final slots = await svc.fetchSlots();
    _c.routerConnected = true; // remember the successful connect for auto-reconnect on re-entry
    return (gate, slots);
  }

  /// The firmware or helper check failed: offer what the app can fix, explain the rest.
  Future<void> _gateFailed(_FirmwareGate gate) async {
    // Missing helpers are the one gate failure the app can do something about, so offer rather than just explaining.
    // Everything else still just explains.
    if (gate.missing.isEmpty) return gate.present(context, _c);
    final outcome = await offerHelpers(context, _c, gate.missing, connect: _connect, busy: (on) {
      if (mounted) setState(() => _connecting = on);
    });
    if (!mounted) return;
    switch (outcome) {
      // Retry the gate, do not assume.
      case HelperOutcome.installed:
        return _onConnect(justInstalled: gate.missing.paths);
      case HelperOutcome.askAgain:
        return _onConnect();
      // Declining ends at the main menu: left here, the screen showed the login form again, which read as being asked to
      // log in a second time (ID-252).
      case HelperOutcome.declined:
        return _leaveForMenu();
      case HelperOutcome.failed:
        return;
    }
  }

  /// Back to the main menu, after the user has declined what this screen needs to go on.
  void _leaveForMenu() {
    if (mounted) navigateToDestination(context, _c, AppDestination.menu);
  }

  @override
  Widget build(BuildContext context) {
    // Three states of one screen. SlotModal brings its own AppScaffold, so there is no nesting.
    final slots = _slots;
    if (slots == null && _autoConnecting) {
      return const AppScaffold(fillViewport: true, child: ReconnectingBody());
    }
    if (slots != null) {
      return SlotModal(
        mode: widget.mode,
        controller: _c,
        connect: _connect,
        initialSlots: slots,
        helpersChecked: _helpersChecked,
        piaService: widget.piaService ?? PiaService(defaultConnection: () => defaultConnectionOf(_c)),
        slotServiceFactory: widget.slotServiceFactory,
        watchdogServiceFactory: widget.watchdogServiceFactory,
      );
    }
    return AppScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RouterIpField(controller: _ipCtrl),
          const SizedBox(height: 12),
          // The router IP stays outside the group - it is not a secret, and a password manager
          // has no business filling it.
          AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SshUsernameField(controller: _userCtrl),
                const SizedBox(height: 12),
                SshPasswordField(
                  controller: _passCtrl,
                  visible: _sshVisible,
                  onToggle: () => setState(() => _sshVisible = !_sshVisible),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              keyValue: 'connect_router',
              label: context.l10n.buttonConnectRouter,
              busy: _connecting,
              onPressed: (_connecting || !_canConnect) ? null : _onConnect,
            ),
          ),
        ],
      ),
    );
  }
}
