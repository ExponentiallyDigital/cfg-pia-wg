// test/widgets/log_popups_fit_test.dart - the logs' search box, download warning and LOG DISPLAY SIZE pop-up, in every
// language on narrow phones (ID-1342).
//
//   sh scripts/check-screens.sh log_popups

import 'package:cfg_pia_wg/app_language.dart' show languageLocale;
import 'package:cfg_pia_wg/app_shell.dart' show buildAppTheme;
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/screens/log_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/log_size_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../screen_checks.dart';
import '../stand_in_font.dart';

/// What is wrong with what is on the screen now.
List<String> _faults(WidgetTester tester) {
  final thrown = tester.takeException();
  return [
    if (thrown != null) '$thrown'.split('\n').first,
    ...textFaults('').where((f) => !f.startsWith('missing')),
  ];
}

void main() {
  tearDown(() => currentL10n = englishL10n);

  for (final locale in AppLocalizations.supportedLocales) {
    final code = lookupAppLocalizations(locale).localeName;
    testWidgets('the search box and the pop-ups of the logs fit in $code', (tester) async {
      for (final family in ['Roboto', 'monospace']) {
        await loadStandInFont(family);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      currentL10n = lookupAppLocalizations(languageLocale(code));
      expect(currentL10n.localeName, code);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final wrong = <String>[];
      for (final scale in [1.0, 1.3]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        for (final size in const [Size(320, 568), Size(360, 640), Size(412, 732)]) {
          tester.view.physicalSize = size;
          final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {})..logEntry('a line');
          await tester.pumpWidget(SessionScope(
            key: UniqueKey(),
            controller: c,
            child: MaterialApp(
              theme: buildAppTheme(),
              locale: languageLocale(code),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: const Scaffold(body: LogScreen()),
            ),
          ));
          await tester.pumpAndSettle();
          void note(String what) => wrong.addAll(_faults(tester).map((f) => '$what, ${size.width.toInt()} wide, text $scale: $f'));

          await tester.tap(find.byKey(const Key('log_search')));
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(const Key('log_find')), 'zzz');
          await tester.pumpAndSettle();
          note('search box');
          await tester.tap(find.byKey(const Key('log_download')));
          await tester.pumpAndSettle();
          note('download warning');
          await tester.tap(find.byKey(const Key('log_download_cancel')));
          await tester.pumpAndSettle();

          showLogSizeDialog(tester.element(find.byType(LogScreen)), 11);
          await tester.pumpAndSettle();
          note('size pop-up');
          await tester.enterText(find.byKey(const Key('log_size_field')), '40');
          await tester.pumpAndSettle();
          note('size outside the limits');
          await tester.pumpWidget(const SizedBox());
          c.dispose();
        }
      }
      expect(wrong, isEmpty, reason: wrong.join('\n'));
    });
  }
}
