// screens/standalone_config_screen.dart - "Generate standalone PIA WireGuard configuration" (2.1.1).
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
// Reuses PiaService for generation; PIA credentials/DNS are read from and written back to the shared
// SessionController so they pre-fill the router and watchdog screens (spec 2.1.1). The old 180s
// session timer is gone, and so is the idle wipe that replaced it: credentials stay until the app exits.
// The 60s clipboard auto-clear lives in the controller and keeps running after leaving the screen.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../widgets/app_button.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../share_cache.dart';

import '../app_colors.dart';
import '../default_connection.dart' show defaultConnectionOf;
import '../pia_service.dart';
import '../router_watchdog.dart' show isValidIpv4;
import '../session_controller.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/common_fields.dart';
import '../widgets/error_presenter.dart';
import '../widgets/region_picker_sheet.dart';
import '../plain_error.dart';
import '../help_anchors.dart';
import '../l10n.dart';

class StandaloneConfigScreen extends StatefulWidget {
  final PiaService? service;
  const StandaloneConfigScreen({super.key, this.service});

  @override
  State<StandaloneConfigScreen> createState() => _StandaloneConfigScreenState();
}

class _StandaloneConfigScreenState extends State<StandaloneConfigScreen> {
  late final PiaService _service = widget.service ?? PiaService(defaultConnection: () => defaultConnectionOf(_controller));
  final _regionCtrl = TextEditingController();

  /// The record behind the id in [_regionCtrl], when the user chose it from the picker rather
  /// than typing it. Carried into `generateConfig` so it does not resolve the id against a
  /// SECOND fetch of a live endpoint - a region with no WireGuard servers in that second
  /// snapshot is dropped, and the generate then fails on a region just offered. Null whenever
  /// the field does not match it, which is what makes a typed id still resolve by fetching.
  Region? _pickedRegion;
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _dnsCtrl = TextEditingController();

