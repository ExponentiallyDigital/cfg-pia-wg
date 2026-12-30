// widgets/log_chunk.dart - the lines of APP LOG, ROUTER LOG and the watchdog log, drawn a block at a time (ID-1342).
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
// A block is ONE `Text.rich`, so a selection carries its line breaks and laying it out stays cheap (ID-004, measured
// again for ID-1342: a widget a line cost three times as much). What a search found is painted behind the text and is no
// part of it: marked in the text, each letter typed laid the whole log out again, half a second for 599 KB.

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../log_search.dart';
import 'slot_text.dart';

/// The gap between two entries at the size the logs open at, which grows with the letters.
const double _kEntryGapPerSize = 4.5 / 11;

/// One line of a log: what it says, what type it is, its colour and, where it has one, the icon before it.
class LogLine {
  const LogLine(this.text, this.kind, {this.colour, this.icon});
  final String text;
  final LogKind kind;

  /// Null is the plain text colour.
  final Color? colour;
  final IconData? icon;
}

/// How a log's blocks are drawn.
class LogLook {
  const LogLook({required this.size, this.height, this.direction, this.semantics = false});
  final int size;

  /// The line height, or null for the face's own.
  final double? height;
  final TextDirection? direction;

  /// ROUTER LOG alone: each line is marked for a screen reader, the block being one text.
  final bool semantics;

  TextStyle get style => TextStyle(fontSize: size.toDouble(), fontFamily: 'monospace', height: height, color: kText);

  bool _same(LogLook? other) =>
      other != null && size == other.size && height == other.height && direction == other.direction && semantics == other.semantics;
}

/// [lines] in blocks of [size], each line as [line] makes it.
List<LogChunk> logBlocks<T>(List<T> lines, int size, LogLine Function(T) line) =>
    [for (var i = 0; i < lines.length; i += size) LogChunk([for (final l in lines.skip(i).take(size)) line(l)])];

/// A block of lines, and the text last built from it, which is reused while nothing about it has changed.
class LogChunk {
  LogChunk(this.lines);
  final List<LogLine> lines;

  /// On the block's text, to ask it where a character is.
  final GlobalKey key = GlobalKey();

  /// What [_text] was built with.
  LogLook? _look;
  Widget? _text;

  /// What [findInLog] searches.
  late final List<(String, LogKind)> searched = [for (final l in lines) (l.text, l.kind)];

  /// Where each line's first character is in the block's text, an icon taking one place.
  late final List<int> starts = () {
    final at = <int>[];
    var n = 0;
    for (final l in lines) {
      if (l.icon != null) n++;
      at.add(n);
      n += l.text.length + 1;
    }
    return at;
  }();

  /// The block's text, with [hits] marked. [present] is the one of them the reader is at, or null when it is in another block.
  Widget text(LogLook look, {List<LogHit> hits = const [], LogHit? present}) {
    if (!look._same(_look)) {
      _look = look;
      _text = Text.rich(
        TextSpan(children: [for (var i = 0; i < lines.length; i++) ..._line(i, look)]),
        key: key,
        style: look.style,
        textDirection: look.direction,
      );
    }
    return CustomPaint(painter: _FoundPainter(this, hits, present), child: _text);
  }

  List<InlineSpan> _line(int i, LogLook look) {
    final line = lines[i];
    final colour = line.colour;
    final icon = line.icon;
    // A slot named in the line takes its own colour; the rest keeps the line's (ID-515).
    final parts = slotSpans(line.text, TextStyle(color: colour)).cast<TextSpan>();
    return [
      if (icon != null)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: look.size / 2),
            child: Icon(icon, size: look.size + 1, color: colour ?? kText),
          ),
        ),
      if (look.semantics) ..._spoken(parts, line.text, i) else ...parts,
      if (i < lines.length - 1)
        TextSpan(text: '\n', style: TextStyle(height: (look.height ?? 1.2) + _kEntryGapPerSize), semanticsLabel: look.semantics ? '' : null),
    ];
  }

  /// The whole line on its first part and nothing on the others, so a screen reader is given a line at a time.
  List<TextSpan> _spoken(List<TextSpan> parts, String line, int i) => [
        for (var p = 0; p < parts.length; p++)
          TextSpan(
            text: parts[p].text,
            style: parts[p].style,
            semanticsLabel: p == 0 ? line : '',
            semanticsIdentifier: p == 0 ? 'log_line_${identityHashCode(this)}_$i' : null,
          ),
      ];

  /// The text's own paragraph once it is on the screen.
  RenderParagraph? get paragraph {
    RenderParagraph? found;
    void look(RenderObject o) {
      if (found != null) return;
      if (o is RenderParagraph) {
        found = o;
      } else {
        o.visitChildren(look);
      }
    }

    final root = key.currentContext?.findRenderObject();
    if (root != null) look(root);
    return found;
  }
}

/// Tints what was found in a block, behind its text, and lines the thing the reader is at above and below (Andrew's choice,
/// 2026-12-30). Only a block that can be seen is worked out, so a search for one letter costs no more than for a word.
class _FoundPainter extends CustomPainter {
  _FoundPainter(this.chunk, this.hits, this.present);
  final LogChunk chunk;
  final List<LogHit> hits;
  final LogHit? present;

  static final Paint _tint = Paint()..color = kFound.withValues(alpha: 0.1875);
  static final Paint _edge = Paint()..color = kFound;

  /// Where the hits are, for a paragraph of [_size]. Scrolling paints again and again, and moves nothing in the block.
  List<(LogHit, Rect)>? _places;
  Size? _size;

  @override
  void paint(Canvas canvas, Size size) {
    if (hits.isEmpty) return;
    final paragraph = chunk.paragraph;
    if (paragraph == null || !_seen(paragraph)) return;
    if (_size != paragraph.size) {
      _size = paragraph.size;
      _places = [for (final hit in hits) ..._rects(paragraph, hit)];
    }
    for (final (hit, rect) in _places!) {
      canvas.drawRect(rect, _tint);
      if (!identical(hit, present)) continue;
      canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, 1), _edge);
      canvas.drawRect(Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1), _edge);
    }
  }

  static bool _seen(RenderParagraph paragraph) {
    final viewport = RenderAbstractViewport.maybeOf(paragraph);
    if (viewport is! RenderBox) return true;
    final view = viewport as RenderBox;
    final place = MatrixUtils.transformRect(paragraph.getTransformTo(view), Offset.zero & paragraph.size);
    return place.overlaps(Offset.zero & view.size);
  }

  /// A word is a box, or one a row where it wraps; a whole line is one box across the log, its icon in it.
  Iterable<(LogHit, Rect)> _rects(RenderParagraph paragraph, LogHit hit) {
    final line = chunk.starts[hit.line];
    final length = chunk.lines[hit.line].text.length;
    final boxes = paragraph
        .getBoxesForSelection(TextSelection(baseOffset: line + (hit.start ?? 0), extentOffset: line + (hit.end ?? length)))
        .map((box) => box.toRect());
    if (hit.start != null) return [for (final box in boxes) (hit, box.inflate(1))];
    if (boxes.isEmpty) return const [];
    final whole = boxes.reduce((a, b) => a.expandToInclude(b));
    return [(hit, Rect.fromLTRB(0, whole.top - 1, paragraph.size.width, whole.bottom + 1))];
  }

  @override
  bool shouldRepaint(_FoundPainter old) => !identical(old.hits, hits) || !identical(old.present, present) || !identical(old.chunk, chunk);
}
