// test/screens/main_menu_screen_test.dart - main menu + global chrome + drawer navigation.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/l10n/generated/app_localizations.dart';
import 'package:cfg_pia_wg/review_service.dart';
import '../unit/review_service_test.dart' show installUrlLauncherMock;
import 'package:cfg_pia_wg/screens/main_menu_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_drawer.dart';

// A controller whose 1 Hz countdown tick is pushed far into the future so the live countdown
// does not schedule frames during the test (otherwise pumpAndSettle would never settle).
SessionController _quietController() => SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

// Unmounts the app and disposes the injected controller (cancelling its pending tick timer).
Future<void> _teardown(WidgetTester tester, SessionController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
}

void main() {
  // ID-487: only what the app could not put right itself; absent otherwise.
  testWidgets('a damaged script the app could not replace is a red banner that opens ABOUT', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_script_problem')), findsNothing, reason: 'nothing wrong, nothing shown');

    c.routerScriptProblems = [
      'watchdog_wgc5.sh on the router is damaged (7940 bytes, and its last line is missing), so that watchdog is not running.'
    ];
    // The field alone does not redraw; the check that sets it notifies. A fresh tree stands in.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();
    final banner = find.byKey(const Key('menu_script_problem'));
    expect(banner, findsOneWidget);
    expect(find.descendant(of: banner, matching: find.textContaining('watchdog_wgc5.sh on the router is damaged')), findsOneWidget);
    expect(find.descendant(of: banner, matching: find.textContaining('Tap to open ABOUT and update it.')), findsOneWidget);
    expect(tester.getTopLeft(banner).dy, lessThan(tester.getTopLeft(find.byKey(const Key('menu_standalone'))).dy));

    await tester.tap(banner);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about_heading')), findsOneWidget, reason: 'ABOUT, where UPDATE puts it right');
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    c.clearRouterScriptProblems();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_script_problem')), findsNothing, reason: 'the banner follows the controller');

    // ID-1177: a missing stick says so, with the consequence in bold, and is not a button.
    c.routerStickMissing = true;
    c.setUnlocked(false);
    c.routerLockedScripts = const ['watchdog_wgc1.sh', 'guard.sh'];
    c.clearRouterScriptProblems();
    c.notifyListeners();
    await tester.pump();
    final stick = find.byKey(const Key('menu_stick_missing'));
    expect(find.descendant(of: stick, matching: find.byType(OutlinedButton)), findsNothing);
    final words = find.descendant(of: stick, matching: find.byType(Expanded));
    final text = tester.widget<RichText>(find.descendant(of: words, matching: find.byType(RichText)).first).text;
    var bold = '';
    text.visitChildren((span) {
      if (span is TextSpan && span.style?.fontWeight == FontWeight.w700) bold += span.text ?? '';
      return true;
    });
    expect(bold, "Watchdogs won't run after a restart and the fail closed guard will be inoperative.");
    expect(find.textContaining('or reinstall Download Master: see '), findsOneWidget);
    expect(find.textContaining('watchdog_wgc1.sh, guard.sh are not the current app version'), findsOneWidget);
    expect(find.textContaining('restore your purchase via'), findsOneWidget);
    // HELP opens the README's Download Master steps; SETTINGS in the other notice opens that screen.
    final calls = installUrlLauncherMock();
    await tester.tap(find.byKey(const Key('menu_stick_help')));
    await tester.pumpAndSettle();
    expect([for (final call in calls.where((call) => call.method == 'launch')) (call.arguments as Map)['url']],
        ['https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/README.md#help-download-master']);
    await tester.tap(find.byKey(const Key('menu_locked_settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings_heading')), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    // Unlocked: the scripts will be updated, so their banner goes. The stick's stays until a check finds it.
    c.setUnlocked(true);
    await tester.pump();
    expect(find.byKey(const Key('menu_locked_scripts')), findsNothing);
    expect(stick, findsOneWidget);
    await _teardown(tester, c);
  });

  // The locked notice's link is the screen's own name inside the sentence, so every translation has to use that name.
  test('every language names SETTINGS in the locked notice as the screen is named', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l = lookupAppLocalizations(locale);
      expect(l.scriptsOutOfDate(1, 'guard.sh'), contains(AppDestination.settings.titleIn(l)), reason: '$locale');
      expect(l.scriptsOutOfDate(2, 'guard.sh'), contains(AppDestination.settings.titleIn(l)), reason: '$locale');
      expect(l.dmStickDoHelp(l.buttonHelp), contains(l.buttonHelp), reason: '$locale');
    }
  });

  testWidgets('main menu shows all ten entries in drawer order, with no footnotes', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    expect(find.text('cfg-pia-wg'), findsOneWidget); // static header
    expect(find.byKey(const Key('app_hamburger')), findsOneWidget); // hamburger
    // Every destination, capitalised and in the drawer's order, then EXIT (2026-09-13).
    const labels = {
      'menu_standalone': 'STANDALONE',
      'menu_manage_router': 'MANAGE',
      'menu_watchdog': 'WATCHDOG',
      'menu_device_assignment': 'DEVICES',
      'menu_dns': 'DNS',
      'menu_router_log': 'ROUTER LOG',
      'menu_log': 'APP LOG',
      'menu_settings': 'SETTINGS',
      'menu_about': 'ABOUT',
      'menu_help': 'HELP',
      'menu_close_app': 'EXIT',
    };
    final tops = <double>[];
    for (final entry in labels.entries) {
      expect(find.descendant(of: find.byKey(Key(entry.key)), matching: find.text(entry.value)), findsOneWidget,
          reason: entry.key);
      tops.add(tester.getTopLeft(find.byKey(Key(entry.key))).dy);
    }
    expect(tops, orderedEquals(List.of(tops)..sort()), reason: 'in the order listed, EXIT last');
    // The superscript markers and both footnotes are gone.
    expect(find.textContaining('requires SSH connectivity'), findsNothing);
    expect(find.textContaining('stock firmware only'), findsNothing);
    expect(find.textContaining('¹'), findsNothing);
    expect(find.byKey(const Key('menu_help')), findsOneWidget);
    expect(find.textContaining('how to use this app'), findsNothing, reason: 'the text link became the HELP button (ID-739)');
    expect(find.textContaining('Select from the above'), findsNothing);
    expect(find.byKey(const Key('menu_review')), findsOneWidget);
    // The donation block went when the app gained a price. Asking for money twice, in two different
    // ways, on the same screen reads as pleading; the review ask is the only thing left down there.
    expect(find.text('Support development:'), findsNothing);
    expect(find.byKey(const Key('donate_paypal')), findsNothing);
    expect(find.byKey(const Key('donate_patreon')), findsNothing);

    await _teardown(tester, c);
  });

  testWidgets('the HELP button opens the README at its table of contents', (tester) async {
    final launched = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') launched.add((call.arguments as Map)['url'] as String);
      return true; // also answers canLaunch
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('menu_help')));
    await tester.tap(find.byKey(const Key('menu_help')));
    await tester.pumpAndSettle();

    expect(launched, ['https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main/README.md#contents']);
    expect(launched.single, kHelpUrl);

    await _teardown(tester, c);
  });

  // ID-739: HELP is a row like the others, between ABOUT and EXIT, the same distance from each as every row is from the next.
  testWidgets('HELP is a menu row between ABOUT and EXIT, spaced as the others are', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    final about = tester.getRect(find.byKey(const Key('menu_about'))), help = tester.getRect(find.byKey(const Key('menu_help')));
    final exit = tester.getRect(find.byKey(const Key('menu_close_app'))), standalone = tester.getRect(find.byKey(const Key('menu_standalone')));
    final manage = tester.getRect(find.byKey(const Key('menu_manage_router')));
    final normal = manage.top - standalone.bottom;
    expect(normal, moreOrLessEquals(10.368, epsilon: 0.1), reason: 'a row gap is 10% less than the 12 it was, then 4% less (ID-739)');
    expect(kHelpColour, const Color(0xFFFFC9A3), reason: 'peach, option D of the mock-up, chosen 2026-11-29');
    expect(help.top - about.bottom, moreOrLessEquals(normal, epsilon: 1), reason: 'ABOUT to HELP is a row gap');
    expect(exit.top - help.bottom, moreOrLessEquals(normal, epsilon: 1), reason: 'HELP to EXIT is a row gap, as the BACKLOG item says');
    expect(help.width, moreOrLessEquals(standalone.width, epsilon: 1));
    expect(find.descendant(of: find.byKey(const Key('menu_help')), matching: find.byIcon(Icons.help_outline)), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.byKey(const Key('menu_help')));
    expect(button.style!.foregroundColor!.resolve(<WidgetState>{}), kHelpColour, reason: 'its icon and label are one colour');
    expect(find.descendant(of: find.byKey(const Key('menu_help')), matching: find.text('HELP')), findsOneWidget);

    await _teardown(tester, c);
  });

  // Reported: after using the back button and the hamburger menu in turn, the drawer's "View app
  // log" entry stopped working - the app thought that screen was already current. Popping a page
  // that sat above an open MODAL reported the dialog as the previous route, which the observer
  // ignored, so currentDestination kept naming the page just left.
  testWidgets('the drawer still navigates after a page is popped from above a dialog', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    // A dialog over the main menu, then a page pushed on top of it from the drawer.
    final ctx = tester.element(find.byKey(const Key('menu_log')));
    showDialog<void>(context: ctx, builder: (_) => const AlertDialog(content: Text('a modal')));
    await tester.pumpAndSettle();
    expect(c.currentDestination, AppDestination.menu, reason: 'a dialog is not a destination');

    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer_log')));
    await tester.pumpAndSettle();
    expect(c.currentDestination, AppDestination.log);

    // Back: the log page pops and the dialog is on top again. The Android back key, not a back
    // button - these screens have no AppBar.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('a modal'), findsOneWidget);
    expect(c.currentDestination, AppDestination.menu, reason: 'the page below the dialog is the menu');

    // The drawer entry has to work again.
    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer_log')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_log_clear')), findsOneWidget);

    await _teardown(tester, c);
  });

  testWidgets('drawer HOME returns to the main menu', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    // Go to the log screen, then use the drawer HOME entry to come back.
    await tester.tap(find.byKey(const Key('menu_log')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_log_clear')), findsOneWidget);

    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer_menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_standalone')), findsOneWidget); // back on the menu

    await _teardown(tester, c);
  });

  // ID-156: on HOME, HOME had no fill, so nothing in the drawer looked current.
  testWidgets('on HOME the drawer marks HOME the way it marks every other screen', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();

    final home = tester.widget<ListTile>(find.byKey(const Key('drawer_menu')));
    expect(home.selected, isTrue);
    expect(home.selectedTileColor, kBorder);
    final log = tester.widget<ListTile>(find.byKey(Key('drawer_${AppDestination.log.routeName}')));
    expect(log.selected, isFalse);
    expect(log.selectedTileColor, kBorder, reason: 'one fill for the current screen, whichever it is');

    await _teardown(tester, c);
  });

  testWidgets('the Android back key prompts to confirm exit', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute(); // simulate the back button on the main menu
    await tester.pumpAndSettle();
    expect(find.text('Exit cfg-pia-wg?'), findsOneWidget);

    // Cancel keeps the app open.
    await tester.tap(find.widgetWithText(OutlinedButton, 'CANCEL'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_standalone')), findsOneWidget);

    await _teardown(tester, c);
  });

  testWidgets('tapping a menu button navigates, and HOME returns to a fresh main menu', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('menu_standalone')));
    await tester.pumpAndSettle();
    expect(find.text('GENERATE CONFIG'), findsOneWidget); // the standalone screen

    await tester.tap(find.byKey(const Key('screen_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_standalone')), findsOneWidget);

    await _teardown(tester, c);
  });

  testWidgets('hamburger drawer navigates between destinations', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawer_log')), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawer_log')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_log_clear')), findsOneWidget); // log screen

    await _teardown(tester, c);
  });

  testWidgets('the drawer About entry sits below the log entry and navigates', (tester) async {
    // Ten entries and a drawer that does not fit the default window: a phone scrolls it (ID-594 added DNS).
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawer_about')), findsOneWidget);
    // Ordering: ABOUT is the last destination, below APP LOG.
    final logY = tester.getCenter(find.byKey(const Key('drawer_log'))).dy;
    final aboutY = tester.getCenter(find.byKey(const Key('drawer_about'))).dy;
    expect(aboutY, greaterThan(logY));

    // No mock handler here, so the build-info channel raises MissingPluginException and the
    // screen must still render (this is the path every full-app test takes).
    await tester.tap(find.byKey(const Key('drawer_about')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Build runner ID:', findRichText: true), findsOneWidget);
    expect(find.textContaining('GNU GENERAL PUBLIC LICENSE'), findsOneWidget);

    await _teardown(tester, c);
  });

  // Reported in 407: the link did nothing when tapped, on debug and release alike. The tests that
  // shipped with it drove the TextSpan's recogniser directly, which bypasses hit-testing entirely -
  // so they would have passed against a link nobody could hit. These tap it for real.
  group('the Play Store review link', () {
    /// The URLs url_launcher was asked to open.
    List<String> launchedUrls(List<MethodCall> calls) =>
        [for (final call in calls.where((c) => c.method == 'launch')) (call.arguments as Map)['url'] as String];

    testWidgets('a real tap opens the store listing', (tester) async {
      final calls = installUrlLauncherMock();
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('menu_review')));
      await tester.tap(find.byKey(const Key('menu_review')));
      await tester.pumpAndSettle();

      // The listing itself, every time. Play's in-app card is quota-limited and reports success
      // whether or not it drew anything, so a link built on it could not tell a shown card from
      // nothing happening at all.
      expect(launchedUrls(calls), [kPlayStoreListingUrl]);

      await _teardown(tester, c);
    });

    // A 12px line is a small thing to hit. The whole row is the target, not just the glyphs.
    testWidgets('the whole row is tappable, not only the text', (tester) async {
      final calls = installUrlLauncherMock();
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      // Under nine buttons it starts below the fold on the test surface, so scroll to it first.
      await tester.ensureVisible(find.byKey(const Key('menu_review')));
      await tester.pumpAndSettle();
      final row = tester.getRect(find.byKey(const Key('menu_review')));
      expect(row.height, greaterThan(24), reason: 'a bare 12px line is not a comfortable target');
      // Well off to the side of the centred text, and still inside the row.
      await tester.tapAt(Offset(row.left + 8, row.center.dy));
      await tester.pumpAndSettle();

      expect(launchedUrls(calls), [kPlayStoreListingUrl]);

      await _teardown(tester, c);
    });

    // ID-739: the help line is the HELP button now, so the review line is the only one under the buttons.
    testWidgets('sits under the buttons', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      final exitBottom = tester.getBottomLeft(find.byKey(const Key('menu_close_app'))).dy;
      expect(tester.getRect(find.byKey(const Key('menu_review'))).top, greaterThan(exitBottom), reason: 'after the buttons');

      await _teardown(tester, c);
    });

    testWidgets('is an icon followed by the whole label, with no underline', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      final text = tester.widget<Text>(find.descendant(
        of: find.byKey(const Key('menu_review')),
        matching: find.byType(Text),
      ));
      final span = text.textSpan! as TextSpan;
      expect(span.children, hasLength(2));
      final icon = (span.children!.first as WidgetSpan).child as Icon;
      expect(icon.color, kLinkIconColour, reason: 'the khaki-gold the two footer icons share (ID-109)');
      final label = span.children!.last as TextSpan;
      expect(label.text, ' add a Play Store app review');
      expect(label.style?.decoration, isNot(TextDecoration.underline), reason: 'no underline (ID-110)');

      await _teardown(tester, c);
    });

    // On a host that cannot open Play the tap must still say something, or it looks like the bug
    // it replaced.
    testWidgets('a host that cannot open Play says so in the app log', (tester) async {
      installUrlLauncherMock(failWith: PlatformException(code: 'ACTIVITY_NOT_FOUND', message: 'no store here'));
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('menu_review')));
      await tester.tap(find.byKey(const Key('menu_review')));
      await tester.pumpAndSettle();

      expect(c.log.any((e) => e.message.contains('Could not open the Play Store listing')), isTrue);

      await _teardown(tester, c);
    });

    // ID-417: on iOS the line names the App Store, and a tap opens its listing (ID-427), never Play's web page.
    testWidgets('on iOS it names the App Store, and a tap opens the App Store listing', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      // Reset by a teardown too, so a failure here can't leave every later test running as iOS.
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = installUrlLauncherMock();
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      final text = tester.widget<Text>(find.descendant(of: find.byKey(const Key('menu_review')), matching: find.byType(Text)));
      expect(((text.textSpan! as TextSpan).children!.last as TextSpan).text, ' add an App Store app review');

      await tester.ensureVisible(find.byKey(const Key('menu_review')));
      await tester.tap(find.byKey(const Key('menu_review')));
      await tester.pump();

      expect(launchedUrls(calls), [kAppStoreListingUrl]);
      expect(find.byType(SnackBar), findsNothing);

      await _teardown(tester, c);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  // ID-031: the menu is a left-aligned list. Icon and label used to be centred together, so every row's icon
  // started somewhere different and the screen read as nine disjointed bundles.
  group('the menu as a list', () {
    ButtonStyle styleOf(WidgetTester tester, String key) => tester.widget<OutlinedButton>(find.byKey(Key(key))).style!;
    Finder iconIn(String key, IconData icon) => find.descendant(of: find.byKey(Key(key)), matching: find.byIcon(icon));
    final rowKeys = [for (final d in AppDrawer.destinations) 'menu_${d.routeName}', 'menu_close_app'];

    testWidgets('each destination is a row: its own icon, its label and a chevron', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      for (final d in AppDrawer.destinations) {
        final key = 'menu_${d.routeName}';
        expect(iconIn(key, destinationIcon(d)), findsOneWidget, reason: '$key has its icon');
        expect(iconIn(key, Icons.chevron_right), findsOneWidget, reason: '$key opens a screen');
        final style = styleOf(tester, key);
        expect(style.backgroundColor!.resolve(<WidgetState>{}), kBg, reason: 'the screen colour, so it reads as bordered');
        expect(style.side!.resolve(<WidgetState>{})!.color, kHighlight, reason: 'every outline stays teal (ID-112)');
        expect(style.foregroundColor!.resolve(<WidgetState>{}), destinationColour(d),
            reason: 'icon and label take the destination colour (ID-112)');
        // ID-128: the chevron means "this opens a screen", which is the same on every row.
        final chevron = tester.widget<Icon>(iconIn(key, Icons.chevron_right));
        expect(chevron.color, kHighlight, reason: '$key chevron stays teal');
      }

      await _teardown(tester, c);
    });

    testWidgets('EXIT is red, with the power icon and no chevron', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      expect(iconIn('menu_close_app', kExitIcon), findsOneWidget);
      expect(iconIn('menu_close_app', Icons.chevron_right), findsNothing, reason: 'it does not open a screen');
      expect(styleOf(tester, 'menu_close_app').side!.resolve(<WidgetState>{})!.color, kError);

      await _teardown(tester, c);
    });

    testWidgets('the icons form one column and the labels start in line', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      final iconLefts = <double>[];
      final labelLefts = <double>[];
      for (final key in rowKeys) {
        iconLefts.add(tester.getTopLeft(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Icon)).first).dx);
        labelLefts.add(tester.getTopLeft(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).first).dx);
      }
      for (final x in iconLefts) {
        expect(x, moreOrLessEquals(iconLefts.first, epsilon: 0.5), reason: 'one column of icons');
      }
      for (final x in labelLefts) {
        expect(x, moreOrLessEquals(labelLefts.first, epsilon: 0.5), reason: 'labels start in line, EXIT included');
      }

      await _teardown(tester, c);
    });

    test('every destination, HOME and EXIT has a different icon', () {
      final icons = {for (final d in AppDestination.values) destinationIcon(d), kExitIcon};
      expect(icons, hasLength(AppDestination.values.length + 1));
    });

    testWidgets('on a tablet the list stops at the cap and centres', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      final row = tester.getRect(find.byKey(const Key('menu_standalone')));
      expect(row.width, lessThanOrEqualTo(kMenuMaxWidth));
      expect(row.center.dx, moreOrLessEquals(640, epsilon: 1), reason: 'centred on the screen');

      await _teardown(tester, c);
    });

    testWidgets('on a phone the rows use the full width', (tester) async {
      // 412, a common Android phone width. At 360 the test font, which draws every glyph a full em wide, overflows
      // the header's "by Exponentially Digital" line - a test-font artefact that has nothing to do with the menu.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      // 20 of body padding each side.
      expect(tester.getRect(find.byKey(const Key('menu_standalone'))).width, moreOrLessEquals(372, epsilon: 1));

      await _teardown(tester, c);
    });

    // ID-739: the line is centred, and its gap from EXIT to the text is 10.8, where it had been 28 and 8: not cut again when the rows' were.
    testWidgets('the review line is centred, a row gap under EXIT', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      final review = tester.widget<Text>(find.descendant(of: find.byKey(const Key('menu_review')), matching: find.byType(Text)));
      expect(review.textAlign, TextAlign.center);
      final label = tester.getRect(find.descendant(of: find.byKey(const Key('menu_review')), matching: find.byType(Text)));
      final exit = tester.getRect(find.byKey(const Key('menu_close_app')));
      expect(label.center.dx, moreOrLessEquals(exit.center.dx, epsilon: 1), reason: 'centred on the menu');
      expect(label.top - exit.bottom, moreOrLessEquals(10.8, epsilon: 0.1), reason: 'the 10.8 it was set to, and no less than a row gap');

      await _teardown(tester, c);
    });

    testWidgets('HELP puts its icon in the menu icon column', (tester) async {
      final c = _quietController();
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();

      double iconCentre(Finder of) => tester.getRect(find.descendant(of: of, matching: find.byType(Icon)).first).center.dx;

      final rowIcon = iconCentre(find.byKey(const Key('menu_standalone')));
      expect(iconCentre(find.byKey(const Key('menu_help'))), moreOrLessEquals(rowIcon, epsilon: 1),
          reason: 'the HELP icon is a row icon');

      await _teardown(tester, c);
    });

    // ID-107: on a screen taller than the menu the spare height is shared rather than all falling
    // below the block, and the share is weighted - an evenly split block reads slightly low.
    group('optical centring', () {
      Finder spacers() => find.descendant(of: find.byType(MainMenuScreen), matching: find.byType(Spacer));

      testWidgets('a tall screen shares the spare height, more of it below', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 1600);
        addTearDown(tester.view.reset);
        final c = _quietController();
        await tester.pumpWidget(PiaWgApp(controller: c));
        await tester.pumpAndSettle();

        expect(spacers(), findsNWidgets(2));
        final above = tester.getRect(spacers().at(0)).height;
        final below = tester.getRect(spacers().at(1)).height;
        expect(above, greaterThan(0), reason: 'the block no longer starts at the top');
        expect(below, greaterThan(above), reason: 'the smaller share goes above');
        expect(above / below, moreOrLessEquals(10 / 12, epsilon: 0.02));

        await _teardown(tester, c);
      });

      testWidgets('a short screen is unchanged: there is no spare height to share', (tester) async {
        // 412 x 640: the menu fills the viewport, so the spacers have nothing to take and the
        // screen scrolls exactly as it did before ID-107.
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 640);
        addTearDown(tester.view.reset);
        final c = _quietController();
        await tester.pumpWidget(PiaWgApp(controller: c));
        await tester.pumpAndSettle();

        for (var i = 0; i < 2; i++) {
          expect(tester.getRect(spacers().at(i)).height, 0, reason: 'the spacers collapse and the screen scrolls');
        }

        await _teardown(tester, c);
      });
    });

    testWidgets('the drawer shows the same icon for each destination, plus HOME and EXIT', (tester) async {
      final c = _quietController();
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('app_hamburger')));
      await tester.pumpAndSettle();

      expect(iconIn('drawer_menu', destinationIcon(AppDestination.menu)), findsOneWidget);
      for (final d in AppDrawer.destinations) {
        expect(iconIn('drawer_${d.routeName}', destinationIcon(d)), findsOneWidget, reason: d.routeName);
      }
      expect(iconIn('drawer_close_app', kExitIcon), findsOneWidget);

      await _teardown(tester, c);
    });
  });
}
