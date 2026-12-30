// widgets/log_size_dialog.dart - SETTINGS' LOG DISPLAY SIZE: the size of the letters in the three logs (ID-1342).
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

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../help_anchors.dart';
import '../l10n.dart';
import '../log_search.dart';
import '../log_size.dart';
import 'app_button.dart';
import 'common_fields.dart';
import 'help_button.dart';
import 'log_chunk.dart';

/// The size picked, or null for CANCEL. Nothing is applied here.
Future<int?> showLogSizeDialog(BuildContext context, int current) =>
    showDialog<int>(context: context, builder: (_) => _LogSizeDialog(current: current));

class _LogSizeDialog extends StatefulWidget {
  const _LogSizeDialog({required this.current});
  final int current;

  @override
  State<_LogSizeDialog> createState() => _LogSizeDialogState();
}

class _LogSizeDialogState extends State<_LogSizeDialog> {
  late int _size = widget.current;
  late bool _valid = true;
  late final _ctrl = TextEditingController(text: '${widget.current}');

  /// Three lines as the watchdog writes them, which is in English on every router.
  final _example = LogChunk(const [
    LogLine(kLogExampleRoutine, LogKind.routine, colour: kWatchdogText),
    LogLine(kLogExampleError, LogKind.error, colour: kError, icon: Icons.error_outline),
    LogLine(kLogExampleSuccess, LogKind.success, colour: kHighlight),
  ]);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _typed(String text) => setState(() {
        final n = int.tryParse(text);
        _valid = n != null && n >= kLogSizeMin && n <= kLogSizeMax;
        if (_valid) _size = n!;
      });

  void _slid(double value) => setState(() {
        _size = value.round();
        _valid = true;
        _ctrl.text = '$_size';
      });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    const end = TextStyle(color: kMuted, fontSize: 11);
    return FormCard(children: [
      Text(l.setLogSize, style: const TextStyle(color: kHighlight, fontSize: 14)),
      const SizedBox(height: 12),
      // A box of its own height, so nothing under it moves as the letters grow.
      Container(
        key: const Key('log_size_example'),
        height: MediaQuery.textScalerOf(context).scale(140),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: kConfigBg, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(8)),
        child: ClipRect(
          child: OverflowBox(
            alignment: AlignmentDirectional.topStart.resolve(Directionality.of(context)),
            maxHeight: double.infinity,
            child: SizedBox(width: double.infinity, child: _example.text(LogLook(size: _size, direction: TextDirection.ltr))),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Slider(
              key: const Key('log_size_slider'),
              value: _size.toDouble(),
              min: kLogSizeMin.toDouble(),
              max: kLogSizeMax.toDouble(),
              divisions: kLogSizeMax - kLogSizeMin,
              activeColor: kHighlight,
              inactiveColor: kBorder,
              onChanged: _slid,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('$kLogSizeMin', style: end),
                Text('$kLogSizeMax', style: end),
              ]),
            ),
          ]),
        ),
        SizedBox(
          width: 56,
          child: TextField(
            key: const Key('log_size_field'),
            controller: _ctrl,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
            textAlign: TextAlign.center,
            style: const TextStyle(color: kText, fontSize: 13),
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              enabledBorder: _valid ? null : const OutlineInputBorder(borderSide: BorderSide(color: kWarn)),
              focusedBorder: _valid ? null : const OutlineInputBorder(borderSide: BorderSide(color: kWarn)),
            ),
            onChanged: _typed,
          ),
        ),
      ]),
      if (!_valid) ...[
        const SizedBox(height: 8),
        Text(l.logSizeRange(kLogSizeMin, kLogSizeMax), key: const Key('log_size_error'), style: const TextStyle(color: kWarn, fontSize: 11)),
      ],
      const SizedBox(height: 16),
      dialogButtons(kHelpSettings, [
        AppButton(keyValue: 'log_size_cancel', label: l.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(context)),
        AppButton(keyValue: 'log_size_ok', label: l.buttonOk, onPressed: _valid ? () => Navigator.pop(context, _size) : null),
      ]),
    ]);
  }
}
