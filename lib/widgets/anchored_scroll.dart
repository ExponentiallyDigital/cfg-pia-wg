// widgets/anchored_scroll.dart - a scroll view that stays where it is while lines go in above it (ID-1342).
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
// ROUTER LOG used to put the reader back in the frame AFTER the one that drew the new lines, so each page of the log
// showed one frame in the wrong place: 19 jumps in a 599 KB log. Here the place is put right as the new height is
// measured, before anything is drawn.

import 'package:material_ui/material_ui.dart';

class AnchoredScrollController extends ScrollController {
  /// Called just before a change above the reader: the next layout keeps the line at the top of the view there.
  void keepPlace() {
    for (final position in positions) {
      if (position is _AnchoredPosition) position.keepPlace();
    }
  }

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _AnchoredPosition(physics: physics, context: context, oldPosition: oldPosition);
}

class _AnchoredPosition extends ScrollPositionWithSingleContext {
  _AnchoredPosition({required super.physics, required super.context, super.oldPosition});

  /// How far the top of the view is from the end of what scrolls, which nothing put in above changes.
  double? _fromEnd;

  void keepPlace() {
    if (!hasContentDimensions || !hasViewportDimension) return;
    _fromEnd = maxScrollExtent + viewportDimension - pixels;
    // A change that needed no layout leaves nothing to put right, and this must not wait for a later one.
    WidgetsBinding.instance.addPostFrameCallback((_) => _fromEnd = null);
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final fromEnd = _fromEnd;
    if (fromEnd != null) {
      correctPixels((maxScrollExtent + viewportDimension - fromEnd).clamp(minScrollExtent, maxScrollExtent));
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
