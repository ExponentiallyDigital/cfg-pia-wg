// widgets/app_alert.dart - the one pop-up every confirmation, notice and error is drawn with (ID-1304).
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
// Flutter's AlertDialog gives its content the height that is left and no way to scroll, so text taller than a small
// phone lost its end, with the buttons still showing and nothing to say so. On 2026-12-29 that was found in twenty
// pop-ups. Here the content always scrolls, and the title and buttons stay in view. test/unit/app_alert_used_test.dart
// fails on an AlertDialog anywhere else in lib/.

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';

class AppAlert extends StatelessWidget {
  const AppAlert({super.key, this.title, required this.content, this.actions, this.shape, this.contentPadding});

  final Widget? title;

  /// Never a scrolling list of its own: it would take the drag and leave the rest out of reach. Null for a question the
  /// title asks whole.
  final Widget? content;
  final List<Widget>? actions;
  final ShapeBorder? shape;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: kSurface,
    shape: shape,
    title: title,
    contentPadding: contentPadding,
    content: content == null ? null : SingleChildScrollView(child: content),
    actions: actions,
  );
}
