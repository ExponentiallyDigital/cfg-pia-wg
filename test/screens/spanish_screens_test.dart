// Every screen is opened in Spanish at a small phone's size, and nothing overflows (ID-444). Spanish runs longer than
// English. The router screens show their login forms here; their lists are fitted on the emulator.

import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/screens/about_screen.dart';
import 'package:cfg_pia_wg/screens/settings_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/log_buttons.dart';
import 'package:cfg_pia_wg/widgets/paywall.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../watchdog_test_utils.dart';

/// The app's real monospace face is narrower than the test font, which draws every character as a full square, so text
/// is scaled to the width a monospace character has, 0.6 of its height.
const double _kMonoScale = 0.6;

/// The remembered address, kept in memory: a widget test's fake clock never completes real file work.
class _MemoryPrefs extends RouterPrefs {
  String value = '';

  @override
  Future<String> load() async => value;

  @override
  Future<String> remember(String ip) async => value = ip.trim();
}

void main() {
  tearDown(() => currentL10n = englishL10n);

  for (final destination in AppDestination.values.where((d) => d != AppDestination.menu)) {
    testWidgets('${destination.name} fits a 360 wide screen in Spanish', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = _kMonoScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final controller = SessionController();
      controller.language.value = 'es';
      await tester.pumpWidget(PiaWgApp(controller: controller));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'the main menu');

      final row = find.byKey(Key('menu_${destination.routeName}'));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(currentL10n.localeName, 'es', reason: 'the screen was built in Spanish');
      expect(controller.currentDestination, destination);
      expect(find.byKey(const Key('about_translation_link')), destination == AppDestination.about ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  }

  // The purchase screen is reached from a gated action, so it is opened here by itself, with each of its longest pitches.
  for (final (name, pitch) in [('watchdog', () => Pitch.watchdog), ('assign', () => Pitch.assign)]) {
    testWidgets('the purchase screen ($name) fits a 360 wide screen in Spanish', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = _kMonoScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      currentL10n = lookupAppLocalizations(const Locale('es'));
      final controller = SessionController();
      Paywall.offer = PaywallOffer(price: r'US$9.99', purchase: () async => false, restore: () async => false);
      addTearDown(() => Paywall.offer = null);
      await tester.pumpWidget(SessionScope(
        controller: controller,
        child: MaterialApp(
          locale: const Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => Scaffold(body: child),
          home: Builder(builder: (ctx) => TextButton(onPressed: () => Paywall.show(ctx, controller, pitch: pitch()), child: const Text('open'))),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining(currentL10n.paywallLineOnce), findsOneWidget);
      expect(tester.takeException(), isNull);
      controller.dispose();
    });
  }

  // SETTINGS' pop-ups, each opened from its row on a connected router, and the language picker among them (ID-1059).
  for (final row in [
    'settings_reboot_router',
    'settings_widget_key',
    'settings_secure_startup',
    'settings_forget_router_ip',
    'settings_del_pia_servers',
    'settings_del_pia_cert',
    'settings_max_vpns',
    'settings_uninstall',
    'settings_language',
  ]) {
    testWidgets('the pop-up of $row fits a 360 wide screen in Spanish', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = _kMonoScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      currentL10n = lookupAppLocalizations(const Locale('es'));
      FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform({});
      final controller = SessionController(tickInterval: const Duration(hours: 1), routerPrefs: _MemoryPrefs())
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      await controller.rememberRouterIp('192.168.1.1');
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('es'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SessionScope(
          controller: controller,
          child: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: (_) => ''))),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key(row)));
      await tester.tap(find.byKey(Key(row)));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsWidgets, reason: 'no pop-up to fit');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  }

  // The rows at the foot of the log and report screens, as their screens fill them (ID-1062).
  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('every foot row keeps each word on one line inside its button at $width wide, in Spanish', (tester) async {
      tester.view.physicalSize = Size(width, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = _kMonoScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      currentL10n = lookupAppLocalizations(const Locale('es'));
      final l = currentL10n;
      final rows = [
        [l.buttonHelp, l.buttonCopy, l.buttonRefresh, l.buttonHome],
        [l.buttonHelp, l.buttonCopy, l.buttonClear, l.buttonHome],
        [l.buttonHelp, l.buttonRefresh, l.buttonHome],
        [l.buttonCopy, l.buttonRefresh, l.buttonClear, l.buttonClose],
      ];
      for (final labels in rows) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LogButtonRow(children: [for (final s in labels) LogButton(keyValue: s, label: s, onPressed: () {})]),
            ),
          ),
        ));
        expect(tester.takeException(), isNull);
        for (final s in labels) {
          final button = tester.getRect(find.byKey(Key(s))), word = tester.getRect(find.text(s));
          expect(word.left, greaterThanOrEqualTo(button.left + 2), reason: '$s at $width');
          expect(word.right, lessThanOrEqualTo(button.right - 2), reason: '$s at $width');
        }
        expect(tester.getRect(find.byKey(Key(labels.last))).right, lessThanOrEqualTo(width - 16 + 0.5));
      }
    });
  }

  test('a translation problem is reported with the language and the build, in English', () {
    final url = Uri.parse(translationIssueUrl(null, 'es'));
    expect(url.path, endsWith('/issues/new'));
    expect(url.queryParameters['title'], startsWith('[TRANSLATION] (es)'));
    expect(url.queryParameters['body'], contains('Language: es'));
  });
}
