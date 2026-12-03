// test/widgets/slot_badge_test.dart - a tag's box is only as wide as its words (ID-802).
//
// DNS PATHS' key puts each tag in a 176-wide column. On a phone "plain, inside the tunnel" wraps there, and the badge's text
// took the whole width it was given, so its box ran on past the words (Andrew, 2026-12-01).
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/widgets/common_fields.dart' show SlotBadge;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The badge's text, one box per line run, as laid out.
List<TextBox> _boxes(WidgetTester tester, String label) => tester
    .renderObject<RenderParagraph>(find.byType(RichText))
    .getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length));

void main() {
  Future<(Size, double)> pumpBadge(WidgetTester tester, String label, double width) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: Align(
              alignment: Alignment.topLeft,
              child: SlotBadge(label: label, text: kWarn, border: kWarn, bg: kTagPlainBg),
            ),
          ),
        ),
      ),
    ));
    final boxes = _boxes(tester, label);
    final left = boxes.map((b) => b.left).reduce((a, b) => a < b ? a : b);
    final right = boxes.map((b) => b.right).reduce((a, b) => a > b ? a : b);
    return (tester.getSize(find.byType(SlotBadge)), right - left);
  }

  testWidgets('a label that wraps leaves a box no wider than its longest line', (tester) async {
    // 150 wide: "plain, inside" doesn't fit in what is left inside the padding, so the longest line falls well short of it.
    final (badge, longest) = await pumpBadge(tester, 'plain, inside the tunnel', 150);
    expect(_boxes(tester, 'plain, inside the tunnel').map((b) => b.top).toSet().length, greaterThan(1), reason: 'it does wrap');
    // 7 each side of padding and the half-width border.
    expect(badge.width, lessThanOrEqualTo(longest + 14 + 1 + 0.5), reason: 'box ${badge.width}, longest line $longest');
  });

  testWidgets('a label on one line is as wide as before', (tester) async {
    final (badge, longest) = await pumpBadge(tester, 'encrypted', 176);
    expect(badge.width, closeTo(longest + 14 + 1, 1));
  });
}
