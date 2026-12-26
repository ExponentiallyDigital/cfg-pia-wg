// The main menu needs no scrolling on a Pixel 7 Pro, at Android's font size and at one step up (ID-1144, ID-1158).
// A helper, not a test: one test file calls it for the Latin languages and one for Chinese, since each draws with its own
// line height (stand_in_font.dart) and a font, once loaded, stays loaded for the whole file.
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/screens/main_menu_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'stand_in_font.dart';

/// Registers a test for each of [codes] at each font size, drawn with a face that rises [ascender] and falls [descender]
/// thousandths of the size.
void menuFitTests(List<String> codes, {required int ascender, required int descender}) {
  tearDown(() => currentL10n = englishL10n);

  // Android's "Font size" slider: the default, and the third of its seven steps, where the fault was reported.
  for (final scale in [1.0, 1.15]) {
    for (final code in codes) {
      testWidgets('the menu fits a Pixel 7 Pro in $code at font size $scale', (tester) async {
        for (final family in ['Roboto', 'monospace']) {
          await loadStandInFont(family, ascender: ascender, descender: descender);
        }
        // A loaded font asks for a frame a moment later: let it, before anything is built.
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
        tester.view.viewPadding = const FakeViewPadding(top: 48, bottom: 24);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
        addTearDown(c.dispose);
        c.language.value = code;
        await tester.pumpWidget(PiaWgApp(controller: c));
        await tester.pumpAndSettle();
        expect(currentL10n.localeName, code);
        final scrollable = find.descendant(of: find.byType(MainMenuScreen), matching: find.byType(Scrollable));
        final position = tester.state<ScrollableState>(scrollable.first).position;
        final row = tester.getSize(find.byKey(const Key('menu_standalone'))).height;
        expect(position.maxScrollExtent, 0, reason: 'rows are $row high in ${position.viewportDimension}');
      });
    }
  }
}
