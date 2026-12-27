// The screen check finds text cropped by a box of fixed height (ID-1255), and passes text that fits or only scrolls.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screen_checks.dart';

const String _long = 'a name of a tunnel that is long enough to wrap to a second line';

void main() {
  Future<List<String>> faults(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft, child: SizedBox(width: 200, child: child)))));
    return textFaults('CjkFallback');
  }

  testWidgets('a wrapped name in a box of one line\'s height is cropped', (tester) async {
    expect(await faults(tester, const SizedBox(height: 20, child: Text(_long))), [contains('cropped: "$_long"')]);
  });

  testWidgets('a wrapped name in a closed picker is cropped, as it was on the WATCHDOG screen', (tester) async {
    final picker = DropdownButton<int>(
      isDense: true,
      isExpanded: true,
      value: 1,
      items: const [DropdownMenuItem(value: 1, child: Text(_long))],
      onChanged: (_) {},
    );
    expect(await faults(tester, picker), [contains('cropped:')]);
  });

  testWidgets('text pushed out of something that clips it is cropped', (tester) async {
    const clipped = SizedBox(
      height: 30,
      child: ClipRect(child: OverflowBox(maxHeight: 200, alignment: Alignment.topLeft, child: Text(_long))),
    );
    expect(await faults(tester, clipped), [contains('cropped:')]);
  });

  testWidgets('text that fits, and text scrolled out of a list, are not', (tester) async {
    expect(await faults(tester, const Text(_long)), isEmpty);
    final list = SizedBox(height: 30, child: ListView(children: const [Text(_long), Text(_long)]));
    expect(await faults(tester, list), isEmpty);
  });
}
