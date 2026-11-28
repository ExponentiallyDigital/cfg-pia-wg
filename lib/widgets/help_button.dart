// widgets/help_button.dart - The HELP button on every screen and dialog (ID-739).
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
// Where a screen or a dialog has full-width buttons, HELP is full width as well: the action first,
// HELP second last, CANCEL or HOME last. Where its buttons keep their label's width, HELP sits at
// the left, and the rest at the right ([dialogButtons]). Andrew's rule, 2026-11-29.

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../help_anchors.dart';
import 'app_button.dart';

/// Opens the README at [anchor] in the browser. A device that cannot open it does nothing.
Future<void> openHelp(String anchor) async {
  final url = Uri.parse(helpUrl(anchor));
  if (await canLaunchUrl(url)) {
    await launchUrl(url, mode: LaunchMode.platformDefault);
  }
}

/// The HELP button: the HELP colour, bordered and unfilled like every other button.
class HelpButton extends StatelessWidget {
  const HelpButton({super.key, required this.anchor, this.fullWidth = false, this.keyValue = 'dialog_help'});

  /// The README heading it opens, from help_anchors.dart.
  final String anchor;
  final bool fullWidth;
  final String keyValue;

  @override
  Widget build(BuildContext context) => AppButton(
        keyValue: keyValue,
        label: 'HELP',
        colour: kHelpColour,
        fullWidth: fullWidth,
        onPressed: () => openHelp(anchor),
      );
}

/// A dialog's row of buttons: HELP at the left, [buttons] at the right 8 apart, and wrapping to the next line, still at the
/// right, where the dialog is too narrow for them all (DEPLOY ANYWAY beside CANCEL on a phone).
Widget dialogButtons(String helpAnchor, List<Widget> buttons) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HelpButton(anchor: helpAnchor),
        const SizedBox(width: 8),
        Expanded(child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: buttons)),
      ],
    );

/// `actions:` for an AlertDialog: one [dialogButtons] row, since the dialog would put HELP among the others at the right.
List<Widget> dialogActions(String helpAnchor, List<Widget> buttons) => [dialogButtons(helpAnchor, buttons)];
