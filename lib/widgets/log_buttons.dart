// widgets/log_buttons.dart - the three-button row both log screens carry.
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
// COPY REFRESH HOME on the router log, COPY CLEAR CLOSE on the watchdog log. Shared so the two
// cannot drift apart, which they had: one carried bare TextButtons that read as three unrelated
// links while every other button in the app is bordered.
//
// House style says HOME is full width on every screen. These two are the deliberate exception -
// a row of three cannot also be one full-width button - and that is recorded in CONTEXT.md so it
// does not get "fixed" later.

import 'package:material_ui/material_ui.dart';

import 'app_button.dart';
import 'help_button.dart';

import '../app_colors.dart';
import '../l10n.dart';

/// The gap between two buttons, narrowed when the words are short of room.
const double _kGap = 12, _kNarrowGap = 8;

/// The margin each side of a word below which the gap is narrowed, and below which the words shrink.
const double _kComfortableMargin = 6, _kLeastMargin = 2;

/// Buttons across one row, each as wide as its word plus an equal share of what is left over, so a long word such as
/// ACTUALIZAR has the same margin as HOME (ID-1062). Where the words don't fit, each shrinks a little instead of wrapping.
class LogButtonRow extends StatelessWidget {
  const LogButtonRow({super.key, required this.children});
  final List<LogButton> children;

  /// The width of each button and the gap between them, for words this wide in a row this wide.
  static (List<double>, double) _share(List<double> words, double row) {
    final n = words.length;
    final total = words.fold<double>(0, (a, b) => a + b);
    double marginWith(double gap) => (row - gap * (n - 1) - total) / (2 * n);
    final gap = marginWith(_kGap) < _kComfortableMargin ? _kNarrowGap : _kGap;
    final margin = marginWith(gap);
    if (margin >= _kLeastMargin) return ([for (final w in words) w + 2 * margin], gap);
    final each = (row - gap * (n - 1)) / (total + 2 * _kLeastMargin * n);
    return ([for (final w in words) (w + 2 * _kLeastMargin) * each], gap);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final style = Theme.of(context).textTheme.labelLarge;
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        final words = [
          for (final button in children)
            (TextPainter(text: TextSpan(text: button.label, style: style), textScaler: scaler, textDirection: direction)..layout())
                .width
        ];
        final (widths, gap) = _share(words, constraints.maxWidth);
        return Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(width: gap),
              SizedBox(width: widths[i], child: children[i]),
            ],
          ],
        );
      });
}

/// One button in a [LogButtonRow]: bordered and teal, or red where it destroys something.
class LogButton extends StatelessWidget {
  const LogButton({
    super.key,
    required this.keyValue,
    required this.label,
    required this.onPressed,
    this.destructive = false,
    this.busy = false,
    this.colour,
    this.borderColour,
  });

  final String keyValue, label;
  final VoidCallback? onPressed;
  final bool destructive, busy;

  /// A colour of its own, for the one button whose colour is not its role's: HELP (ID-739).
  final Color? colour;

  /// HELP's border, the house teal, while its label keeps [colour] (ID-808).
  final Color? borderColour;

  @override
  Widget build(BuildContext context) {
    final role = destructive ? ButtonRole.destructive : ButtonRole.action;
    final tint = colour != null && onPressed != null ? colour! : AppButton.tint(role, enabled: onPressed != null);
    return OutlinedButton(
      key: Key(keyValue),
      style: OutlinedButton.styleFrom(
        foregroundColor: tint,
        side: BorderSide(color: onPressed != null ? (borderColour ?? tint) : tint),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: _kLeastMargin),
      ),
      onPressed: onPressed,
      child: busy
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: kHighlight))
          : FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false)),
    );
  }
}

/// HELP at the left of a [LogButtonRow], opening the README at [anchor] (ID-739). The row's buttons are not full width, so HELP
/// takes the left, and the rest keep their order.
LogButton logHelpButton(String anchor, {String keyValue = 'log_help'}) =>
    LogButton(keyValue: keyValue, label: currentL10n.buttonHelp, colour: kHelpColour, borderColour: kHighlight, onPressed: () => openHelp(anchor));
