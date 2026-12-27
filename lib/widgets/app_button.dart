// widgets/app_button.dart - the house button, and the one place a button's colour is decided.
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
// HOUSE STYLE (CONTEXT.md): every button is bordered and unfilled, with its border and label in
// one colour, and that colour says what the button does. The paywall is the one exemption. The main
// menu follows the same colours in a row layout of its own (ID-031), so it does not use this widget.
//
// The app had drifted into four looks - filled teal, bare text links, bordered teal and bordered
// grey - chosen screen by screen. A reader cannot learn what a colour means when the same action
// is teal-filled on one screen and a grey link on the next, so the choice now lives here.
//
// Controls with a layout of their own - HOME, the log button row, the settings rows - keep that
// layout but take their colour from [AppButton.tint], so the meaning cannot drift either.

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../l10n.dart';

/// What a button does. This, and nothing about the screen it sits on, decides its colour.
enum ButtonRole {
  /// Does something. Teal.
  action,

  /// Destroys, removes, discards, reboots or exits. Red.
  destructive,

  /// A way out that changes nothing - CANCEL, CLOSE, NOT NOW. Grey.
  dismiss,
}

/// A bordered, unfilled button whose border and label share the colour of its [role].
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.keyValue,
    this.role = ButtonRole.action,
    this.icon,
    this.fullWidth = false,
    this.busy = false,
    this.fontSize,
    this.colour,
    this.borderColour,
    this.compact = false,
  });

  /// Less padding above and below the label, for a button that sits beside a heading and not in a column of controls
  /// (DEVICES' REFRESH, ID-965).
  final bool compact;

  /// A border in another colour than the label, for HELP alone: its label peach, its border the house teal, as HOME's is
  /// beside it (ID-808, Andrew 2026-12-03). A disabled button keeps one colour, `kHint`.
  final Color? borderColour;

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;

  /// Applied to the inner button, so `find.byKey` lands on the ButtonStyleButton tests inspect.
  final String? keyValue;

  final ButtonRole role;
  final IconData? icon;

  /// For actions on a screen. Dialog actions keep their label's width.
  final bool fullWidth;

  /// Replaces the label with a spinner. Pass a null [onPressed] alongside it.
  final bool busy;

  final double? fontSize;

  /// Overrides [role]'s colour for a button whose VERB carries a colour of its own (ID-118); the
  /// slot actions are the only users. A disabled button ignores it and greys out as usual, so a
  /// dead button never reads as live.
  final Color? colour;

  /// The colour for [role]. Disabled is DARKER than the dismiss grey, so a greyed-out action never
  /// reads as a live CANCEL.
  static Color tint(ButtonRole role, {required bool enabled}) {
    if (!enabled) return kHint;
    return switch (role) {
      ButtonRole.action => kHighlight,
      ButtonRole.destructive => kError,
      ButtonRole.dismiss => kMuted,
    };
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final tone = enabled ? (colour ?? tint(role, enabled: true)) : kHint;
    final style = OutlinedButton.styleFrom(
      foregroundColor: tone,
      disabledForegroundColor: kHint,
      side: BorderSide(color: enabled ? (borderColour ?? tone) : kHint),
      padding: EdgeInsets.symmetric(vertical: compact ? 10 : 14, horizontal: compact ? 14 : 16),
      // A size alone left the family to the platform: Roboto on Android, the system font on iOS, which
      // has no Roboto and falls back to it anyway. Named, so a test draws it too, not as blocks (ID-517).
      textStyle: fontSize == null ? null : TextStyle(fontSize: fontSize, fontFamily: 'Roboto', fontFamilyFallback: fontFallbackOf(context)),
    );
    final key = keyValue == null ? null : Key(keyValue!);
    final Widget child = busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: kHighlight))
        : Text(label);
    final Widget button = icon == null || busy
        ? OutlinedButton(key: key, style: style, onPressed: onPressed, child: child)
        : OutlinedButton.icon(
            key: key, style: style, onPressed: onPressed, icon: Icon(icon, size: 16), label: child);
    return fullWidth ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// A row of SETTINGS or DNS: a full-width bordered button, its icon and name on the left, with a note under it that
/// says what it does. One place for the layout both screens had copied (ID-853); each screen still decides its
/// colours, [edge] from [AppButton.tint] and [tint] the row's own colour for the name and icon (ID-514).
class NotedButton extends StatelessWidget {
  const NotedButton({
    required this.keyValue,
    required this.label,
    required this.note,
    required this.icon,
    required this.onTap,
    required this.edge,
    required this.tint,
  }) : super(key: null);

  /// Applied to the button, so `find.byKey` lands on it as it did on each screen's own.
  final String keyValue;
  final String label, note;
  final IconData icon;

  /// Null disables the button.
  final VoidCallback? onTap;
  final Color edge, tint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          key: Key(keyValue),
          style: OutlinedButton.styleFrom(
            foregroundColor: tint,
            side: BorderSide(color: edge),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            alignment: AlignmentDirectional.centerStart,
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 18, color: tint),
          label: Text(label, style: TextStyle(color: tint, fontSize: 12)),
        ),
        const SizedBox(height: 6),
        Text(leftToRight(note), style: const TextStyle(color: kMuted, fontSize: 12)),
      ]),
    );
  }
}

/// The theme's fallback fonts, for a style that names its own family. Such a style brings its own list to the text
/// engine, so without this a character the named font lacks is a box wherever the fallback was what drew it (ID-1158).
/// The app's own theme has none on a phone; the pictures' theme has one.
List<String>? fontFallbackOf(BuildContext context) => Theme.of(context).textTheme.bodyMedium?.fontFamilyFallback;
