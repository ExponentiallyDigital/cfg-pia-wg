// The main menu stays still when all of it fits on the screen, and scrolls when it doesn't (ID-995).
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/screens/main_menu_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Logical sizes, with the status and navigation bars' insets. The first two are the phones the swipe was seen on.
const _phones = {
  'Pixel 7 Pro': (size: Size(412, 892), top: 48.0, bottom: 24.0, platform: TargetPlatform.android),
  'iPhone 11': (size: Size(414, 896), top: 48.0, bottom: 34.0, platform: TargetPlatform.iOS),
};

void main() {
  Future<ScrollPosition> pumpMenu(WidgetTester tester, Size size, double top, double bottom) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
    tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
    addTearDown(tester.view.reset);
    final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
    addTearDown(c.dispose);
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(of: find.byType(MainMenuScreen), matching: find.byType(Scrollable));
    return tester.state<ScrollableState>(scrollable.first).position;
  }

  for (final phone in _phones.entries) {
    testWidgets('${phone.key}: the menu fits, and a swipe does not move it', (tester) async {
      debugDefaultTargetPlatformOverride = phone.value.platform;
      final p = phone.value;
      final position = await pumpMenu(tester, p.size, p.top, p.bottom);
      expect(position.maxScrollExtent, 0, reason: 'viewport ${position.viewportDimension}');

      final before = tester.getTopLeft(find.byKey(const Key('menu_standalone')));
      final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('menu_dns'))));
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(const Key('menu_standalone'))), before, reason: 'mid-swipe');
      await gesture.up();
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('on a screen too short for it, the menu still scrolls to the last row', (tester) async {
    final position = await pumpMenu(tester, const Size(412, 500), 24, 0);
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.ensureVisible(find.byKey(const Key('menu_review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_review')).hitTestable(), findsOneWidget);
  });
}
