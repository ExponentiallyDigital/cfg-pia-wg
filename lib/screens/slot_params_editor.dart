// screens/slot_params_editor.dart - WireGuard slot parameter editor (spec 2.1.2 EDIT + 3.3).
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
// Shown as a modal on top of the slot modal. Editable fields (spec 3.3): addr, alive, desc, dns,
// enforce, ep_addr, ep_port, fw, mtu, nat, ppub, priv (obscured), aips. Read-only: enable,
// ep_addr_r, psk, rip. SAVE is disabled until every editable text field is non-empty.

import 'package:material_ui/material_ui.dart';

import '../input_checks.dart';
import '../widgets/app_button.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/applying_panel.dart';

import '../app_colors.dart';
import '../firmware.dart';
import '../router_slot_service.dart' show dnsMatchesWatchdogNote, dnsSharedWithRouter, dnsSharedWithWatchdogs, slotLabel;
import '../widgets/common_fields.dart';
import '../help_anchors.dart';
import '../widgets/help_button.dart';

// Default values for editable fields that have one (spec 3.3), pre-filled when NVRAM is blank.
const Map<String, String> _kEditableDefaults = {
  'alive': '25',
  'dns': '9.9.9.9, 149.112.112.112',
  'ep_port': '1337',
  'mtu': '1420',
  'aips': '0.0.0.0/0',
};

class SlotParamsEditor extends StatefulWidget {
  final int slot;
  final Map<String, String> initial; // bare-keyed nvram values (addr, alive, ...)
  // The slot's description, for the heading. Passed in rather than read from [initial] because on
  // stock the authoritative copy is vpnc_clientlist index 0 - a slot created in the router WebUI
  // has no wgcN_desc mirror for readSlotParams to find.
  final String desc;
  /// Saves [editableParams]. Returning `false` keeps the editor open - the user backed out of a
  /// confirmation, or the save failed and their edits should not be thrown away.
  final Future<Object?> Function(Map<String, String> editableParams) onSave;

  /// Asked after the values pass their checks and before [onSave], when the caller has something to
  /// say first: MANAGE's "Save and restart?" for a running slot. False keeps the editor open and
  /// saves nothing. It is asked here, not inside [onSave], so no spinner runs under the question
  /// (ID-611).
  final Future<bool> Function()? confirmSave;

  /// The router's own encrypted-DNS servers, so the DNS field can say when the two overlap (ID-005).
  final Set<String> routerDotServers;

  /// Each slot's watchdog's encrypted-DNS addresses, for the DNS field's other note (ID-609).
  final Map<int, Set<String>> watchdogDohServers;

  const SlotParamsEditor({
    super.key,
    required this.slot,
    required this.initial,
    required this.onSave,
    this.desc = '',
    this.confirmSave,
    this.routerDotServers = const {},
    this.watchdogDohServers = const {},
  });

  @override
  State<SlotParamsEditor> createState() => _SlotParamsEditorState();
}

class _SlotParamsEditorState extends State<SlotParamsEditor> {
  // Editable text fields (key -> controller).
  static const _textKeys = ['addr', 'alive', 'desc', 'dns', 'ep_addr', 'ep_port', 'mtu', 'ppub', 'priv', 'aips'];
  final _ctrls = <String, TextEditingController>{};

  // Editable boolean (1/0) fields.
  late bool _enforce, _fw, _nat;
  bool _privVisible = false;
  bool _saving = false;

  /// What is wrong with the values, shown above SAVE. Nothing is sent while there is any (ID-237).
  List<String> _errors = const [];

