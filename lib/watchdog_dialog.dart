// watchdog_dialog.dart - EDIT form for a slot's watchdog parameters (spec 2.1.3).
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
// This is the slot modal's CREATE/EDIT action for the watchdog screen. SAVE & DEPLOY writes the
// watchdog parameters - and, when the watchdog is not yet active or the region has changed, the region
// chosen on the form as wgcN_desc - to NVRAM and then deploys the script + cron via
// RouterWatchdog.deployWatchdog — this is the only
// path that brings a watchdog up, so there is no separate ENABLE action.

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'widgets/app_button.dart';
import 'widgets/applying_panel.dart';

import 'app_colors.dart';
import 'app_language.dart' show kAppLanguages, resolveLanguageCode;
import 'widgets/language_dialog.dart' show languageCodesByName;
import 'l10n.dart';
import 'firmware.dart';
import 'default_connection.dart' show defaultConnectionOf;
import 'entitlement.dart';
import 'pia_service.dart';
import 'input_checks.dart' show addressesIn;
import 'router_slot_service.dart' show dnsAddressesIn, dnsSharedWithRouter, kSlotDescPrefix, slotDescFor, slotLabel;
import 'router_watchdog.dart';
import 'session_controller.dart';
import 'watchdog_email.dart';
import 'widgets/app_scaffold.dart';
import 'widgets/common_fields.dart';
import 'widgets/error_presenter.dart';
import 'widgets/region_picker_sheet.dart';
import 'plain_error.dart';
import 'widgets/slot_text.dart';
import 'help_anchors.dart';
import 'widgets/help_button.dart';

class WatchdogDialog extends StatefulWidget {
  final int slotIndex;
  final String regionDesc; // wgcN_desc (read-only display)
  final bool slotIsEmpty; // drives the region-selection / overwrite-warning flow
  final SessionController controller; // app-wide log + error presentation
  final String piaUsername, piaPassword; // pre-fill from the session login
  final Future<SSHClient> Function() connect; // captures router ip/user/pass
  final PiaService? piaService; // region listing (defaults to a real PiaService)

  /// The router's own encrypted-DNS servers, so the DNS field can say when the two overlap (ID-005).
  final Set<String> routerDotServers;

  /// Every OTHER configured slot's DNS, by slot. A watchdog lookup sent to one of these addresses
  /// goes through that slot's tunnel, and breaks when it does (ID-221).
  final Map<int, String> otherSlotDns;

  /// Every OTHER slot's watchdog's encrypted-DNS addresses, by slot. Made this slot's DNS servers,
  /// one of them is routed into this slot, and that watchdog's lookups with it (ID-609).
  final Map<int, Set<String>> otherWatchdogDohServers;
  final RouterWatchdog Function(SSHClient)? serviceFactory; // test seam

  const WatchdogDialog({
    super.key,
    required this.slotIndex,
    required this.regionDesc,
    required this.slotIsEmpty,
    required this.controller,
    required this.connect,
    this.piaUsername = '',
    this.piaPassword = '',
    this.piaService,
    this.serviceFactory,
    this.routerDotServers = const {},
    this.otherSlotDns = const {},
    this.otherWatchdogDohServers = const {},
  });

  @override
  State<WatchdogDialog> createState() => _WatchdogDialogState();
}

class _WatchdogDialogState extends State<WatchdogDialog> {
  /// The PIA region, chosen on the form. Pre-filled with the slot's own, so saving an active watchdog
  /// without touching it keeps the tunnel it has.
  late final _regionCtrl = TextEditingController(text: _regionIdOf(widget.regionDesc));
  final _intervalCtrl = TextEditingController(text: '5');
  final _primaryCtrl = TextEditingController(text: '8.8.8.8');
  final _secondaryCtrl = TextEditingController(text: '1.1.1.1');

  /// Where the watchdog's own lookups go (ID-076). Prefilled with the default and overridable,
  /// because the right answer depends on what the rest of the router is doing: the one thing that
  /// must not happen is picking an address a slot uses, which would route the watchdog's lookups
  /// into the tunnel it exists to repair.
  late final _dohUrlCtrl = TextEditingController(text: kDefaultDohResolver.url);
  late final _dohIpCtrl = TextEditingController(text: kDefaultDohResolver.ip);

  /// The slot's DNS servers (ID-126). Pre-filled with the slot's own when it has them, and with
  /// the session default when it does not - which is what MANAGE CREATE does, and what a slot built
  /// from this form never got.
  late final _dnsCtrl = TextEditingController(text: _c.dns);
  final _piaUserCtrl = TextEditingController();
  final _piaPassCtrl = TextEditingController();
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController(text: 'cfg-pia-wg alert');
  final _smtpServerCtrl = TextEditingController();
  final _smtpUserCtrl = TextEditingController();
  final _smtpPassCtrl = TextEditingController();

  bool _emailEnabled = false;

  /// The language of this watchdog's emails (ID-1051): a new one starts on the phone's, not the one picked in SETTINGS; a saved
  /// one on what was saved.
  String _emailLanguage = resolveLanguageCode('', WidgetsBinding.instance.platformDispatcher.locales);
  bool _loading = false;

  /// Set with [_loading] while SAVE & DEPLOY changes the router: the overlay then says so (ID-246).
  bool _applying = false;
  bool _loadingRegions = false;

  /// The SAVE button, so a save can scroll its own spinner into view. The dialog scrolls, and with
  /// the keyboard up the button sits below the fold - which is what made a save look inert.
  bool _jqMissing = false;

  /// Stock only: the init directory Download Master provides (ARCHITECTURE 7.4). Without it a watchdog
  /// deploys and then loses its cron entries at the next reboot, so it is a precondition, not a warning.
  bool _bootDirMissing = false;

  /// True once the router has said whether it is ready.
  bool _checked = false;
  bool _piaPassVisible = false;
  bool _smtpPassVisible = false;
  WatchdogStatus? _status;

