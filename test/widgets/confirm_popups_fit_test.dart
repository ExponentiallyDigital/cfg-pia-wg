// DISABLE's and DELETE's confirmations fit a narrow phone in every language, with every warning they can carry (ID-1303).
// Only these two pop-ups: the picture check draws whole screens and never opens them.
import 'package:cfg_pia_wg/app_language.dart' show languageLocale;
import 'package:cfg_pia_wg/app_shell.dart' show buildAppTheme;
import 'package:cfg_pia_wg/default_connection.dart' show kDefaultConnectionCommand;
import 'package:cfg_pia_wg/device_assignment.dart' show kDeviceSourcesCommand, kSourceSeparator;
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/merlin_vpn_director.dart' show kVpnDirectorRulelistPath;
import 'package:cfg_pia_wg/pia_service.dart';
import 'package:cfg_pia_wg/router_slot_service.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/slot_modal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../screen_checks.dart';
import '../stand_in_font.dart';
import '../watchdog_test_utils.dart';

const _rules = '<1>LAPTOP>192.168.1.30>>WGC1<1>TABLET>192.168.1.31>>WGC1<1>default>192.168.1.0/24>>WGC1';

/// Merlin, the longest case: wgc1 has a watchdog, two devices pinned to it, the default connection, and the router's DNS.
String _router(String cmd) {
  if (cmd == kDefaultConnectionCommand) {
    const m = '@@CFGPIAWG-DEFAULT@@';
    return ['merlin', '', '', _rules, '192.168.1.1', '255.255.255.0', '', '', ''].map((p) => '$m\n$p\n').join() + m;
  }
  if (cmd == kDeviceSourcesCommand) {
    return [
      '',
      '<AA:BB:CC:DD:EE:01>192.168.1.30>><AA:BB:CC:DD:EE:02>192.168.1.31>>',
      '<LAPTOP>AA:BB:CC:DD:EE:01>0>0>><TABLET>AA:BB:CC:DD:EE:02>0>0>>',
      '',
      '{"AA:BB:CC:DD:EE:01":{"name":"","online":1},"AA:BB:CC:DD:EE:02":{"name":"","online":1}}',
      '',
      '',
    ].join('\n$kSourceSeparator\n');
  }
  return cmd.contains(kVpnDirectorRulelistPath) ? _rules : '';
}

RouterSlots _slots() => RouterSlots(
      slots: {
        for (var i = 1; i <= 5; i++)
          i: SlotInfo(
            index: i,
            desc: i == 1 ? 'pia-aus_melbourne' : '',
            enabled: i == 1,
            killSwitch: false,
            watchdogActive: i == 1,
            watchdogConfigured: i == 1,
            emailAlerting: false,
            dns: i == 1 ? '9.9.9.9, 149.112.112.112' : '',
          ),
      },
      activeSlots: const {1},
      answeringSlots: const {1},
      routerDotServers: const {'9.9.9.9', '149.112.112.112'},
      isMerlin: true,
    );

void main() {
  tearDown(() => currentL10n = englishL10n);

  for (final locale in AppLocalizations.supportedLocales) {
    final code = lookupAppLocalizations(locale).localeName;
    testWidgets('DISABLE and DELETE fit phones 320, 360 and 412 wide in $code', (tester) async {
      for (final family in ['Roboto', 'monospace']) {
        await loadStandInFont(family);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      useMerlin();
      currentL10n = lookupAppLocalizations(languageLocale(code));
      expect(currentL10n.localeName, code);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);

      final faults = <String>[];
      for (final size in const [Size(320, 568), Size(360, 640), Size(412, 732)]) {
        tester.view.physicalSize = size;
        for (final button in ['slot_disable', 'slot_delete']) {
          final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
          final ssh = RecordingSSHClient(responder: _router);
          await tester.pumpWidget(SessionScope(
            key: UniqueKey(),
            controller: c,
            child: MaterialApp(
              theme: buildAppTheme(),
              locale: languageLocale(code),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: SlotModal(
                mode: SlotModalMode.manage,
                controller: c,
                connect: () async => ssh,
                initialSlots: _slots(),
                helpersChecked: true,
                piaService: PiaService(),
                quietRefreshInterval: null,
              ),
            ),
          ));
          await tester.pumpAndSettle();
          for (final key in ['slot_row_1', button]) {
            await tester.ensureVisible(find.byKey(Key(key)));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(Key(key)));
            await tester.pumpAndSettle();
          }
          // All of it is there, so what is measured is the longest it can be.
          final warning = tester.widget<Text>(find.byKey(const Key('confirm_warning'))).textSpan!.toPlainText();
          expect(warning.split('\n\n'), hasLength(3), reason: warning);
          expect(warning, contains('LAPTOP'));
          expect(warning, contains('149.112.112.112'));
          expect(warning, contains(button == 'slot_delete' ? currentL10n.defaultDeleting : currentL10n.defaultDisabling));

          final where = '$button at ${size.width.toInt()} x ${size.height.toInt()}';
          final thrown = tester.takeException();
          if (thrown != null) faults.add('$where: ${'$thrown'.split('\n').first}');
          faults.addAll(textFaults('').where((f) => !f.startsWith('missing')).map((f) => '$where: $f'));
          // Scrolled to its end, the last line of the warning is above the buttons, and the buttons are on the screen.
          final dialog = find.byType(AlertDialog);
          final body = find.descendant(of: dialog, matching: find.byType(SingleChildScrollView));
          final buttons = find.descendant(of: dialog, matching: find.byType(OutlinedButton));
          if (body.evaluate().length != 1) {
            faults.add('$where: the text does not scroll');
          } else {
            await tester.drag(body, const Offset(0, -3000));
            await tester.pumpAndSettle();
            final end = tester.getRect(find.byKey(const Key('confirm_warning'))).bottom;
            if (end > tester.getRect(body).bottom + 1) faults.add('$where: the end of the warning is out of reach');
          }
          expect(buttons, findsNWidgets(3), reason: 'HELP, CANCEL and the action');
          for (final b in buttons.evaluate()) {
            final r = tester.getRect(find.byWidget(b.widget));
            if (r.left < 0 || r.right > size.width || r.bottom > size.height) faults.add('$where: a button is off the screen');
          }
          await tester.pumpWidget(const SizedBox());
          c.dispose();
        }
      }
      expect(faults, isEmpty, reason: faults.join('\n'));
    });
  }
}
