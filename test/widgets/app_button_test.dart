// test/widgets/app_button_test.dart - the house button style (CONTEXT.md "HOUSE STYLE: every button").
//
// The colour of a button is its role, and disabled is darker than the dismiss grey. These are the
// two facts a later "just make this one teal" change would break, so they are pinned here rather
// than rediscovered on a device.
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/widgets/app_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<OutlinedButton> pumpButton(WidgetTester tester, AppButton button) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: button))));
    return tester.widget<OutlinedButton>(find.byKey(const Key('b')));
  }

  Color border(OutlinedButton b) => b.style!.side!.resolve(<WidgetState>{})!.color;

  test('each role has its own colour, and disabled is darker than dismiss', () {
    expect(AppButton.tint(ButtonRole.action, enabled: true), kHighlight);
    expect(AppButton.tint(ButtonRole.destructive, enabled: true), kError);
    expect(AppButton.tint(ButtonRole.dismiss, enabled: true), kMuted);
    for (final role in ButtonRole.values) {
      expect(AppButton.tint(role, enabled: false), kHint, reason: '$role disabled');
    }
    expect(kHint, isNot(kMuted), reason: 'a disabled action must not look like a live CANCEL');
  });

  testWidgets('it is bordered, and the border takes the role colour', (tester) async {
    final b = await pumpButton(
        tester, AppButton(keyValue: 'b', label: 'DELETE', role: ButtonRole.destructive, onPressed: () {}));
    expect(border(b), kError);
    expect(b.style!.backgroundColor?.resolve(<WidgetState>{}), anyOf(isNull, Colors.transparent),
        reason: 'unfilled: only the main menu and the paywall have filled buttons');
  });

  testWidgets('a null onPressed disables it and greys the border', (tester) async {
    final b = await pumpButton(tester, const AppButton(keyValue: 'b', label: 'APPLY', onPressed: null));
    expect(b.onPressed, isNull);
    expect(border(b), kHint);
  });

  testWidgets('busy shows a spinner instead of the label', (tester) async {
    await pumpButton(tester, const AppButton(keyValue: 'b', label: 'SAVE', busy: true, onPressed: null));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('SAVE'), findsNothing);
  });

  testWidgets('fullWidth fills the available width', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(width: 300, child: AppButton(keyValue: 'b', label: 'GO', fullWidth: true, onPressed: () {})),
      ),
    ));
    expect(tester.getSize(find.byKey(const Key('b'))).width, 300);
  });

  // ID-853: the SETTINGS and DNS rows, one widget where each screen had its own copy.
  group('NotedButton', () {
    Future<void> pumpRow(WidgetTester tester, VoidCallback? onTap) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: NotedButton(
                  keyValue: 'row', label: 'DNS SETTINGS', note: 'Changes nothing.', icon: Icons.dns_outlined,
                  onTap: onTap, edge: kHighlight, tint: kWarn),
            ),
          ),
        ));

    testWidgets('the border takes the edge colour, the name and icon the row colour, and the note is under it',
        (tester) async {
      var taps = 0;
      await pumpRow(tester, () => taps++);
      final b = tester.widget<OutlinedButton>(find.byKey(const Key('row')));
      expect(border(b), kHighlight);
      expect(tester.widget<Text>(find.text('DNS SETTINGS')).style!.color, kWarn);
      expect(tester.widget<Icon>(find.byIcon(Icons.dns_outlined)).color, kWarn);
      final note = tester.widget<Text>(find.text('Changes nothing.'));
      expect((note.style!.color, note.style!.fontSize), (kMuted, 12));
      expect(tester.getTopLeft(find.text('Changes nothing.')).dy,
          greaterThan(tester.getBottomLeft(find.byKey(const Key('row'))).dy));
      expect(tester.getSize(find.byKey(const Key('row'))).width, 300, reason: 'full width');
      await tester.tap(find.byKey(const Key('row')));
      expect(taps, 1);
    });

    testWidgets('a null onTap disables it', (tester) async {
      await pumpRow(tester, null);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('row'))).onPressed, isNull);
    });
  });
}
