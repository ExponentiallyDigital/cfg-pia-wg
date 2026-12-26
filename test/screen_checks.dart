// What a screen test asks of every piece of text on the screen (ID-1158). A helper, not a test.
//
// A missing character: Chinese and the arrow and badge symbols come from the theme's fallback fonts when the pictures are
// drawn. A style that names its own font family brings its own list to the text engine, so the fallback above it is gone and
// the characters are drawn as boxes with a cross. Seen on 2026-12-26 in the main menu's buttons, which have a ButtonStyle
// text style of their own, and in each part of an app log line.
//
// Clipped text: a paragraph that had more lines than it was given.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The first code point a Latin font can't be expected to draw: arrows, symbols, Chinese. Icon fonts use the private use
/// areas, which are left out.
bool _needsFallback(String text) => text.runes.any((r) => r >= 0x2190 && !(r >= 0xE000 && r <= 0xF8FF) && r < 0xF0000);

/// Each fault in the text on the screen, naming the text. [fallback] is the family every piece of text that needs one must
/// still carry.
List<String> textFaults(String fallback) {
  final faults = <String>{};

  void span(InlineSpan s, List<String>? above) {
    if (s is! TextSpan) return;
    final style = s.style;
    final own = style?.fontFamilyFallback;
    final here = style?.fontFamily != null ? own : (own ?? above);
    final text = s.text ?? '';
    if (_needsFallback(text) && !(here?.contains(fallback) ?? false)) faults.add('missing characters: "$text"');
    for (final child in s.children ?? const <InlineSpan>[]) {
      span(child, here);
    }
  }

  void visit(RenderObject o) {
    if (o is RenderParagraph) {
      span(o.text, null);
      if (o.didExceedMaxLines) faults.add('clipped: "${o.text.toPlainText()}"');
    } else if (o is RenderEditable && o.text != null) {
      span(o.text!, null);
    }
    o.visitChildren(visit);
  }

  visit(WidgetsBinding.instance.rootElement!.findRenderObject()!);
  return faults.toList();
}
