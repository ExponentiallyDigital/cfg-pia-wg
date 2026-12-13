// test/widgets/quickstart_offer_test.dart - the pop-up that offers the quick start to a new user (ID-866).
import 'dart:io';

import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/help_anchors.dart';
import 'package:cfg_pia_wg/quickstart_prefs.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Records what url_launcher was asked to open; [opens] false stands for a phone with no browser.
List<Map<Object?, Object?>> _mockLauncher(WidgetTester tester, {bool opens = true}) {
  final launched = <Map<Object?, Object?>>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') launched.add(call.arguments as Map<Object?, Object?>);
    return opens;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return launched;
}

/// In memory, so no test waits on real file I/O; the file itself is tested on its own below.
class _Prefs extends QuickStartPrefs {
  _Prefs({this.off = false, this.stores = true});

  bool off;
  final bool stores;

  @override
  Future<bool> turnedOff() async => off;

  @override
  Future<bool> turnOff() async {
    if (stores) off = true;
    return stores;
  }
}

class _Address extends RouterPrefs {
  _Address(this.address);

  final String address;

  @override
  Future<String> load() async => address;
}

final _popUp = find.byKey(const Key('quickstart_offer'));

Future<SessionController> _start(WidgetTester tester, QuickStartPrefs? prefs, {String address = ''}) async {
  final controller = SessionController(routerPrefs: _Address(address));
  addTearDown(controller.dispose);
  await tester.pumpWidget(PiaWgApp(controller: controller, quickStart: prefs));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a first start asks, in the agreed words, with HELP, CANCEL and OK', (tester) async {
    final controller = await _start(tester, _Prefs());
    expect(_popUp, findsOneWidget);
    expect(find.text('Open the quick start guide?'), findsOneWidget);
    expect(
      find.text(
        'It walks you through setting up your router and VPN in about ten minutes. It opens in your browser, '
        'so you can follow along while you use the app.',
      ),
      findsOneWidget,
    );
    expect(find.text("Don't ask again"), findsOneWidget);
    for (final label in ['HELP', 'CANCEL', 'OK']) {
      expect(
        find.descendant(of: _popUp, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(controller.modalDepth, 1);
  });

  testWidgets('no store, as every other test has it, asks nothing', (tester) async {
    await _start(tester, null);
    expect(_popUp, findsNothing);
  });

  testWidgets('a remembered router address asks nothing', (tester) async {
    await _start(tester, _Prefs(), address: '192.168.1.1');
    expect(_popUp, findsNothing);
  });

  testWidgets('turned off asks nothing', (tester) async {
    await _start(tester, _Prefs(off: true));
    expect(_popUp, findsNothing);
  });

  testWidgets('OK opens QUICKSTART in the browser, not inside the app, and asks again next time', (tester) async {
    final launched = _mockLauncher(tester);
    final prefs = _Prefs();
    final controller = await _start(tester, prefs);
    await _tap(tester, 'quickstart_ok');
    expect(_popUp, findsNothing);
    expect(launched.map((a) => a['url']), [kQuickStartUrl]);
    expect(kQuickStartUrl, 'https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/QUICKSTART.md');
    expect(launched.single['useSafariVC'], isFalse);
    expect(launched.single['useWebView'], isFalse);
    expect(prefs.off, isFalse);
    expect(controller.modalDepth, 0);
  });

  testWidgets('CANCEL opens nothing and asks again next time', (tester) async {
    final launched = _mockLauncher(tester);
    final prefs = _Prefs();
    await _start(tester, prefs);
    await _tap(tester, 'quickstart_cancel');
    expect(_popUp, findsNothing);
    expect(launched, isEmpty);
    expect(prefs.off, isFalse);
  });

  for (final button in ['quickstart_ok', 'quickstart_cancel']) {
    testWidgets('ticked, $button turns it off', (tester) async {
      _mockLauncher(tester);
      final prefs = _Prefs();
      await _start(tester, prefs);
      await _tap(tester, 'quickstart_dont_ask');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      await _tap(tester, button);
      expect(prefs.off, isTrue);
    });
  }

  testWidgets('ticked, the back button turns it off', (tester) async {
    final prefs = _Prefs();
    await _start(tester, prefs);
    await _tap(tester, 'quickstart_dont_ask');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_popUp, findsNothing);
    expect(prefs.off, isTrue);
  });

  testWidgets('ticked, a tap outside turns it off', (tester) async {
    final prefs = _Prefs();
    await _start(tester, prefs);
    await _tap(tester, 'quickstart_dont_ask');
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle();
    expect(_popUp, findsNothing);
    expect(prefs.off, isTrue);
  });

  testWidgets('unticked again, it is not turned off', (tester) async {
    final prefs = _Prefs();
    await _start(tester, prefs);
    await _tap(tester, 'quickstart_dont_ask');
    await _tap(tester, 'quickstart_dont_ask');
    await _tap(tester, 'quickstart_cancel');
    expect(prefs.off, isFalse);
  });

  testWidgets('HELP opens the README contents and leaves the pop-up open', (tester) async {
    final launched = _mockLauncher(tester);
    await _start(tester, _Prefs());
    await _tap(tester, 'dialog_help');
    expect(launched.map((a) => a['url']), ['$kReadmeUrl#$kHelpContents']);
    expect(_popUp, findsOneWidget);
  });

  testWidgets('a tick that cannot be stored is said in the app log', (tester) async {
    final controller = await _start(tester, _Prefs(stores: false));
    await _tap(tester, 'quickstart_dont_ask');
    await _tap(tester, 'quickstart_cancel');
    expect(controller.log.map((e) => e.message), contains(contains("Don't ask again")));
  });

  testWidgets('a guide that cannot be opened is said in the app log', (tester) async {
    _mockLauncher(tester, opens: false);
    final controller = await _start(tester, _Prefs());
    await _tap(tester, 'quickstart_ok');
    expect(controller.log.map((e) => e.message), contains(contains(kQuickStartUrl)));
  });

  test('the file is what turns it off, and it outlives the app', () async {
    final dir = Directory.systemTemp.createTempSync('quickstart_prefs_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    QuickStartPrefs prefs() => QuickStartPrefs(directory: () async => dir);
    expect(await prefs().turnedOff(), isFalse);
    expect(await prefs().turnOff(), isTrue);
    expect(File('${dir.path}/$kQuickStartPrefsFile').readAsStringSync(), isEmpty);
    expect(await prefs().turnedOff(), isTrue);
  });

  test('storage that fails reports it, and the pop-up is still offered', () async {
    final prefs = QuickStartPrefs(directory: () async => throw const FileSystemException('no storage'));
    expect(await prefs.turnedOff(), isFalse);
    expect(await prefs.turnOff(), isFalse);
  });

  test('the app itself passes a store, so the pop-up is on outside the tests', () {
    expect(File('lib/main.dart').readAsStringSync(), contains('PiaWgApp(quickStart: QuickStartPrefs())'));
  });
}
