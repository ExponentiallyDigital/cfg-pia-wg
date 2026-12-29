// SETTINGS' two pop-ups that scroll part of themselves, HOME SCREEN WIDGET KEY and SECURE STARTUP, can be read to their
// last line on a small phone in every language (ID-1304). Both are opened from the real screen. They keep their buttons,
// and SECURE STARTUP its two choices, in view, so they are not the shared AppAlert.
import 'package:cfg_pia_wg/app_language.dart' show languageLocale;
import 'package:cfg_pia_wg/app_shell.dart' show buildAppTheme;
import 'package:cfg_pia_wg/build_info_service.dart' show buildInfoChannel;
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/screens/settings_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widget_key.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../screen_checks.dart';
import '../stand_in_font.dart';
import '../watchdog_test_utils.dart';

/// Each row that opens one, with a text that is only in the pop-up.
const _popups = {'settings_widget_key': 'widget_key_help', 'settings_secure_startup': 'secure_startup_text'};

/// What is wrong with the pop-up on the screen, whose last text is [last].
Future<List<String>> _faults(WidgetTester tester, Size size, String last) async {
  final dialog = find.byType(Dialog);
  final faults = <String>[];
  final thrown = tester.takeException();
  if (thrown != null) faults.add('$thrown'.split('\n').first);
  faults.addAll(textFaults('').where((f) => !f.startsWith('missing')));
  final body = find.descendant(of: dialog, matching: find.byType(SingleChildScrollView));
  final shown = tester.getSize(body).height;
  final whole = tester.getSize(find.byKey(Key(last))).height;
  if (whole > shown && shown < 40) faults.add('only ${shown.toInt()} of the text shows at a time');
  if (shown >= 1) {
    await tester.drag(body, const Offset(0, -5000), warnIfMissed: false);
    await tester.pumpAndSettle();
  }
  if (tester.getRect(find.byKey(Key(last))).bottom > tester.getRect(body).bottom + 1) faults.add('the end is out of reach');
  for (final b in find.descendant(of: dialog, matching: find.byType(OutlinedButton)).evaluate()) {
    final r = tester.getRect(find.byWidget(b.widget));
    final scrolls = find.descendant(of: body, matching: find.byWidget(b.widget)).evaluate().isNotEmpty;
    if (!scrolls && (r.left < 0 || r.right > size.width || r.bottom > size.height)) faults.add('a button is off the screen');
  }
  return faults;
}

void main() {
  tearDown(() => currentL10n = englishL10n);

  for (final locale in AppLocalizations.supportedLocales) {
    final code = lookupAppLocalizations(locale).localeName;
    testWidgets('WIDGET KEY and SECURE STARTUP can be read to their end in $code', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(buildInfoChannel, (_) async => 'Pixel 7 Pro');
      addTearDown(() => messenger.setMockMethodCallHandler(buildInfoChannel, null));
      FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform({});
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
          for (final MapEntry(key: row, value: last) in _popups.entries) {
            final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {})
              ..routerIp = '192.168.1.1'
              ..sshUsername = 'admin'
              ..sshPassword = 'pw'
              ..routerConnected = true;
            await tester.pumpWidget(SessionScope(
              key: UniqueKey(),
              controller: c,
              child: MaterialApp(
                theme: buildAppTheme(),
                locale: languageLocale(code),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                  body: SettingsScreen(
                    testWidgetKeyStore: WidgetKeyStore(),
                    testClientFactory: (_, _, _) async => RecordingSSHClient(responder: (_) => ''),
                    testBatteryOptimised: () async => true,
                  ),
                ),
              ),
            ));
            await tester.pumpAndSettle();
            tester.takeException(); // the screen behind is the picture test's to check
            await tester.ensureVisible(find.byKey(Key(row)));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(Key(row)));
            await tester.pumpAndSettle();
            wrong.addAll((await _faults(tester, size, last)).map((f) => '$row, ${size.width.toInt()} wide, text $scale: $f'));
            await tester.pumpWidget(const SizedBox());
            c.dispose();
          }
        }
      }
      expect(wrong, isEmpty, reason: wrong.join('\n'));
    });
  }
}