  @override
  void initState() {
    super.initState();
    for (final k in _textKeys) {
      final v = (widget.initial[k] ?? '').isNotEmpty ? widget.initial[k]! : (_kEditableDefaults[k] ?? '');
      _ctrls[k] = TextEditingController(text: v)..addListener(() => setState(() {}));
    }
    _enforce = widget.initial['enforce'] == '1';
    _fw = widget.initial['fw'] == '1';
    _nat = widget.initial['nat'] == '1';
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canSave => _textKeys.every((k) => _ctrls[k]!.text.trim().isNotEmpty);

  Future<void> _save() async {
    final params = <String, String>{
      for (final k in _textKeys) k: _ctrls[k]!.text.trim(),
      'enforce': _enforce ? '1' : '0',
      'fw': _fw ? '1' : '0',
      'nat': _nat ? '1' : '0',
    };
    final errors = slotParamErrors(params);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    // The keyboard goes before anything is shown, and again after the question: closing a dialog
    // gives focus back to the field that had it, and the keyboard with it.
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.confirmSave != null && !await widget.confirmSave!()) return;
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      final result = await widget.onSave(params);
      if (result != false && mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The spinner is an overlay over the whole screen, outside the card's scroll view (ID-611). It
    // was in the SAVE button, at the bottom of a card that scrolls: with the keyboard up it sat
    // under the keyboard, and a save looked like nothing had happened. The watchdog form had the
    // same fault four times, 409 to 435, until its spinner left the scroll view; this is that fix.
    // Back is blocked while the router is being changed, as there (ID-246).
    return PopScope(
      canPop: !_saving,
      child: Stack(children: [
        _card(context),
        if (_saving)
          const Positioned.fill(
            key: Key('slot_params_saving_overlay'),
            child: ColoredBox(color: Color(0x99000000), child: Center(child: ApplyingPanel())),
          ),
      ]),
    );
  }

  Widget _card(BuildContext context) {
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScreenHeading('EDIT ${slotLabel(widget.slot, widget.desc)}', colour: kManageColour),
                const SizedBox(height: 16),
                _text('addr', 'Local tunnel IP (CIDR)', hint: 'e.g. 10.x.x.x/32'),
                _text('desc', 'Region name', hint: 'must match the PIA region for the watchdog'),
                _text('ep_addr', 'Endpoint (FQDN or IP)'),
                _text('ep_port', 'Endpoint port', keyboard: TextInputType.number),
                _text('ppub', 'Server public key'),
                _privField(),
                // Stock sends a device assigned to this slot to the first server only.
                // ID-005: the overlap note has to follow what is TYPED, so this one field listens
                // to its own controller rather than taking a fixed helper.
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _ctrls['dns']!,
                  builder: (context, value, _) => _dnsField(value.text),
                ),
                _text('mtu', 'MTU', keyboard: TextInputType.number),
                _text('alive', 'Persistent keepalive (s)', keyboard: TextInputType.number),
                _text('aips', 'Allowed IPs'),
                const SizedBox(height: 4),
                // enforce / fw / ep_addr_r / rip do not exist on stock (ARCHITECTURE.md "Field reference").
                if (!isStockFirmware) ...[
                  _switch('Kill switch', _enforce, (v) => setState(() => _enforce = v), const Key('slot_enforce')),
                  _switch('Inbound firewall', _fw, (v) => setState(() => _fw = v), const Key('slot_fw')),
                ],
                _switch('NAT', _nat, (v) => setState(() => _nat = v), const Key('slot_nat')),
                const SizedBox(height: 8),
                _readOnly('Enabled', widget.initial['enable'] == '1' ? 'YES' : 'NO'),
                if (!isStockFirmware) _readOnly('Resolved endpoint IP (ep_addr_r)', widget.initial['ep_addr_r'] ?? ''),
                _readOnly('Preshared key (psk, unused by PIA)', widget.initial['psk'] ?? ''),
                if (!isStockFirmware) _readOnly('Router public IP (rip)', widget.initial['rip'] ?? ''),
                const SizedBox(height: 16),
                if (_errors.isNotEmpty) ...[
                  Text(_errors.join('\n'),
                      key: const Key('slot_params_errors'), style: const TextStyle(color: kError, fontSize: 12)),
                  const SizedBox(height: 12),
                ],
                AppButton(
                  keyValue: 'slot_params_save',
                  label: 'SAVE',
                  fullWidth: true,
                  // The label stays during a save: the spinner is the overlay, not the button.
                  onPressed: (_saving || !_canSave) ? null : _save,
                ),
                const SizedBox(height: 8),
                // HELP and CANCEL on one row under SAVE, each half the width, HELP at the left (ID-808); together as wide as
                // SAVE (ID-750).
                Row(children: [
                  const Expanded(child: HelpButton(keyValue: 'slot_params_help', anchor: kHelpManage, fullWidth: true)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppButton(
                      keyValue: 'slot_params_cancel',
                      label: 'CANCEL',
                      role: ButtonRole.dismiss,
                      fullWidth: true,
                      onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The DNS field with the notes that depend on what is typed in it (ID-005, ID-609).
  Widget _dnsField(String typed) {
    final shared = dnsSharedWithRouter(typed, widget.routerDotServers);
    final watchdogs = dnsSharedWithWatchdogs(typed, widget.watchdogDohServers);
    return _text('dns', 'DNS servers',
        helper: [
          if (isStockFirmware) kDnsFirstServerNote,
          if (shared.isNotEmpty) '${shared.join(' and ')}: ${dnsMatchesRouterNote()}',
          for (final e in watchdogs.entries) dnsMatchesWatchdogNote(e.key, e.value),
        ].join('\n\n'),
        helperColour: shared.isEmpty && watchdogs.isEmpty ? null : kWarn);
  }

  Widget _text(String key, String label,
      {String? hint, String? helper, TextInputType? keyboard, Color? helperColour}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: TextField(
        key: Key('slot_$key'),
        controller: _ctrls[key],
        keyboardType: keyboard,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        style: const TextStyle(color: kText, fontFamily: 'monospace', fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          helperText: helper,
          helperMaxLines: 8,
          helperStyle: TextStyle(color: helperColour ?? kMuted, fontSize: 11),
        ),
      ),
    );
  }

  Widget _privField() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: ObscuredField(
        key: const Key('slot_priv'),
        controller: _ctrls['priv']!,
        label: 'Client private key',
        prefixIcon: Icons.key,
        visible: _privVisible,
        onToggle: () => setState(() => _privVisible = !_privVisible),
      ),
    );
  }

  Widget _switch(String label, bool value, ValueChanged<bool> onChanged, Key key) {
    return SwitchListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: const TextStyle(color: kText, fontSize: 13)),
      value: value,
      onChanged: _saving ? null : onChanged,
    );
  }

  Widget _readOnly(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: Text(label, style: const TextStyle(color: kMuted, fontSize: 11))),
          Expanded(
            flex: 5,
            child: Text(value.isEmpty ? '(unset)' : value,
                style: const TextStyle(color: kText, fontFamily: 'monospace', fontSize: 11)),
          ),
        ],
      ),
    );
  }
}
