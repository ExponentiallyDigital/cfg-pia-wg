// widgets/quickstart_offer.dart - the pop-up that offers the quick start to a new user (ID-866).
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

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../help_anchors.dart';
import '../quickstart_prefs.dart';
import '../session_controller.dart';
import 'app_button.dart';
import 'help_button.dart';

/// Offers QUICKSTART.md while no router address is remembered, unless it has been turned off. The caller has already
/// loaded the remembered address, or the pop-up would show to everyone.
Future<void> offerQuickStart(BuildContext context, SessionController controller, QuickStartPrefs prefs) async {
  if (controller.rememberedRouterIp.isNotEmpty || await prefs.turnedOff() || !context.mounted) return;
  // Kept outside the dialog, so the tick counts however it is closed: OK, CANCEL, back or a tap outside.
  final dontAsk = ValueNotifier<bool>(false);
  controller.enterModal();
  final open = await showDialog<bool>(
    context: context,
    builder: (_) => _QuickStartDialog(dontAsk: dontAsk),
  );
  controller.exitModal();
  if (dontAsk.value && !await prefs.turnOff()) {
    controller.logEntry("Could not store \"Don't ask again\", so the quick start will be offered again.", isError: true);
  }
  dontAsk.dispose();
  if (open ?? false) await _openQuickStart(controller);
}

/// In the browser rather than inside the app, so the guide and the app can be switched between.
Future<void> _openQuickStart(SessionController controller) async {
  final url = Uri.parse(kQuickStartUrl);
  if (await canLaunchUrl(url) && await launchUrl(url, mode: LaunchMode.externalApplication)) return;
  controller.logEntry('Could not open the quick start guide: $kQuickStartUrl', isError: true);
}

class _QuickStartDialog extends StatelessWidget {
  const _QuickStartDialog({required this.dontAsk});

  final ValueNotifier<bool> dontAsk;

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const Key('quickstart_offer'),
    backgroundColor: kSurface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    title: const Text('Open the quick start guide?', style: TextStyle(color: kText, fontSize: 15)),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'It walks you through setting up your router and VPN in about ten minutes. It opens in your browser, '
            'so you can follow along while you use the app.',
            style: TextStyle(color: kMuted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<bool>(
            valueListenable: dontAsk,
            builder: (_, ticked, _) => Row(
              children: [
                Checkbox(
                  key: const Key('quickstart_dont_ask'),
                  value: ticked,
                  activeColor: kHighlight,
                  checkColor: kOnPrimary,
                  side: const BorderSide(color: kMuted),
                  onChanged: (v) => dontAsk.value = v ?? false,
                ),
                const Expanded(
                  child: Text("Don't ask again", style: TextStyle(color: kText, fontSize: 13)),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: dialogActions(kHelpContents, [
      AppButton(
        keyValue: 'quickstart_cancel',
        label: 'CANCEL',
        role: ButtonRole.dismiss,
        onPressed: () => Navigator.pop(context, false),
      ),
      AppButton(keyValue: 'quickstart_ok', label: 'OK', onPressed: () => Navigator.pop(context, true)),
    ]),
  );
}
