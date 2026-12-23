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
import '../l10n.dart';
import '../help_anchors.dart';
import 'app_button.dart';

/// Opens the README at [anchor] in the phone's own browser, not a view inside the app (ID-1061). A device that cannot open it
/// does nothing.
Future<void> openHelp(String anchor) async {
  final url = Uri.parse(helpUrl(anchor));
  if (await canLaunchUrl(url)) {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}

/// The HELP button: its label in the HELP colour, its border the house teal, as HOME's is beside it (ID-808), unfilled like
/// every other button.
class HelpButton extends StatelessWidget {
  const HelpButton({super.key, required this.anchor, this.fullWidth = false, this.keyValue = 'dialog_help'});

  /// The README heading it opens, from help_anchors.dart.
  final String anchor;
  final bool fullWidth;
  final String keyValue;

  @override
  Widget build(BuildContext context) => AppButton(
        keyValue: keyValue,
        label: context.l10n.buttonHelp,
        colour: kHelpColour,
        borderColour: kHighlight,
        fullWidth: fullWidth,
        onPressed: () => openHelp(anchor),
      );
}

/// A dialog's row of buttons, HELP first: spaced evenly and centred across the row, and on a narrow phone wrapping to a second
/// row centred the same way (ID-810, Andrew 2026-12-03). HELP used to sit at the left with the rest pushed to the right, so the
/// gaps between them were uneven.
///
/// The space is the row's 4 and each button's own 4 either side, with no spacing of the Wrap's own: Wrap adds its spacing only
/// between buttons, which left the ends 8 narrower than the gaps.
Widget dialogButtons(String helpAnchor, List<Widget> buttons) => SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          runAlignment: WrapAlignment.center,
          runSpacing: 8,
          children: [
            for (final b in [HelpButton(anchor: helpAnchor), ...buttons]) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: b),
          ],
        ),
      ),
    );

/// `actions:` for an AlertDialog: one [dialogButtons] row, since the dialog would put HELP among the others at the right.
List<Widget> dialogActions(String helpAnchor, List<Widget> buttons) => [dialogButtons(helpAnchor, buttons)];
