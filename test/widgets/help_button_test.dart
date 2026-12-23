// test/widgets/help_button_test.dart - the HELP button on every screen and dialog (ID-739).
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/help_anchors.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_button.dart';
import 'package:cfg_pia_wg/widgets/help_button.dart';
import 'package:cfg_pia_wg/widgets/log_buttons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Answers url_launcher's channel and records every address it was asked to open.
List<String> _mockLauncher(WidgetTester tester) {
  final launched = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') launched.add((call.arguments as Map)['url'] as String);
    return true; // also answers canLaunch
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return launched;
}

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  test('helpUrl opens the README at the anchor, or at the top without one', () {
    expect(helpUrl('59-settings'), '$kReadmeUrl#59-settings');
    expect(helpUrl(''), kReadmeUrl);
    expect(kReadmeUrl, 'https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/README.md');
    currentL10n = lookupAppLocalizations(const Locale('es'));
    addTearDown(() => currentL10n = englishL10n);
    expect(helpUrl('59-settings'), 'https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/README.es.md#59-settings');
    expect(kQuickStartUrl, 'https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/QUICKSTART.es.md');
  });

  // ID-1061 (Andrew, 2026-12-23): the phone's own browser, not a view inside the app, from a HELP button and from the menu.
  testWidgets('HELP asks for the external browser, on a button and on the main menu', (tester) async {
    final asked = <Map<Object?, Object?>>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') asked.add(call.arguments as Map<Object?, Object?>);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(_host(const HelpButton(anchor: kHelpDns)));
    await tester.tap(find.byKey(const Key('dialog_help')));
    await tester.pump();
    final controller = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
    await tester.pumpWidget(PiaWgApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('menu_help')));
    await tester.tap(find.byKey(const Key('menu_help')));
    await tester.pumpAndSettle();
    expect(asked, hasLength(2));
    for (final call in asked) {
      expect((call['useWebView'], call['useSafariVC']), (false, false), reason: '$call');
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('the button is HELP in the HELP colour, bordered, and opens its anchor', (tester) async {
    final launched = _mockLauncher(tester);
    await tester.pumpWidget(_host(const HelpButton(anchor: kHelpDns)));
    expect(find.text('HELP'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.byKey(const Key('dialog_help')));
    expect(button.style!.foregroundColor!.resolve(<WidgetState>{}), kHelpColour);
    expect(kHelpColour, const Color(0xFFFFC9A3), reason: 'peach, Andrew\'s choice D of 2026-11-29');
    // ID-808 (Andrew, 2026-12-03): the border is the house teal, as HOME's is, the label still peach.
    expect(button.style!.side!.resolve(<WidgetState>{})!.color, kHighlight);
    await tester.tap(find.byKey(const Key('dialog_help')));
    await tester.pump();
    expect(launched, ['$kReadmeUrl#$kHelpDns']);
  });

  // ID-810 (Andrew, 2026-12-03): HELP first, then the others, with the same space between each and at both ends, centred. HELP sat
  // at the left with the others pushed right, so the gaps were uneven.
  testWidgets('a dialog\'s row has HELP first, and every button evenly spaced and centred', (tester) async {
    await tester.pumpWidget(_host(Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: dialogButtons(kHelpSettings, [
          AppButton(label: 'CANCEL', keyValue: 'c', role: ButtonRole.dismiss, onPressed: () {}),
          AppButton(label: 'SAVE', keyValue: 's', onPressed: () {}),
        ]),
      ),
    )));
    final help = tester.getRect(find.byKey(const Key('dialog_help')));
    final cancel = tester.getRect(find.byKey(const Key('c'))), save = tester.getRect(find.byKey(const Key('s')));
    expect(help.top, cancel.top, reason: 'one row');
    expect(help.left, lessThan(cancel.left));
    final gaps = [help.left, cancel.left - help.right, save.left - cancel.right, 400 - save.right];
    for (final g in gaps) {
      expect(g, closeTo(gaps.first, 1), reason: 'gaps $gaps');
    }
  });

  testWidgets('too narrow for all the buttons, they wrap and nothing overflows', (tester) async {
    await tester.pumpWidget(_host(SizedBox(
      width: 280,
      child: dialogButtons(kHelpWatchdog, [
        AppButton(label: 'CANCEL', keyValue: 'c', role: ButtonRole.dismiss, onPressed: () {}),
        AppButton(label: 'DEPLOY ANYWAY', keyValue: 'd', onPressed: () {}),
      ]),
    )));
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byKey(const Key('d'))).top, greaterThan(tester.getRect(find.byKey(const Key('c'))).top - 1));
  });

  testWidgets('a LogButtonRow\'s HELP is the first button, then the others', (tester) async {
    final launched = _mockLauncher(tester);
    await tester.pumpWidget(_host(LogButtonRow(children: [
      logHelpButton(kHelpRouterLog, keyValue: 'h'),
      LogButton(keyValue: 'a', label: 'COPY', onPressed: () {}),
      LogButton(keyValue: 'b', label: 'HOME', onPressed: () {}),
    ])));
    expect(tester.getRect(find.byKey(const Key('h'))).left, lessThan(tester.getRect(find.byKey(const Key('a'))).left));
    final help = tester.widget<OutlinedButton>(find.byKey(const Key('h')));
    expect(help.style!.side!.resolve(<WidgetState>{})!.color, kHighlight, reason: 'the house teal round it (ID-808)');
    expect(help.style!.foregroundColor!.resolve(<WidgetState>{}), kHelpColour, reason: 'its label still peach');
    await tester.tap(find.byKey(const Key('h')));
    await tester.pump();
    expect(launched, ['$kReadmeUrl#$kHelpRouterLog']);
  });

  group('a screen', () {
    SessionController quiet() =>
        SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

    // ID-808 (Andrew, 2026-12-03): HELP and HOME share the bottom row, each half the width, HELP at the left. HELP was a line of
    // its own above HOME (ID-739).
    testWidgets('has HELP beside HOME, each half the row, HELP at the left, opening its own section', (tester) async {
      final launched = _mockLauncher(tester);
      final c = quiet();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('menu_about')));
      await tester.tap(find.byKey(const Key('menu_about')));
      await tester.pumpAndSettle();

      final help = tester.getRect(find.byKey(const Key('screen_help')));
      final home = tester.getRect(find.byKey(const Key('screen_close')));
      expect(help.top, home.top, reason: 'one row');
      expect(help.right, lessThan(home.left), reason: 'HELP at the left');
      expect(help.width, closeTo(home.width, 0.5), reason: 'equal halves');
      await tester.tap(find.byKey(const Key('screen_help')));
      await tester.pump();
      expect(launched, ['$kReadmeUrl#$kHelpAbout']);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });
}