  SessionController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _wipesAtOpen = _c.wipes;
    _piaUserCtrl.text = widget.piaUsername;
    _piaPassCtrl.text = widget.piaPassword;
    // The DoH note depends on both fields, and it only changed on some unrelated rebuild (ID-144).
    _dnsCtrl.addListener(_onDnsChanged);
    _dohIpCtrl.addListener(_onDnsChanged);
    _load();
  }

  void _onDnsChanged() {
    if (mounted) setState(() {});
  }

  // Mirrors the PIA credentials back into the session so every other screen and dialog that needs
  // them pre-fills, the same way the SSH credentials are retained (see session_controller.dart).
  // Non-empty guards only: closing this dialog with a blank field must not discard a credential we
  // already know. Volatile like the rest of the session — SessionController.wipeAll clears it.
  void _rememberPiaCreds() {
    final user = _piaUserCtrl.text.trim();
    final pass = _piaPassCtrl.text;
    if (user.isNotEmpty) _c.piaUsername = user;
    if (pass.isNotEmpty) _c.piaPassword = pass;
  }

  EmailSettings get _emailOnForm => EmailSettings(
        from: _fromCtrl.text.trim(),
        to: _toCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        smtpServer: _smtpServerCtrl.text.trim(),
        smtpUser: _smtpUserCtrl.text.trim(),
        smtpPass: _smtpPassCtrl.text,
      );

  // Every email field, the SMTP server and port included, from one source (ID-050).
  void _applyEmail(EmailSettings e) {
    _fromCtrl.text = e.from;
    _toCtrl.text = e.to;
    if (e.subject.isNotEmpty) _subjectCtrl.text = e.subject;
    _smtpServerCtrl.text = e.smtpServer;
    _smtpUserCtrl.text = e.smtpUser;
    _smtpPassCtrl.text = e.smtpPass;
  }

  // Kept for the next watchdog's form, like the PIA credentials. A form with no server and no recipient
  // leaves what the session already knows alone.
  void _rememberEmail() {
    final e = _emailOnForm;
    if (!e.isEmpty) _c.watchdogEmail = e;
  }

  /// The wipes before this form opened: CLEAR closes it, and it must not put back what was just wiped (ID-1181).
  int _wipesAtOpen = 0;

  @override
  void dispose() {
    // Runs on every exit path (SAVE, CLOSE, barrier dismiss), so whatever was typed is retained.
    if (_c.wipes == _wipesAtOpen) {
      _rememberPiaCreds();
      _rememberEmail();
    }
    for (final c in [
      _regionCtrl,
      _intervalCtrl,
      _primaryCtrl,
      _secondaryCtrl,
      _dnsCtrl,
      _dohUrlCtrl,
      _dohIpCtrl,
      _piaUserCtrl,
      _piaPassCtrl,
      _fromCtrl,
      _toCtrl,
      _subjectCtrl,
      _smtpServerCtrl,
      _smtpUserCtrl,
      _smtpPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The spinner while SAVE & DEPLOY asks PIA about the region and the login, before anything is
  /// written. Each can take up to 10 or 20 seconds when PIA is slow, and without it the form looked
  /// hung (WD-21, 2026-09-29). Cleared before the caller shows anything, so no dialog opens over it.
  Future<T> _whileChecking<T>(Future<T> Function() check) async {
    setState(() => _loading = true);
    try {
      return await check();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Runs the operation on the session's shared SSH connection. Nothing is closed here: the
  // connection outlives this dialog, and closing it would break the next action.
  Future<T?> _withService<T>(Future<T> Function(RouterWatchdog) op, {bool applying = false}) async {
    setState(() {
      _loading = true;
      _applying = applying;
    });
    try {
      final client = await widget.connect();
      final svc = (widget.serviceFactory ?? (c) => RouterWatchdog(c, onLog: _c.onLog))(client);
      return await op(svc);
    } catch (e) {
      if (mounted) await AppErrors.system(context, _c, currentL10n.wdError(plainError(e)));
      return null;
    } finally {
      if (mounted) setState(() => _loading = _applying = false);
    }
  }

  Future<void> _load() async {
    await _withService((svc) async {
      final jq = await svc.isJqInstalled();
      final bootReady = await svc.isBootPersistenceReady();
      final status = await svc.getWatchdogStatus(widget.slotIndex);
      final cfg = await svc.loadConfig(widget.slotIndex);
      // ID-050: the slot's own email settings, else the session's, else the lowest-numbered other slot's. The
      // other slots cost a round trip, so they are read only when the first two have nothing.
      final own = EmailSettings(
        from: cfg.emailFrom,
        to: cfg.emailTo,
        subject: cfg.emailSubject,
        smtpServer: cfg.smtpServer,
        smtpUser: cfg.smtpUsername,
        smtpPass: cfg.smtpPassword,
      );
      final prefill = firstEmailSettings(slot: widget.slotIndex, own: own, session: _c.watchdogEmail) ??
          firstEmailSettings(slot: widget.slotIndex, others: await svc.readEmailSettings());
      if (!mounted) return;
      setState(() {
        _checked = true;
        _jqMissing = !jq;
        _bootDirMissing = !bootReady;
        _status = status;
        _applyConfig(cfg);
        if (own.isEmpty && prefill != null) _applyEmail(prefill);
      });
    });
    if (!mounted) return;
    if (_jqMissing) {
      await AppErrors.system(context, _c, currentL10n.wdNoJq(_jqLabel));
    } else if (_bootDirMissing) {
      await AppErrors.system(context, _c, kBootDirMissingMessage);
    }
  }

  // Names the actual path on stock, where jq lives outside $PATH and the user installs it by hand.
  String get _jqLabel => isStockFirmware ? kStockJqPath : 'jq';

  /// Blocked, not warned about: a watchdog with no boot persistence stops at the next power cut
  /// and says nothing, which is worse than never having deployed one.
  bool get _blocked => _jqMissing || _bootDirMissing;

  void _applyConfig(WatchdogConfig c) {
    _intervalCtrl.text = '${c.cronIntervalMinutes}';
    if (c.primaryIp.isNotEmpty) _primaryCtrl.text = c.primaryIp;
    if (c.secondaryIp.isNotEmpty) _secondaryCtrl.text = c.secondaryIp;
    if (c.slotDns.trim().isNotEmpty) _dnsCtrl.text = c.slotDns;
    // A watchdog deployed before build 454 has neither, and gets the default rather than nothing.
    if (c.dohUrl.trim().isNotEmpty) _dohUrlCtrl.text = c.dohUrl;
    if (c.dohIp.trim().isNotEmpty) _dohIpCtrl.text = c.dohIp;
    if (widget.piaUsername.isEmpty && c.piaUsername.isNotEmpty) _piaUserCtrl.text = c.piaUsername;
    if (widget.piaPassword.isEmpty && c.piaPassword.isNotEmpty) _piaPassCtrl.text = c.piaPassword;
    _emailEnabled = c.emailAlertsEnabled;
    _fromCtrl.text = c.emailFrom;
    _toCtrl.text = c.emailTo;
    if (c.emailSubject.isNotEmpty) _subjectCtrl.text = c.emailSubject;
    if (c.emailLanguage.isNotEmpty) _emailLanguage = c.emailLanguage;
    _smtpServerCtrl.text = c.smtpServer;
    _smtpUserCtrl.text = c.smtpUsername;
    _smtpPassCtrl.text = c.smtpPassword;
    // Credentials recovered from NVRAM count as session-known too, so a user who never typed them
    // still gets them pre-filled elsewhere.
    _rememberPiaCreds();
  }

  /// Where the WATCHDOG's own lookups go - not the slot's DNS, which is the field above it, and
  /// the two are easy to confuse. This one is the router asking "where is PIA"; that one is a
  /// pinned device asking "where is anything" (ID-076).
  Widget _dohPicker() {
    final known = kDohResolvers.firstWhere(
      (r) => r.url == _dohUrlCtrl.text.trim() && r.ip == _dohIpCtrl.text.trim(),
      orElse: () => DohResolver(currentL10n.dohOther, '', ''),
    );
    // The clash that matters: an address this slot also uses for its DNS is routed into this
    // slot's tunnel, so a broken tunnel would take the watchdog's own lookups with it.
    // Every address in the field, against every place it could collide: one field can hold two
    // addresses, and compared as one string they never matched anything (ID-221).
    final dohIps = addressesIn(_dohIpCtrl.text);
    final clashSlot = dohIps.any(dnsAddressesIn(_dnsCtrl.text).contains);
    final clashRouter = dohIps.any(widget.routerDotServers.contains);
    final clashOthers = [
      for (final e in widget.otherSlotDns.entries)
        if (e.key != widget.slotIndex && dohIps.any(dnsAddressesIn(e.value).contains)) e.key,
    ]..sort();
    final clash = clashSlot || clashRouter || clashOthers.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(context.l10n.dohTitle, style: const TextStyle(color: kHighlight, fontSize: 12)),
      const SizedBox(height: 4),
      DropdownButtonFormField<String>(
        key: const Key('wd_doh_choice'),
        initialValue: known.url.isEmpty ? '' : known.url,
        // Without this the menu sizes to its longest label and overflows a narrow phone.
        isExpanded: true,
        // A long choice takes a second line in the list; the closed box has a fixed height, so there it shrinks (ID-1232).
        itemHeight: null,
        selectedItemBuilder: (context) => [for (final c in _dohChoices(context.l10n)) _closedChoice(c.$2)],
        dropdownColor: kSurface,
        // Named, as the platform's font it already was on Android (and is anyway on iOS, which has no
        // Roboto), so a test draws it too, not as blocks (ID-517).
        style: TextStyle(color: kText, fontSize: 13, fontFamily: 'Roboto', fontFamilyFallback: fontFallbackOf(context)),
        decoration: const InputDecoration(isDense: true),
        items: _dohChoices(context.l10n).map(_openDohChoice).toList(),
        onChanged: (value) => setState(() {
          final chosen = kDohResolvers.where((r) => r.url == value);
          if (chosen.isEmpty) {
            // "Something else": empty, for the user to fill in. Left holding the last resolver, the
            // fields read as that resolver still being chosen (ID-170).
            _dohUrlCtrl.clear();
            _dohIpCtrl.clear();
            return;
          }
          _dohUrlCtrl.text = chosen.first.url;
          _dohIpCtrl.text = chosen.first.ip;
        }),
      ),
      _field(_dohUrlCtrl, context.l10n.dohUrl, const Key('wd_doh_url')),
      _field(_dohIpCtrl, context.l10n.dohIp, const Key('wd_doh_ip')),
      Text(
        _dohNote(clashSlot: clashSlot, clashRouter: clashRouter, clashOthers: clashOthers),
        key: const Key('wd_doh_note'),
        style: TextStyle(color: clash ? kWarn : kMuted, fontSize: 11),
      ),
      // Rebuilt as the DNS or the DoH URL is typed, as the DNS field's own notes are.
      ListenableBuilder(
        listenable: Listenable.merge([_dnsCtrl, _dohUrlCtrl]),
        builder: (context, _) {
          final hint = dohHoldHint(
              sharesRouterDns: dnsSharedWithRouter(_dnsCtrl.text, widget.routerDotServers).isNotEmpty,
              hasDoh: _dohUrlCtrl.text.trim().isNotEmpty);
          if (hint == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(hint, key: const Key('wd_doh_hold_note'), style: const TextStyle(color: kWarn, fontSize: 11)),
          );
        },
      ),
    ]);
  }

  WatchdogConfig _currentConfig() => WatchdogConfig(
        slotIndex: widget.slotIndex,
        cronIntervalMinutes: int.tryParse(_intervalCtrl.text.trim()) ?? 0,
        primaryIp: _primaryCtrl.text,
        secondaryIp: _secondaryCtrl.text,
        piaUsername: _piaUserCtrl.text,
        piaPassword: _piaPassCtrl.text,
        emailAlertsEnabled: _emailEnabled,
        emailFrom: _fromCtrl.text,
        emailTo: _toCtrl.text,
        emailSubject: _subjectCtrl.text,
        emailLanguage: _emailLanguage,
        smtpServer: _smtpServerCtrl.text,
        smtpUsername: _smtpUserCtrl.text,
        smtpPassword: _smtpPassCtrl.text,
        slotDns: _dnsCtrl.text,
        dohUrl: _dohUrlCtrl.text,
        dohIp: _dohIpCtrl.text,
        storeBought: Entitlement.boughtFromStore,
      );

  /// The PIA region id a slot description names: the description without the app's prefix.
  static String _regionIdOf(String desc) {
    final d = desc.trim();
    return d.startsWith(kSlotDescPrefix) ? d.substring(kSlotDescPrefix.length) : d;
  }

  // The same picker STANDALONE uses, on the form itself. It used to arrive after SAVE, as a surprise at
  // the end of a long form. The field can be typed into as well.
  Future<void> _browseRegions() async {
    setState(() => _loadingRegions = true);
    try {
      final service = widget.piaService ?? PiaService(defaultConnection: () => defaultConnectionOf(_c));
      final regions = await service.fetchRegions(onProgress: _c.onLog);
      if (!mounted) return;
      setState(() => _loadingRegions = false);
      // Today's list failed PIA's signature check and the last one that passed is in use (ID-325).
      final fallback = service.fallbackListDate;
      if (fallback != null) {
        await AppErrors.warning(context, _c, serverListFallbackNotice(fallback));
        if (!mounted) return;
      }
      await RegionPickerSheet.show(context,
          regions: regions, helpAnchor: kHelpWatchdog, onSelected: (id) => setState(() => _regionCtrl.text = id));
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingRegions = false);
      await AppErrors.system(context, _c, currentL10n.loadRegionsFailedSlot(plainError(e)));
    }
  }

  /// Null when [region] is a PIA WireGuard region, otherwise what to tell the user. Checked against the
  /// live list because the field can be typed into, and a watchdog deployed against a region PIA does
  /// not have would only fail later, on the router, at its first reconfigure.
  Future<String?> _regionProblem(String region) async {
    try {
      final regions = await (widget.piaService ?? PiaService(defaultConnection: () => defaultConnectionOf(_c))).fetchRegions(onProgress: _c.onLog);
      return regions.any((r) => r.id == region) ? null : currentL10n.wdRegionUnknown(region);
    } catch (e) {
      return currentL10n.wdRegionCheckFailed(plainError(e));
    }
  }

  /// Asks PIA whether these credentials work, BEFORE they are written to the router (ID-120).
  ///
  /// Worth the round trip because the alternative is finding out minutes later, in a FAILED alert
  /// email, from a router that has already half-built a slot (ID-096). Three answers:
  ///
  /// - `rejected`: the login is wrong. The save stops.
  /// - `down`: PIA's login service didn't answer. The deploy's first run on the router asks the same
  ///   service and fails the same way, so going ahead cost 87 seconds, a FAILED email and a slot
  ///   switched off and on for nothing (2026-10-01). The user is asked, CANCEL first.
  /// - `ok`: carry on. That includes PIA being unreachable from this phone for any other reason,
  ///   which says nothing about the credentials or about the router's own connection.
  Future<({String outcome, String message})> _piaCheck(WatchdogConfig cfg) async {
    if (cfg.piaUsername.trim().isEmpty || cfg.piaPassword.isEmpty) return (outcome: 'ok', message: '');
    try {
      await (widget.piaService ?? PiaService(defaultConnection: () => defaultConnectionOf(_c))).getToken(cfg.piaUsername.trim(), cfg.piaPassword, onProgress: _c.onLog);
      return (outcome: 'ok', message: '');
    } catch (e) {
      if (isPiaAuthRejection(e)) return (outcome: 'rejected', message: kPiaCredentialsRejected);
      final msg = plainError(e);
      if (isPiaLoginDown(msg)) return (outcome: 'down', message: msg.split('. ').first);
      _c.logEntry(currentL10n.wdPiaCheckFailed(msg),
          isWarning: true);
      return (outcome: 'ok', message: '');
    }
  }

  /// PIA's login service is down: deploy anyway, or not. CANCEL first, because a deploy now can't
  /// build the tunnel, and waits the best part of a minute to find that out.
  Future<bool> _confirmDeployWhilePiaDown(String what) async {
    // What DEPLOY ANYWAY does differs by slot. A failed deploy onto an empty slot takes everything
    // back out (2026-10-01), so there is no schedule left to retry: saying it would was the bug.
    final next = widget.slotIsEmpty
        ? currentL10n.wdDownNextEmpty(widget.slotIndex)
        : currentL10n.wdDownNextFull;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: Text(context.l10n.wdPiaDownTitle, style: const TextStyle(color: kText, fontSize: 15)),
        content: Text(context.l10n.wdPiaDownBody(what, next), style: const TextStyle(color: kMuted, fontSize: 13)),
        actions: dialogActions(kHelpWatchdog, [
          AppButton(
              keyValue: 'watchdog_pia_down_cancel',
              label: context.l10n.buttonCancel,
              role: ButtonRole.dismiss,
              onPressed: () => Navigator.pop(ctx, false)),
          AppButton(keyValue: 'watchdog_pia_down_deploy', label: context.l10n.buttonDeployAnyway, onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    return ok ?? false;
  }

  Future<bool> _confirmOverwrite(String region) async {
    // A changed region is a rebuild (RouterWatchdog._clearForRebuild), and the tunnel is down while it
    // happens. Saying so is the difference between an informed tap and a surprise outage.
    final rebuild = region != _regionIdOf(widget.regionDesc);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        // Names what is being overwritten, the same shape the delete prompts use.
        title: SlotText(context.l10n.overwriteTitle(slotLabel(widget.slotIndex, widget.regionDesc)),
            style: const TextStyle(color: kText, fontSize: 15)),
        content: Text(
            rebuild
                ? currentL10n.overwriteRebuild(region)
                : currentL10n.overwriteReset,
            style: const TextStyle(color: kMuted, fontSize: 13)),
        actions: dialogActions(kHelpWatchdog, [
          AppButton(label: context.l10n.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(ctx, false)),
          AppButton(label: context.l10n.buttonContinue, onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    return ok ?? false;
  }

  Future<void> _save() async {
    if (!await _routerReady() || !mounted) return;
    // Drop focus so the keyboard retracts and the last-edited field loses its green border; a
    // field still looking editable while a save runs is the other half of what made this read as
    // nothing having happened. Nothing waits on it - the progress overlay is not in the scroll
    // view, so where the keyboard leaves the viewport cannot matter.
    FocusScope.of(context).unfocus();
    final cfg = _currentConfig();

    // The region comes from the form. It is written - and a configured slot overwritten, only after the
    // warning - when the watchdog is not yet active or the region has been changed. An active watchdog
    // saved with its region untouched keeps the tunnel it has.
    final region = _regionCtrl.text.trim();
    final enabled = _status?.isEnabled == true;
    final regionChanges = !enabled || region != _regionIdOf(widget.regionDesc);
    if (!await _formIsValid(cfg, region, regionChanges)) return;

    String? newDesc;
    if (regionChanges) {
      if (!widget.slotIsEmpty && !await _confirmOverwrite(region)) return;
      newDesc = region;
    } else if (!await _dnsRestartAgreed(cfg)) {
      return;
    }

    // Before a single NVRAM key is written (ID-120, ID-612).
    if (!await _dohUsable(cfg)) return;
    if (!await _piaAllowsDeploy(cfg)) return;

    final (saved, didNothing) = await _deploy(cfg, newDesc);
    if (saved == null || !mounted) return;
    if (!await _reportDeploy(cfg, saved, didNothing) || !mounted) return;
    // The deploy worked, so the logins on the form are proven: offer them to the password manager.
    // Closing the form without this cancelled the offer (ID-225).
    TextInput.finishAutofillContext();
    // No enable here: deployWatchdog brings the slot up itself. This used to call enableVpnSlot
    // again for a slot that started empty, which bounced the tunnel the deploy's immediate script
    // run had just established - two `service restart_vpnc` calls on stock for one deploy.
    Navigator.of(context).pop();
  }

  /// New DNS servers for a running slot mean restarting it, or its devices go on being sent to the
  /// old ones (ID-609): said first, as EDIT's SAVE says it (ID-203). True when nothing restarts, or
  /// the user agreed; false on CANCEL, or when the router could not be asked, which has been reported.
  Future<bool> _dnsRestartAgreed(WatchdogConfig cfg) async {
    final restarts = await _withService((svc) => svc.dnsChangeRestartsSlot(widget.slotIndex, cfg.slotDns));
    if (restarts == null || !mounted) return false;
    if (!restarts) return true;
    final label = slotLabel(widget.slotIndex, widget.regionDesc);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: SlotText(context.l10n.saveRestartTitle(label), style: const TextStyle(color: kText, fontSize: 15)),
        content: Text(
            context.l10n.wdDnsChangedBody(widget.slotIndex),
            style: const TextStyle(color: kMuted, fontSize: 13)),
        actions: dialogActions(kHelpWatchdog, [
          AppButton(
              keyValue: 'wd_dns_restart_cancel',
              label: context.l10n.buttonCancel,
              role: ButtonRole.dismiss,
              onPressed: () => Navigator.pop(ctx, false)),
          AppButton(keyValue: 'wd_dns_restart_save', label: context.l10n.buttonSave, onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    return ok ?? false;
  }

  /// One real lookup from the router through the encrypted DNS on the form (ID-612). A server the
  /// router can't use is refused here, with the reason, and the form stays open to choose another:
  /// Quad9's answers only over HTTP/2, which Merlin 388.13's curl doesn't have, and a watchdog set
  /// to it fell back to the router's own DNS on every lookup (2026-11-15). False too when the router
  /// could not be asked, which has been reported.
  Future<bool> _dohUsable(WatchdogConfig cfg) async {
    final asked = await _withService((svc) async => (problem: await svc.dohProblem(cfg)));
    if (asked == null || !mounted) return false;
    if (asked.problem == null) return true;
    await AppErrors.inputs(context, _c, [asked.problem!]);
    return false;
  }

  /// The two things a deploy needs on the router before anything else is asked.
  Future<bool> _routerReady() async {
    // A load that failed checked nothing, so it is tried again, and nothing is saved until one succeeds (ID-1181).
    if (!_checked) await _load();
    if (!_checked || !mounted) return false;
    if (_jqMissing) {
      await AppErrors.system(context, _c, currentL10n.wdCannotSaveNoJq(_jqLabel));
      return false;
    }
    if (_bootDirMissing) {
      await AppErrors.system(context, _c, kBootDirMissingMessage);
      return false;
    }
    return true;
  }

  /// Every problem at once, in the order the fields appear: the region is at the top of the form, so
  /// it comes first. A made-up region used to be reported only once the SMTP fields below it were
  /// right, one dialog at a time (ID-202).
  Future<bool> _formIsValid(WatchdogConfig cfg, String region, bool regionChanges) async {
    final String? regionProblem;
    if (region.isEmpty) {
      regionProblem = currentL10n.wdChooseRegion;
    } else if (regionChanges) {
      regionProblem = await _whileChecking(() => _regionProblem(region));
    } else {
      regionProblem = null;
    }
    if (!mounted) return false;
    final errors = [?regionProblem, ...cfg.validate()];
    if (errors.isEmpty) return true;
    await AppErrors.inputs(context, _c, errors);
    return false;
  }

  /// PIA's answer to the login on the form: refused stops the deploy; unreachable asks first.
  Future<bool> _piaAllowsDeploy(WatchdogConfig cfg) async {
    final pia = await _whileChecking(() => _piaCheck(cfg));
    if (!mounted) return false;
    if (pia.outcome == 'rejected') {
      await AppErrors.inputs(context, _c, [pia.message]);
      return false;
    }
    if (pia.outcome != 'down') return true;
    final go = await _confirmDeployWhilePiaDown(pia.message);
    _c.logEntry(
        go
            ? currentL10n.wdDeployingAnyway(pia.message)
            : currentL10n.wdNotDeployed(pia.message),
        isWarning: true);
    return go && mounted;
  }

  /// The deploy: '' when the alert email went or was not due, otherwise why it did not, or null when
  /// the deploy failed (reported); and, when its first run did nothing, why.
  Future<(String?, String?)> _deploy(WatchdogConfig cfg, String? newDesc) async {
    String? didNothing;
    final saved = await _withService((svc) async {
      // Pre-save reachability check over the WAN; warns but still allows saving (spec 2.1.3).
      final p = await svc.pingHostViaWan(cfg.primaryIp.trim());
      final s = await svc.pingHostViaWan(cfg.secondaryIp.trim());
      final warnings = <Msg>[];
      final primary = cfg.primaryIp.trim(), secondary = cfg.secondaryIp.trim();
      if (!p) warnings.add(Msg((l) => l.wdPrimaryUnreachable(primary)));
      if (!s) warnings.add(Msg((l) => l.wdSecondaryUnreachable(secondary)));
      // In ROUTER LOG too, beside the deploy it belongs to: it only reached the app log (ID-255).
      final label = slotLabel(widget.slotIndex, newDesc ?? widget.regionDesc);
      for (final w in warnings) {
        await svc.logToRouter(Msg((l) => l.wdRouterLogWarning(label, w.text(l))).english);
      }
      if (warnings.isNotEmpty && mounted) {
        await AppErrors.inputs(context, _c, [for (final w in warnings) w.shown, currentL10n.wdWillSave]);
      }
      // '' when the alert email went, or was not due; otherwise why it did not.
      final problem = await svc.deployWatchdog(cfg, desc: newDesc) ?? '';
      didNothing = svc.lastDeployDidNothing;
      return problem;
    }, applying: true);
    return (saved, didNothing);
  }

  /// What a deploy that worked has to say first. False keeps the form open.
  Future<bool> _reportDeploy(WatchdogConfig cfg, String saved, String? didNothing) async {
    // The deploy worked, but its email did not, and only the router's log said so (ID-300). Nobody
    // looks there, so say it here, and keep the form open to fix the email settings. No offer to
    // the password manager: the SMTP login may be the very thing that is wrong, as with TEST EMAIL.
    if (saved.isNotEmpty) {
      await AppErrors.system(
          context,
          _c,
          currentL10n.wdEmailNotSent(saved.replaceFirst(RegExp(r'\.$'), '')));
      return false;
    }
    // Scheduled, but its first run did nothing, so nothing is proved yet (ID-327). Said here, not
    // only in the app log, which nobody reads unprompted. The settings are fine: the form closes.
    if (didNothing != null) {
      await AppErrors.system(context, _c,
          currentL10n.wdDidNothing(didNothing, cfg.cronIntervalMinutes, AppDestination.routerLog.title));
    }
    return true;
  }

  Future<void> _testEmail() async {
    final cfg = _currentConfig().copyWith(emailAlertsEnabled: true);
    final errors = cfg.emailProblems();
    if (errors.isNotEmpty) {
      await AppErrors.inputs(context, _c, errors);
      return;
    }
    // iOS offers to save a login only when its fields leave the screen, and this form stays open:
    // Flutter's iOS engine would put a still-focused field's view straight back after the save
    // request. So let go of the keyboard while the email is sent, as SAVE & DEPLOY does (ID-441).
    FocusManager.instance.primaryFocus?.unfocus();
    // The region on the form, which the router does not carry until the first deploy (ID-049).
    final sent = await _withService((svc) => svc.testEmail(_currentConfig(), desc: slotDescFor(_regionCtrl.text)));
    if (!mounted) return;
    // A failed send used to say nothing on screen and one teal line in the app log telling the
    // user to go and read the ROUTER log. Every diagnostic now lands in the app log, and this
    // says so - a phone is a poor place from which to go SSH into a router.
    if (sent == false) {
      await AppErrors.system(context, _c, currentL10n.wdTestEmailFailed(AppDestination.log.title));
    } else if (sent == true) {
      // Delivered, so the SMTP login works: offer it for saving now, as a deploy does (ID-225).
      TextInput.finishAutofillContext();
    }
  }

  @override
  Widget build(BuildContext context) {
    // A full screen, not a dialog (418). This is a long form - ping targets, a schedule, five
    // email fields - and as a card it had a height nobody could get right. Twice it shipped with
    // the SAVE row and its spinner below the fold and the content refusing to scroll (409, then
    // again in 412), because a shrink-wrapping SingleChildScrollView inside an unbounded card has
    // no overflow to scroll. AppScaffold gives it a BOUNDED viewport - the scroll view sits in an
    // Expanded - so the same content scrolls by construction rather than by arithmetic.
    // The progress overlay sits OUTSIDE the scroll view, covering the whole screen.
    //
    // This bug has been fixed four times - 409, 412, 425 and 435 - and every fix was the same
    // shape: dismiss the keyboard, wait for something, then scroll the SAVE button into view. It
    // kept coming back because it was a race against two animations, and a scroll arriving one
    // frame early is indistinguishable from no fix at all. A spinner that is not in the scroll
    // view has no fold to be below, so there is nothing left to race. Same pattern as the slot
    // list and the device assignment screen.
    // Back is blocked while the router is being changed, as on DEVICE ASSIGNMENT (ID-246).
    return PopScope(
      canPop: !_applying,
      child: Stack(
      children: [
        AppScaffold(
          showClose: false, // this screen has its own SAVE/CLOSE pair
          maxContentWidth: kFormMaxWidth, // the width this form had as a card
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.shield_outlined, color: kWatchdogColour, size: 18),
                  const SizedBox(width: 8),
                  // slotLabel, so the heading reads "wgc5:pia-aus_perth" - the same shape the
                  // EDIT modal and every log line use.
                  Expanded(
                    child: ScreenHeading(context.l10n.wdHeading(slotLabel(widget.slotIndex, widget.regionDesc)), colour: kWatchdogColour),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(widget.regionDesc.isEmpty ? context.l10n.wdNoRegion : widget.regionDesc,
                  style: const TextStyle(color: kMuted, fontSize: 12)),
              const SizedBox(height: 16),
              _statusCard(),
              if (_jqMissing) ...[
                const SizedBox(height: 12),
                Text(context.l10n.wdJqMissingNote(_jqLabel),
                    style: const TextStyle(color: kError, fontSize: 12)),
              ],
              if (_bootDirMissing) ...[
                const SizedBox(height: 12),
                Text(kBootDirMissingMessage,
                    key: const Key('wd_boot_dir_missing'), style: const TextStyle(color: kError, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              // The region, chosen here with everything else - the same row STANDALONE has.
              RegionRow(controller: _regionCtrl, loading: _loadingRegions, onBrowse: _browseRegions),
              const SizedBox(height: 12),
              _field(_intervalCtrl, context.l10n.wdInterval, const Key('wd_interval'), keyboard: TextInputType.number),
              _field(_primaryCtrl, context.l10n.primaryPing, const Key('wd_primary')),
              _field(_secondaryCtrl, context.l10n.secondaryPing, const Key('wd_secondary')),
              // The slot's own DNS, not a watchdog setting - but this form builds slots, and one
              // built without it leaves its pinned devices resolving over the WAN (ID-126).
              DnsField(
                  controller: _dnsCtrl,
                  firstServerNote: isStockFirmware,
                  routerDotServers: widget.routerDotServers,
                  watchdogDohServers: widget.otherWatchdogDohServers),
              const SizedBox(height: 12),
              _dohPicker(),
              const SizedBox(height: 12),
              // PIA and SMTP credentials get a group each: two different logins on one form, and
              // a provider that could not tell them apart would offer the wrong one for both.
              AutofillGroup(
                onDisposeAction: AutofillContextAction.cancel,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _field(_piaUserCtrl, context.l10n.fieldPiaUsername, const Key('wd_pia_user'), autofillHints: const [AutofillHints.username]),
                    _passwordField(_piaPassCtrl, context.l10n.fieldPiaPassword, const Key('wd_pia_pass'),
                        visible: _piaPassVisible, onToggle: () => setState(() => _piaPassVisible = !_piaPassVisible)),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                key: const Key('wd_email_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.wdEmailSwitch, style: const TextStyle(color: kText, fontSize: 14)),
                value: _emailEnabled,
                onChanged: _loading ? null : (v) => setState(() => _emailEnabled = v),
              ),
              if (_emailEnabled) ..._emailFields(),
              const SizedBox(height: 16),
              AppButton(
                keyValue: 'wd_save',
                fullWidth: true,
                onPressed: (_loading || _blocked) ? null : _save,
                // The region is chosen on the form now, so SAVE is the deploy and says so. The label
                // STAYS during a save: the spinner is the overlay, not the button. A spinner in the
                // button put the one thing the user needed to see inside the scroll view, where it
                // could be below the fold - which it was, in 409, 412, 425 and again in 435.
                label: context.l10n.buttonSaveDeploy,
              ),
              const SizedBox(height: 8),
              // HELP and CANCEL on one row under SAVE & DEPLOY, each half the width, HELP at the left (ID-808); together as
              // wide as SAVE & DEPLOY (ID-750). The email part of the form has its own section.
              Row(children: [
                Expanded(
                  child: HelpButton(
                    keyValue: 'wd_help',
                    anchor: _emailEnabled ? kHelpEmail : kHelpWatchdog,
                    fullWidth: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    keyValue: 'wd_cancel',
                    label: context.l10n.buttonCancel,
                    role: ButtonRole.dismiss,
                    fullWidth: true,
                    onPressed: _loading ? null : () => Navigator.of(context).pop(),
                  ),
                ),
              ]),
            ],
          ),
        ),
        if (_loading)
          Positioned.fill(
            key: const Key('wd_saving_overlay'),
            child: ColoredBox(
              color: const Color(0x99000000),
              // A deploy can take a minute: say what is happening, as DEVICE ASSIGNMENT does (ID-246).
              child: Center(
                  child: _applying ? const ApplyingPanel() : const CircularProgressIndicator(color: kHighlight)),
            ),
          ),
      ],
    ));
  }

  /// Whether the watchdog is running, and when its tunnel last answered.
  Widget _statusCard() {
    final status = _status;
    final enabled = status?.isEnabled == true;
    final state = switch (status) {
      null => currentL10n.wdLoading,
      _ when enabled => currentL10n.wdEnabled,
      _ => currentL10n.wdDisabled,
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kField, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          Icon(enabled ? Icons.check_circle : Icons.cancel, color: enabled ? kHighlight : kMuted, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(state, style: const TextStyle(color: kText, fontWeight: FontWeight.bold)),
                Text(
                  status?.lastSuccessfulPing == null
                      ? currentL10n.wdPingNever
                      : currentL10n.wdPingAt('${status!.lastSuccessfulPing}'),
                  style: const TextStyle(color: kMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Which language the router writes this watchdog's emails in, each named in its own language.
  Widget _emailLanguagePicker() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: DropdownButtonFormField<String>(
          key: const Key('wd_email_language'),
          initialValue: _emailLanguage,
          isExpanded: true,
          dropdownColor: kSurface,
          style: TextStyle(color: kText, fontSize: 13, fontFamily: 'Roboto', fontFamilyFallback: fontFallbackOf(context)),
          decoration: InputDecoration(labelText: context.l10n.emailLanguage),
          selectedItemBuilder: (_) => [for (final c in languageCodesByName()) _closedChoice(kAppLanguages[c]!)],
          items: [for (final c in languageCodesByName()) DropdownMenuItem(value: c, child: Text(kAppLanguages[c]!))],
          onChanged: (value) => setState(() => _emailLanguage = value ?? _emailLanguage),
        ),
      );

  /// The email section, shown while alerts are on.
  List<Widget> _emailFields() => [
        _field(_fromCtrl, currentL10n.emailFrom, const Key('wd_from')),
        _field(_toCtrl, currentL10n.emailTo, const Key('wd_to')),
        _field(_subjectCtrl, currentL10n.emailSubject, const Key('wd_subject')),
        _emailLanguagePicker(),
        _field(_smtpServerCtrl, currentL10n.emailSmtpServer, const Key('wd_smtp_server')),
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(_smtpUserCtrl, currentL10n.emailSmtpUser, const Key('wd_smtp_user'), autofillHints: const [AutofillHints.username]),
              _passwordField(_smtpPassCtrl, currentL10n.emailSmtpPass, const Key('wd_smtp_pass'),
                  visible: _smtpPassVisible, onToggle: () => setState(() => _smtpPassVisible = !_smtpPassVisible)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        AppButton(
          keyValue: 'wd_test_email',
          label: currentL10n.buttonTestEmail,
          icon: Icons.mail_outline,
          onPressed: _loading ? null : _testEmail,
        ),
      ];

  /// A password field, with the eye that shows or hides it.
  Widget _passwordField(TextEditingController ctrl, String label, Key key,
          {required bool visible, required VoidCallback onToggle}) =>
      _field(
        ctrl,
        label,
        key,
        obscure: !visible,
        autofillHints: const [AutofillHints.password],
        suffix: GestureDetector(
          onTap: onToggle,
          child: Icon(visible ? Icons.visibility_off : Icons.visibility, color: kMuted, size: 18),
        ),
      );

  Widget _field(
    TextEditingController ctrl,
    String label,
    Key key, {
    bool obscure = false,
    TextInputType? keyboard,
    Widget? suffix,
    // Only the credentials carry hints. Ping targets, mail addresses and the SMTP host are not
    // secrets and a password manager has no business filling them.
    List<String> autofillHints = const <String>[],
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        key: key,
        controller: ctrl,
        textDirection: TextDirection.ltr,
        obscureText: obscure,
        autofillHints: autofillHints,
//        enableInteractiveSelection: enableInteractiveSelection, // disable copy if password field is revealed
        keyboardType: keyboard,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        style: const TextStyle(color: kText, fontFamily: 'monospace', fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: kMuted, fontSize: 13),
          filled: true,
          fillColor: kField,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: kBorder)),
          suffixIcon: suffix,
        ),
      ),
    );
  }
}

/// The encrypted DNS list: each resolver's address and its name in the app's language, then "something else".
List<(String, String)> _dohChoices(AppLocalizations l) => [for (final r in kDohResolvers) (r.url, dohResolverLabel(l, r.label)), ('', l.dohOther)];

/// A choice in the open list, where a long one takes a second line (ID-1232).
DropdownMenuItem<String> _openDohChoice((String, String) choice) =>
    DropdownMenuItem(value: choice.$1, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(choice.$2)));

/// The choice in the closed box, which shrinks for its width only: Arabic letters are a little taller than the box, and would
/// shrink for that too.
Widget _closedChoice(String text) =>
    OverflowBox(maxHeight: double.infinity, alignment: AlignmentDirectional.centerStart, child: FittedLabel(text));

/// [english], a resolver's name in the list, in the app's language. The names themselves are the ids.
String dohResolverLabel(AppLocalizations l, String english) => switch (english) {
      'Cloudflare (blocks malware)' => l.dohCloudflare,
      'Quad9 (blocks malware)' => l.dohQuad9,
      'Control D (blocks malware)' => l.dohControlD,
      'AdGuard (blocks ads and trackers)' => l.dohAdguard,
      'Mullvad (blocks ads, trackers and malware)' => l.dohMullvad,
      _ => english,
    };

/// What the DoH fields say on Merlin about the guard's hold (ID-653), when this slot's DNS servers are also the router's
/// own and the watchdog has no DoH server: its rebuild then looks PIA's names up through the router's resolver, which the
/// hold refuses while the slot is down, so the hold is lifted for each rebuild and the lookups can leave by the internet
/// connection. With a DoH server the rebuild doesn't use the resolver and the hold stays on. Null on stock, which has no
/// hold, and when the slot shares nothing with the router or the watchdog has a DoH server.
String? dohHoldHint({required bool sharesRouterDns, required bool hasDoh}) {
  if (isStockFirmware || !sharesRouterDns || hasDoh) return null;
  return currentL10n.dohHoldHint;
}

/// The note under the DoH fields. Two causes, named apart: the note said "used for DNS on this router" for
/// both, and the common one is neither the router nor another tunnel: it is this tunnel's own DNS (ID-144).
String _dohNote({required bool clashSlot, required bool clashRouter, required List<int> clashOthers}) {
  if (clashSlot) return currentL10n.dohClashSlot;
  if (clashRouter) return currentL10n.dohClashRouter;
  if (clashOthers.isNotEmpty) {
    final slots = clashOthers.map((s) => 'wgc$s').reduce(currentL10n.listAnd);
    return currentL10n.dohClashOthers(clashOthers.length, slots);
  }
  return currentL10n.dohNoteDefault;
}
