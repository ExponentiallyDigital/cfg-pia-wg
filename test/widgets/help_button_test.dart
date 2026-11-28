// test/widgets/help_button_test.dart - the HELP button on every screen and dialog (ID-739).
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/help_anchors.dart';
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
  });

  testWidgets('the button is HELP in the HELP colour, bordered, and opens its anchor', (tester) async {
    final launched = _mockLauncher(tester);
    await tester.pumpWidget(_host(const HelpButton(anchor: kHelpDns)));
    expect(find.text('HELP'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.byKey(const Key('dialog_help')));
    expect(button.style!.foregroundColor!.resolve(<WidgetState>{}), kHelpColour);
    expect(kHelpColour, const Color(0xFFFFC9A3), reason: 'peach, Andrew\'s choice D of 2026-11-29');
    await tester.tap(find.byKey(const Key('dialog_help')));
    await tester.pump();
    expect(launched, ['$kReadmeUrl#$kHelpDns']);
  });

  testWidgets('a dialog\'s row has HELP at the left and the other buttons at the right', (tester) async {
    await tester.pumpWidget(_host(SizedBox(
      width: 400,
      child: dialogButtons(kHelpSettings, [
        AppButton(label: 'CANCEL', keyValue: 'c', role: ButtonRole.dismiss, onPressed: () {}),
        AppButton(label: 'SAVE', keyValue: 's', onPressed: () {}),
      ]),
    )));
    final help = tester.getRect(find.byKey(const Key('dialog_help')));
    final cancel = tester.getRect(find.byKey(const Key('c'))), save = tester.getRect(find.byKey(const Key('s')));
    expect(help.left, lessThan(cancel.left));
    expect(cancel.right, lessThan(save.left));
    expect(save.right, moreOrLessEquals(tester.getRect(find.byType(SizedBox).first).right, epsilon: 1), reason: 'the action sits at the right');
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
    await tester.tap(find.byKey(const Key('h')));
    await tester.pump();
    expect(launched, ['$kReadmeUrl#$kHelpRouterLog']);
  });

  group('a screen', () {
    SessionController quiet() =>
        SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

    testWidgets('has HELP, full width, directly above HOME, opening its own section', (tester) async {
      final launched = _mockLauncher(tester);
      final c = quiet();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('menu_about')));
      await tester.tap(find.byKey(const Key('menu_about')));
      await tester.pumpAndSettle();

      final help = tester.getRect(find.byKey(const Key('screen_help')));
      final home = tester.getRect(find.byKey(const Key('screen_close')));
      expect(help.width, home.width, reason: 'full width, as HOME is');
      expect(help.left, home.left);
      expect(help.bottom, lessThan(home.top), reason: 'second last, HOME last');
      await tester.tap(find.byKey(const Key('screen_help')));
      await tester.pump();
      expect(launched, ['$kReadmeUrl#$kHelpAbout']);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });
}
