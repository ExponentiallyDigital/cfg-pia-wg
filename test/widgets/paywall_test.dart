// test/widgets/paywall_test.dart - the paywall's agreed words, and that everything it does is logged.
//
// A declined card or a slow approval used to flash a message at the foot of the screen and vanish,
// and Restore said nothing when the account held no purchase. These pin that every outcome now
// reaches the app log, and that Restore answers in the same words as the settings screen.
import 'dart:io';

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/help_button.dart';
import 'package:cfg_pia_wg/widgets/paywall.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  late SessionController c;

  setUp(() => c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {}));
  tearDown(() {
    Paywall.offer = null;
    c.dispose();
  });

  PaywallOffer offer({Future<bool> Function()? purchase, Future<bool> Function()? restore}) => PaywallOffer(
        price: r'$9.99',
        purchase: purchase ?? () async => false,
        restore: restore ?? () async => false,
      );

  // A Scaffold ABOVE the navigator, as AppChrome provides in the app, so a snackbar raised on the paywall
  // page is on screen rather than behind it.
  Future<void> open(WidgetTester tester, PaywallOffer? o, {String? pitch}) async {
    pitch ??= Pitch.create;
    Paywall.offer = o;
    await tester.pumpWidget(SessionScope(
      controller: c,
      child: MaterialApp(
        builder: (context, child) => Scaffold(body: child),
        home: Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(onPressed: () => Paywall.show(ctx, c, pitch: pitch!), child: const Text('open')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // Scrolls first: the watchdog pitch is long enough to push the buttons below the fold on the
  // 800x600 test surface, where a bare tap misses and only prints a warning.
  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  LogEntry? entry(String text) {
    for (final e in c.log) {
      if (e.message.contains(text)) return e;
    }
    return null;
  }

  // The words of a line drawn in teal, in order.
  List<String> tealIn(WidgetTester tester, String line) {
    final span = tester.widget<Text>(find.text(line)).textSpan! as TextSpan;
    return [
      for (final part in span.children!.cast<TextSpan>())
        if (part.style?.color == kHighlight) part.text!,
    ];
  }

  group('wording', () {
    testWidgets('reads as agreed', (tester) async {
      await open(tester, offer());
      expect(find.text(r'UNLOCK FOR LIFE - $9.99'), findsOneWidget);
      expect(find.text('One lifetime payment. No subscription, ever.'), findsOneWidget);
      expect(find.textContaining('No computer, no scripts, no keys to copy.'), findsOneWidget);
      expect(find.text('Buy once for all your Android devices: phone, tablet and future ones!'), findsOneWidget);
      expect(find.text('Nothing is tracked. No advertising id and no ads, ever.'), findsOneWidget);
      expect(find.textContaining('with or without a router'), findsNothing);
      expect(find.textContaining('your configured VPNs are retained'), findsOneWidget);
      expect(find.text('Want everything for free?'), findsOneWidget);
      expect(find.textContaining('Build your own: the source code is on GitHub'), findsOneWidget);
    });

    // ID-1324: it was the last thing on the page, in grey, under NOT NOW.
    testWidgets('what buying gets is above the buy button, and what stays free is under it', (tester) async {
      await open(tester, offer());
      final buy = tester.getTopLeft(find.byKey(const Key('paywall_buy'))).dy;
      for (final above in ['In about ten minutes', 'A few taps on your phone or tablet', 'Buy once for all your']) {
        expect(tester.getBottomLeft(find.textContaining(above)).dy, lessThan(buy), reason: above);
      }
      for (final below in ['What stays free', 'Want everything for free?']) {
        expect(tester.getTopLeft(find.text(below)).dy, greaterThan(buy), reason: below);
      }
    });

    testWidgets('the key phrases are teal, and the paragraph between them has none', (tester) async {
      await open(tester, offer());
      expect(tealIn(tester, "In about ten minutes, for the price of a couple of cups of coffee, every device in your home can be on a VPN that rebuilds itself when PIA's key expires."),
          ['about ten minutes', 'a couple of cups of coffee', 'rebuilds itself']);
      expect(tealIn(tester, 'One lifetime payment. No subscription, ever.'), ['One lifetime payment']);
      expect(tealIn(tester, 'Works offline once bought, and keeps working.'), ['Works offline']);
      expect(tester.widget<Text>(find.textContaining('A few taps')).textSpan, isNull);
    });

    test('every language marks the same number of phrases, and no other purchase text has an asterisk', () {
      expect(AppLocalizations.supportedLocales, hasLength(12));
      for (final code in AppLocalizations.supportedLocales) {
        final l = lookupAppLocalizations(code);
        int marks(String s) => '*'.allMatches(s).length;
        expect(marks(l.paywallGet), 6, reason: '$code');
        for (final tick in [l.paywallLineOnce, l.paywallLineDevices('Android'), l.paywallLineOffline, l.paywallLineNoTracking]) {
          expect(marks(tick), 2, reason: '$code: $tick');
        }
        for (final plain in [l.paywallTaps, l.paywallFreeBody, l.paywallBuildTitle, l.paywallBuildBody, l.pitchCreate, l.pitchWatchdog]) {
          expect(marks(plain), 0, reason: '$code: $plain');
        }
      }
    });

    // App Review refuses an app that names another platform (guideline 2.3.10).
    testWidgets('an iPhone reads Apple devices, and never Android', (tester) async {
      await open(tester, offer());
      expect(find.textContaining('all your Apple devices'), findsOneWidget);
      expect(find.textContaining('Android'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the card has the title and colour of the screen it was opened from', (tester) async {
      for (final (pitch, title, colour) in [
        (Pitch.create, 'CREATE A VPN', kManageColour),
        (Pitch.enable, 'ENABLE A VPN', kManageColour),
        (Pitch.edit, 'EDIT A VPN', kManageColour),
        (Pitch.watchdog, 'WATCHDOG', kWatchdogColour),
        (Pitch.watchdogEnable, 'WATCHDOG', kWatchdogColour),
        (Pitch.redeploy, 'WATCHDOG', kWatchdogColour),
        (Pitch.assign, 'DEVICES', kAssignColour),
        (Pitch.dnsOptions, 'DNS SETTINGS', kDnsColour),
        (Pitch.maxVpns, 'MAX ACTIVE VPNS', kSettingsColour),
        (Pitch.widgetKey, 'HOME SCREEN WIDGET KEY', kSettingsColour),
        (Pitch.secureStartup, 'SECURE STARTUP', kSettingsColour),
      ]) {
        await open(tester, offer(), pitch: pitch);
        final card = find.byKey(const Key('paywall_pitch_card'));
        expect(find.descendant(of: card, matching: find.text(title)), findsOneWidget, reason: title);
        expect(find.descendant(of: card, matching: find.text(pitch)), findsOneWidget, reason: title);
        expect(((tester.widget<Container>(card).decoration! as BoxDecoration).border! as Border).top.color, colour, reason: title);
        await tapKey(tester, 'paywall_close');
      }
    });

    test('the manage pitches speak of a tunnel and a slot', () {
      expect(Pitch.enable, startsWith('Enabling brings a tunnel up'));
      expect(Pitch.edit, "Change this VPN's region or settings right here. No router web page needed.");
    });

    // With an expired key the devices have no internet, not an unprotected one (measured 2026-12-12, ID-844).
    test('the watchdog pitch says what happens without it, and not that anyone was unprotected', () {
      expect(Pitch.watchdog, endsWith('your VPN stops when the key expires, and stays down until you fix it yourself.'));
      expect(Pitch.watchdog, isNot(contains('protected')));
      expect(Pitch.watchdog, isNot(contains('every few minutes')));
    });
  });

  // ID-989: it opened README 5.9 SETTINGS, which says nothing about buying.
  testWidgets('HELP opens the section about buying the app', (tester) async {
    await open(tester, offer());
    expect(tester.widget<HelpButton>(find.byType(HelpButton)).anchor, 'help-unlock');
    final readme = File('README.md').readAsStringSync().replaceAll('\r\n', '\n');
    final section = readme.split('<a id="help-unlock"></a>')[1].split('<a id=')[0];
    expect(section.toLowerCase(), isNot(contains('donat')), reason: 'the stores refuse a purchase screen that leads to another way to pay');
    expect(section, contains('Restore'));
  });

  group('logging', () {
    testWidgets('opening names the control, and closing without buying is logged', (tester) async {
      await open(tester, offer(), pitch: Pitch.watchdog);
      expect(entry('Paywall shown for watchdog CREATE/EDIT.'), isNotNull);

      await tapKey(tester, 'paywall_close');
      expect(entry('Paywall closed. Still locked.'), isNotNull);
    });

    testWidgets('a completed purchase logs success, unlocks and leaves the paywall', (tester) async {
      await open(tester, offer(purchase: () async => true));
      c.setUnlocked(false);

      await tapKey(tester, 'paywall_buy');

      expect(entry('Purchase started.'), isNotNull);
      expect(entry('Purchase complete. Router features unlocked.')?.isSuccess, isTrue);
      expect(c.isUnlocked, isTrue);
      expect(find.byKey(const Key('paywall_buy')), findsNothing);
    });

    testWidgets('a cancelled purchase is logged and stays on the paywall', (tester) async {
      await open(tester, offer(purchase: () async => false));
      await tapKey(tester, 'paywall_buy');

      expect(entry('Purchase cancelled.'), isNotNull);
      expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
    });

    testWidgets('a declined payment is logged as an error, not only flashed on screen', (tester) async {
      await open(tester, offer(purchase: () async => throw Exception('card declined')));
      await tapKey(tester, 'paywall_buy');

      expect(find.text('Purchase failed: card declined'), findsOneWidget);
      expect(entry('Purchase failed: card declined')?.isError, isTrue);
    });

    testWidgets('a pending payment is a warning, not a failure', (tester) async {
      // The store's own error for a slow card.
      final pending = PlatformException(code: '${PurchasesErrorCode.paymentPendingError.index}', message: 'pending');
      await open(tester, offer(purchase: () async => throw pending));
      await tapKey(tester, 'paywall_buy');

      final e = entry('Payment is pending');
      expect(e, isNotNull);
      expect(e!.isWarning, isTrue);
      expect(e.isError, isFalse);
      expect(entry('Purchase failed'), isNull);
    });
  });

  group('restore', () {
    testWidgets('finding nothing says so on screen and in the log, in the settings wording', (tester) async {
      await open(tester, offer(restore: () async => false));
      await tapKey(tester, 'paywall_restore');

      expect(RestoreMessages.noneFound, 'No purchase found on this Google account.');
      expect(find.text(RestoreMessages.noneFound), findsOneWidget);
      expect(entry('Restore started.'), isNotNull);
      expect(entry(RestoreMessages.noneFound), isNotNull);
      expect(find.byKey(const Key('paywall_buy')), findsOneWidget, reason: 'still on the paywall');
    });

    testWidgets('a store that cannot be reached is an error in the log', (tester) async {
      await open(tester, offer(restore: () async => throw Exception('offline')));
      await tapKey(tester, 'paywall_restore');

      expect(find.text('Could not reach the store: offline'), findsOneWidget);
      expect(entry('Could not reach the store: offline')?.isError, isTrue);
    });
  });
}