  bool _passwordVisible = false, _loading = false, _loadingRegions = false, _prefilled = false;
  late SessionController _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = SessionScope.of(context);
    if (!_prefilled) {
      _prefilled = true;
      _usernameCtrl.text = _controller.piaUsername;
      _passwordCtrl.text = _controller.piaPassword;
      _dnsCtrl.text = _controller.dns;
      _usernameCtrl.addListener(_onCredChanged);
      _passwordCtrl.addListener(_onCredChanged);
      _dnsCtrl.addListener(() => _controller.dns = _dnsCtrl.text);
      // Clearing the field stores a blank in the session, so coming back showed an empty field
      // while PiaService quietly generated with the Quad9 defaults anyway. Put them back where
      // the user can see them, so the field always says what a generate will use.
      _restoreDefaultDns();
      _regionCtrl.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_regionCtrl, _usernameCtrl, _passwordCtrl, _dnsCtrl]) {
      c.dispose();
    }
    // The app a config was shared to has had its chance to read share_plus's copy by now (ID-312).
    unawaited(clearShareCache());
    super.dispose();
  }

  // Tops the DNS field back up to two servers from the Quad9 defaults. Called on entry and again
  // just before generating - not on every keystroke, which would stop the field being cleared to
  // retype it. The listener mirrors the value into the session.
  //
  // Both servers, not just an empty field: deleting one of the two and leaving the screen used to
  // keep the survivor, so the config was generated with a single DNS server and no fallback -
  // silently, because a field with something in it looks deliberate.
  /// Fills the field from the defaults only when it is EMPTY.
  ///
  /// It used to top a single entry up to two, which quietly overrode a user who wanted one DNS
  /// server and had typed exactly that.
  void _restoreDefaultDns() {
    if (_dnsCtrl.text.trim().isNotEmpty) return;
    _dnsCtrl.text = kDefaultDns;
  }

  /// The DNS entries as typed, empties dropped. One or two are both fine.
  List<String> get _dnsEntries => _dnsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  // Mirror PIA credentials into the shared session so other screens pre-fill them.
  void _onCredChanged() {
    _controller.piaUsername = _usernameCtrl.text;
    _controller.piaPassword = _passwordCtrl.text;
    setState(() {});
  }

  bool get _canGenerate =>
      _regionCtrl.text.trim().isNotEmpty && _usernameCtrl.text.trim().isNotEmpty && _passwordCtrl.text.trim().isNotEmpty;

  Future<void> _loadRegions() async {
    setState(() => _loadingRegions = true);
    _controller.logEntry(currentL10n.standaloneLoadingRegions);
    try {
      final regions = await _service.fetchRegions(onProgress: _controller.onLog);
      if (!mounted) return;
      final total = regions.fold<int>(0, (s, r) => s + r.wgServers.length);
      _controller.logEntry(currentL10n.standaloneLoadedRegions(regions.length, total));
      // Today's list failed PIA's signature check and the last one that passed is in use (ID-325).
      // The spinner stops first: it must never animate under a dialog.
      final fallback = _service.fallbackListDate;
      if (fallback != null) {
        setState(() => _loadingRegions = false);
        await AppErrors.warning(context, _controller, serverListFallbackNotice(fallback));
        if (!mounted) return;
      }
      // Launch the sheet but do NOT await it here, otherwise the browse-button spinner would keep
      // animating until the sheet closes. enterModal/exitModal bracket the sheet's lifetime.
      _controller.enterModal();
      RegionPickerSheet.show(context, regions: regions, helpAnchor: kHelpStandalone, onSelected: (id) {
        setState(() {
          _regionCtrl.text = id;
          _pickedRegion = regions.firstWhere((r) => r.id == id);
        });
      })
          .whenComplete(() {
        if (mounted) _controller.exitModal();
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loadingRegions = false); // stop the spinner before the (awaited) error modal
        await AppErrors.system(context, _controller, currentL10n.standaloneLoadRegionsFailed(plainError(e)));
      }
    } finally {
      if (mounted) setState(() => _loadingRegions = false);
    }
  }

  Future<void> _generate() async {
    _restoreDefaultDns(); // generate with what the field shows, never with a hidden default
    final region = _regionCtrl.text.trim(),
        username = _usernameCtrl.text.trim(),
        password = _passwordCtrl.text.trim(),
        dns = _dnsCtrl.text.trim();

    final errors = <String>[];
    if (region.isEmpty) errors.add(currentL10n.standaloneRegionRequired);
    if (username.isEmpty) errors.add(currentL10n.standaloneUsernameRequired);
    if (password.isEmpty) errors.add(currentL10n.standalonePasswordRequired);
    // Checked on GENERATE rather than per keystroke, and never corrected silently: a half-typed
    // address like "149.137" reaches the config and the tunnel resolves nothing. The range is not
    // checked - an unusual resolver is the user's business - only that it is four numbers.
    final malformed = _dnsEntries.where((e) => !isValidIpv4(e)).toList();
    for (final bad in malformed) {
      errors.add(currentL10n.standaloneBadDns(bad));
    }
    if (_dnsEntries.length > 2) errors.add(currentL10n.standaloneTooManyDns);
    if (errors.isNotEmpty) {
      await AppErrors.inputs(context, _controller, errors);
      return;
    }

    // iOS offers to save a login only when its fields leave the screen. This screen stays open, and
    // Flutter's iOS engine puts the focused field's view straight back after the save request, so
    // the keyboard is let go here, long before PIA answers (ID-441). The autofill context survives it.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _loading = true);
    _controller.setGeneratedConfig(null, region);
    _controller.logEntry(currentL10n.standaloneStarting);
    try {
      final picked = _pickedRegion?.id == region ? _pickedRegion : null;
      final config = await _service.generateConfig(
          region: region, selected: picked, username: username, password: password, dns: dns, onProgress: _controller.onLog);
      if (!mounted) return;
      _controller.setGeneratedConfig(config, region);
      _controller.logEntry(currentL10n.standaloneGenerated, isSuccess: true);
      // PIA accepted these credentials, so this is the one moment worth offering to save them.
      // The AutofillGroups cancel on dispose, so nothing is offered on any other path.
      TextInput.finishAutofillContext();
    } catch (e) {
      if (mounted) await AppErrors.system(context, _controller, plainError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copy(String config) async {
    await _controller.copyToClipboard(config);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.standaloneConfigCopied), backgroundColor: kHighlight));
    }
  }

  // The region the on-screen config belongs to. The controller's value is authoritative once a
  // config exists; the field is the fallback for the moment before it is stored.
  String get _configRegion => _controller.generatedRegionId.isEmpty ? _regionCtrl.text.trim() : _controller.generatedRegionId;

  Future<void> _share(String config) async {
    final region = _configRegion;
    final filename = 'pia-$region.conf';
    final dir = await getTemporaryDirectory();
    final tempFile = File('${dir.path}/$filename');
    try {
      await tempFile.writeAsString(config, flush: true);
      await SharePlus.instance.share(
          ShareParams(files: [XFile(tempFile.path, mimeType: 'text/plain')], subject: filename, text: currentL10n.standaloneShareText(region)));
    } catch (e) {
      if (mounted) await AppErrors.system(context, _controller, currentL10n.standaloneShareFailed(plainError(e)));
    } finally {
      if (await tempFile.exists()) await tempFile.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Named after the menu item that opened it, in that item's colour (ID-112).
          destinationHeading(AppDestination.standalone, key: const Key('standalone_heading')),
          const SizedBox(height: 16),
          RegionRow(controller: _regionCtrl, loading: _loadingRegions, onBrowse: _loadRegions),
          const SizedBox(height: 16),
          // Its own AutofillGroup, holding ONLY the PIA credentials: a password manager must not
          // be able to conflate these with the router's SSH login.
          AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PiaUsernameField(controller: _usernameCtrl),
                const SizedBox(height: 12),
                PiaPasswordField(
                  controller: _passwordCtrl,
                  visible: _passwordVisible,
                  onToggle: () => setState(() => _passwordVisible = !_passwordVisible),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          DnsField(controller: _dnsCtrl),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              keyValue: 'generate_config',
              label: context.l10n.standaloneGenerate,
              busy: _loading,
              onPressed: (_loading || !_canGenerate) ? null : _generate,
            ),
          ),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final config = _controller.generatedConfig;
              if (config == null) return const SizedBox.shrink();
              return _GeneratedConfigSection(
                config: config,
                region: _configRegion,
                clipboardSeconds: _controller.clipboardSeconds,
                onCopy: () => _copy(config),
                onShare: () => _share(config),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GeneratedConfigSection extends StatelessWidget {
  final String config;
  final String region;
  final int clipboardSeconds;
  final VoidCallback onCopy, onShare;
  const _GeneratedConfigSection({
    required this.config,
    required this.region,
    required this.clipboardSeconds,
    required this.onCopy,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        // Named after the region, matching the pia-<region>.conf that SHARE / SAVE writes.
        Text(region.isEmpty ? context.l10n.standaloneGeneratedHeading : context.l10n.standaloneGeneratedHeadingFor('pia-$region'),
            key: const Key('generated_config_label'),
            style: TextStyle(color: kHighlight, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: spacedLetters(1.5))),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration:
              BoxDecoration(color: kConfigBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: kHighlight)),
          child: SelectableText(config,
              key: const Key('generated_config_text'),
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: kHighlight, fontFamily: 'monospace', fontSize: 11, height: 1.6)),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: onCopy,
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(context.l10n.buttonCopy),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: kHighlight,
                        side: const BorderSide(color: kHighlight),
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                  if (clipboardSeconds > 0) ...[
                    const SizedBox(height: 6),
                    Text(context.l10n.standaloneClearingClipboard(clipboardSeconds),
                        style: const TextStyle(color: kError, fontSize: 10, fontFamily: 'monospace'),
                        textAlign: TextAlign.center),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onShare,
                icon: const Icon(Icons.share, size: 16),
                label: Text(context.l10n.buttonShareSave),
                style: OutlinedButton.styleFrom(
                    foregroundColor: kHighlight,
                    side: const BorderSide(color: kHighlight),
                    padding: const EdgeInsets.symmetric(vertical: 14)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
