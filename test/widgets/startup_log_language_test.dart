// test/widgets/startup_log_language_test.dart - what the app writes to its log as it starts is in the language the app
// shows (ID-1090). The background refreshes' line was written before the saved language was loaded, so a Spanish app
// showed it in English.
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/background_refresh_log.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (picked, expected) in [('es', 'Actualizaciones en segundo plano'), ('en', 'Background refreshes')]) {
    testWidgets('the background refreshes are logged in the chosen language: $picked', (tester) async {
      final was = currentL10n;
      addTearDown(() => currentL10n = was);
      late final Directory dir;
      late final LanguagePrefs prefs;
      late final SessionController controller;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('startup_log');
        prefs = LanguagePrefs(directory: () async => dir);
        await prefs.save(picked);
        // A file with no run in the last 48 hours, which the app says as "none".
        await File('${dir.path}/$kBackgroundRefreshLogFile').writeAsString('');
      });
      addTearDown(() {
        // The app may still be writing the language it showed; what is left is in the system's temporary folder.
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      });
      controller = SessionController(tickInterval: const Duration(hours: 1), languagePrefs: prefs);
      addTearDown(controller.dispose);

      await tester.pumpWidget(PiaWgApp(controller: controller, refreshLog: BackgroundRefreshLog(directory: () async => dir)));
      // The two files are read on the real clock, and the frame that applies the language follows.
      for (var i = 0; i < 10 && !controller.log.any((e) => e.message.contains(expected)); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }

      final lines = controller.log.map((e) => e.message).where((m) => m.contains('48'));
      expect(lines, hasLength(1));
      expect(lines.single, contains(expected));
    });
  }
}
