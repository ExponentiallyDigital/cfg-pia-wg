// Links that open the app on a screen (ID-882): each of the fourteen addresses, one that started the app, one that arrives
// while it runs, and everything that is not a link of the app's. And what the platforms and the website are told.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/app_links.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/screens/about_screen.dart';
import 'package:cfg_pia_wg/screens/dns_screen.dart';
import 'package:cfg_pia_wg/screens/main_menu_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _base = 'https://www.exponentiallydigital.com/app/';

/// Storage that answers only when the test says so, as a phone's does some frames after the app starts.
class _SlowRouterPrefs extends RouterPrefs {
  final saved = Completer<String>();

  @override
  Future<String> load() => saved.future;
}

void main() {
  group('the address', () {
    for (final entry in kAppLinks.entries) {
      test('/app/${entry.key} opens ${entry.value.destination.name} ${entry.value.page?.name ?? ''}', () {
        for (final address in ['$_base${entry.key}', '/app/${entry.key}', '$_base${entry.key}?from=mail', if (entry.key.isNotEmpty) '$_base${entry.key}/']) {
          expect(parseAppLink(address), entry.value, reason: address);
        }
      });
    }

    test('there are fourteen, one for every screen', () {
      expect(kAppLinks, hasLength(14));
      expect({for (final l in kAppLinks.values) l.destination}, AppDestination.values.toSet());
      expect({for (final l in kAppLinks.values) if (l.page != null) l.page}, DnsPage.values.toSet());
    });

    test('anything else opens nothing', () {
      for (final address in [
        '',
        '/',
        '/application',
        '${_base}delete',
        '${_base}watchdog/delete',
        'http://www.exponentiallydigital.com/app/watchdog',
        'https://example.com/app/watchdog',
        'https://www.exponentiallydigital.com.example.com/app/watchdog',
        'cfgpiawg://app/watchdog',
        'https://www.exponentiallydigital.com/blog/app/watchdog',
        '::not an address::',
      ]) {
        expect(parseAppLink(address), isNull, reason: address);
      }
    });
  });

  group('in the app', () {
    Future<SessionController> pumpApp(WidgetTester tester) async {
      final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
      addTearDown(c.dispose);
      await tester.pumpWidget(PiaWgApp(controller: c));
      await tester.pumpAndSettle();
      return c;
    }

    /// The platform handing an address to the running app, as Android and iOS do.
    Future<void> send(WidgetTester tester, String address) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/navigation',
          const JSONMethodCodec().encodeMethodCall(MethodCall('pushRouteInformation', {'location': address, 'state': null})),
          (_) {});
      await tester.pumpAndSettle();
    }

    testWidgets('a link that started the app opens its screen over the main menu', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = '${_base}about';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await pumpApp(tester);
      expect(find.byType(AboutScreen), findsOneWidget);
      expect(c.currentDestination, AppDestination.about);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.byType(MainMenuScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // ID-1284: the screen fills its address in once, so opened before the saved address was read it kept the factory one.
    for (final (arrives, screen) in [
      ('started the app', 'watchdog'),
      ('started the app', 'manage'),
      ('started the app', 'devices'),
      ('arrives as the app starts', 'devices'),
    ]) {
      testWidgets('a link to $screen that $arrives waits for the saved router address', (tester) async {
        final prefs = _SlowRouterPrefs();
        final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {}, routerPrefs: prefs);
        addTearDown(c.dispose);
        final starts = arrives == 'started the app';
        if (starts) tester.platformDispatcher.defaultRouteNameTestValue = '$_base$screen';
        addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
        await tester.pumpWidget(PiaWgApp(controller: c));
        if (!starts) await send(tester, '$_base$screen');
        await tester.pumpAndSettle();
        prefs.saved.complete('192.168.77.1:2222');
        await tester.pumpAndSettle();
        expect(c.currentDestination, kAppLinks[screen]!.destination);
        expect(find.text('192.168.77.1:2222'), findsOneWidget);
        expect(find.text(kDefaultRouterIp), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a link that arrives while the app runs opens its screen, and once only', (tester) async {
      final c = await pumpApp(tester);
      await send(tester, '${_base}about');
      await send(tester, '${_base}about');
      expect(c.currentDestination, AppDestination.about);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.byType(MainMenuScreen), findsOneWidget, reason: 'the second did not push another');
    });

    testWidgets('a link to a DNS screen asks for the router login, as its row does', (tester) async {
      final c = await pumpApp(tester);
      await send(tester, '${_base}dns-status');
      expect(find.byType(DnsScreen, skipOffstage: false), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(c.currentDestination, AppDestination.dns);
    });

    testWidgets('an address that is not the app\'s is dropped', (tester) async {
      final c = await pumpApp(tester);
      await send(tester, 'https://example.com/app/about');
      await send(tester, '/nowhere');
      expect(c.currentDestination, AppDestination.menu);
      expect(tester.takeException(), isNull);
    });
  });

  group('what the platforms and the website are told', () {
    test('Android claims the host and the path, and checks it', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('<intent-filter android:autoVerify="true">'));
      expect(manifest, contains('android:host="$kAppLinkHost" android:pathPrefix="$kAppLinkPath"'));
    });

    test('iOS claims the host', () {
      expect(File('ios/Runner/Runner.entitlements').readAsStringSync(), contains('<string>applinks:$kAppLinkHost</string>'));
    });

    test('the website\'s two files name this app and path', () {
      final apple = jsonDecode(File('app-store/apple-app-site-association').readAsStringSync()) as Map<String, dynamic>;
      expect(jsonEncode(apple['applinks']), allOf(contains('com.exponentiallydigital.cfgpiawg'), contains('/app/*')));
      final android = File('play-store/assetlinks.json').readAsStringSync();
      expect(android, contains('com.exponentiallydigital.pia_wireguard_cfga'));
      expect(File('android/app/build.gradle.kts').readAsStringSync(), contains('com.exponentiallydigital.pia_wireguard_cfga'));
    });
  });
}
