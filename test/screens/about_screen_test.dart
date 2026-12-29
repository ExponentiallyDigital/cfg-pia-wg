// test/screens/about_screen_test.dart - About screen content + build-info channel fallback.
//
// The metadata rows are Text.rich, so every assertion on them needs findRichText: true --
// find.text() only inspects Text.data, which is null for a spanned Text.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/build_info_service.dart';
import 'package:cfg_pia_wg/clipboard_service.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/screens/about_screen.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/router_script_integrity.dart' show kScriptHealthCommand;
import 'package:cfg_pia_wg/router_watchdog.dart' show kDeployedScriptHeaderCommand;
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/l10n.dart';

import '../watchdog_test_utils.dart';


// Deliberately unmistakable values so a passing assertion cannot be a coincidence.
const _hostReply = <String, String>{
  'versionName': '9.9.9',
  'buildNumber': '999',
  'installer': 'Google Play',
  'buildTimestamp': '2026-07-29 03:34:57 UTC',
  'buildType': 'release',
  'commitHash': 'abc1234',
  'commitDate': '2026-07-29T04:23:09+10:00',
  'gitBranch': 'v9.9.9',
  'runnerId': '1234567890',
  'cpuAbi': 'arm64-v8a',
  'osVersion': 'Android 15 (API 35)',
  'compileSdk': '36',
  'kotlinVersion': '2.3.20',
};

/// In-memory stand-in for [RouterPrefs].
///
/// Installs [handler] as the native side of [buildInfoChannel] for the current test.
void _mockChannel(WidgetTester tester, Future<Object?>? Function(MethodCall)? handler) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(buildInfoChannel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(buildInfoChannel, null));
}

// The controller COPY BUILD INFO writes through. Its 1 Hz countdown tick is pushed far out so
// pumpAndSettle still settles.
SessionController _quietController() => SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

Future<void> _pumpAbout(WidgetTester tester, {SessionController? controller}) async {
  // Scaffold mirrors production, where AppChrome supplies one above the Navigator; the COPY
  // confirmation snackbar needs it. SessionScope likewise - COPY BUILD INFO goes through the
  // controller so it can stand down a countdown a config copy left running.
  // A controller passed in belongs to the test, which disposes it inside the test body - the
  // binding checks for pending timers before tearDowns run, and an armed countdown has one.
  final c = controller ?? _quietController();
  if (controller == null) addTearDown(c.dispose);
  await tester.pumpWidget(
    MaterialApp(home: SessionScope(controller: c, child: const Scaffold(body: AboutScreen()))),
  );
  await tester.pumpAndSettle();
}

void main() {
  // Reported: "accessibility" appeared 16 times in the licences list. LicenseRegistry yields one
  // entry per licence TEXT, each naming every package it covers, so rendering entries directly
  // repeats a package once per distinct text.
  group('groupLicensesByPackage', () {
    LicenseEntry entry(List<String> packages, String text) => LicenseEntryWithLineBreaks(packages, text);
    // Notices are kept as paragraphs so indent survives; flatten them for readable assertions.
    List<String> texts(List<List<LicenseParagraph>> notices) => notices.map((n) => n.map((p) => p.text).join(' ')).toList();

    test('lists a package once however many entries name it', () {
      final grouped = groupLicensesByPackage([
        entry(['accessibility'], 'Copyright 2009 Chromium'),
        entry(['accessibility'], 'Copyright 2010 Chromium'),
        entry(['accessibility', 'angle', 'dart'], 'Copyright 2011 Chromium'),
        entry(['accessibility', 'skia'], 'Copyright 2013 Chromium'),
      ]);

      expect(grouped.map((g) => g.$1), ['accessibility', 'angle', 'dart', 'skia']);
      expect(grouped.where((g) => g.$1 == 'accessibility'), hasLength(1));
    });

    test('keeps every distinct licence text for a package', () {
      final grouped = groupLicensesByPackage([
        entry(['accessibility'], 'Copyright 2009 Chromium'),
        entry(['accessibility'], 'Copyright 2010 Chromium'),
      ]);

      // Different years are different notices; both must survive.
      expect(texts(grouped.single.$2), ['Copyright 2009 Chromium', 'Copyright 2010 Chromium']);
    });

    test('collapses byte-identical texts', () {
      final grouped = groupLicensesByPackage([
        entry(['skia'], 'Same text'),
        entry(['skia', 'angle'], 'Same text'),
      ]);

      expect(texts(grouped.firstWhere((g) => g.$1 == 'skia').$2), ['Same text']);
      expect(texts(grouped.firstWhere((g) => g.$1 == 'angle').$2), ['Same text']);
    });

    test('sorts packages case-insensitively', () {
      final grouped = groupLicensesByPackage([
        entry(['Zebra'], 'x'),
        entry(['apple'], 'y'),
        entry(['Banana'], 'z'),
      ]);
      expect(grouped.map((g) => g.$1), ['apple', 'Banana', 'Zebra']);
    });

    test('keeps paragraph indent, including the centred-header marker', () {
      // Flutter's parser marks a paragraph indented by more than 10 columns as a centred header,
      // and others as indent = columns ~/ 3. Both have to reach the renderer or every licence
      // reads as one flat block.
      final grouped = groupLicensesByPackage([
        entry(['expat'], '            centred header\n\nplain paragraph\n\n      indented'),
      ]);
      final paragraphs = grouped.single.$2.single;
      expect(paragraphs.map((p) => p.indent), [LicenseParagraph.centeredIndent, 0, 2]);
    });

    test('an empty registry yields nothing', () {
      expect(groupLicensesByPackage([]), isEmpty);
    });
  });
  // Andrew's condition for Spanish is no English left on screen; the bug report stays English for its reader (ID-444).
  test('in Spanish the bug report is still written in English', () {
    currentL10n = lookupAppLocalizations(const Locale('es'));
    addTearDown(() => currentL10n = englishL10n);
    final body = Uri.parse(bugReportUrl(null, licence: 'homegrown')).queryParameters['body']!;
    expect(body, contains('License status: homegrown'));
    expect(currentL10n.localeName, 'es', reason: 'the app is left in its own language');
    expect(routerFirmwareStatus(type: 'stock', version: '3.0.0.4'), 'de fábrica 3.0.0.4');
    final report = Uri.parse(bugReportUrl(null, firmwareType: 'stock')).queryParameters['body']!;
    expect(report, contains('Router firmware: stock'));
    expect((currentL10n.aboutLicensed, currentL10n.aboutUnknownValue), ('con licencia', 'desconocido'));
  });

  test('licence status reads homegrown without a store key, otherwise licensed or unlicenced', () {
    expect(licenceStatus(purchasingAvailable: false, unlocked: true), 'homegrown');
    expect(licenceStatus(purchasingAvailable: true, unlocked: true), 'licensed');
    expect(licenceStatus(purchasingAvailable: true, unlocked: false), 'unlicenced');
  });

  test('router firmware status: type and version, the type alone, or not detected', () {
    resetRouterFirmware();
    expect(routerFirmwareStatus(type: 'stock', version: '3.0.0.4.388_25127'), 'stock 3.0.0.4.388_25127');
    expect(routerFirmwareStatus(), 'not detected this session');
    setRouterFirmware(RouterFirmware.merlin);
    addTearDown(resetRouterFirmware);
    expect(routerFirmwareStatus(), 'Merlin', reason: 'the session knows the type even before the router is read');
  });

  group('prefilled bug report', () {
    Map<String, String> params(BuildInfo? info) => Uri.parse(bugReportUrl(info)).queryParameters;

    test('targets the new-issue form on the repository', () {
      final uri = Uri.parse(bugReportUrl(null));
      expect(uri.origin + uri.path, 'https://github.com/ExponentiallyDigital/cfg-pia-wg/issues/new');
      expect(params(null)['title'], startsWith('[BUG] '));
    });

    // GitHub applies a template OR a body parameter, never both, so the body has to reproduce the
    // template's sections. This fails if bug_report.md grows or renames one.
    test('carries every section heading from bug_report.md', () {
      final template = File('.github/ISSUE_TEMPLATE/bug_report.md').readAsStringSync().replaceAll('\r\n', '\n');
      final headings = RegExp(r'^\*\*.+\*\*$', multiLine: true).allMatches(template).map((m) => m.group(0)!).toList();

      expect(headings, isNotEmpty, reason: 'template should have **bold** section headings');
      final body = params(null)['body']!;
      for (final h in headings) {
        expect(body, contains(h), reason: h);
      }
    });

    test('embeds exactly what COPY BUILD INFO produces', () {
      const info = BuildInfo(
        versionName: '9.9.9',
        buildNumber: '999',
        installer: 'Google Play',
        buildTimestamp: '2026-07-29 03:34:57 UTC',
        buildType: 'release',
        commitHash: 'abc1234',
        commitDate: '2026-07-29T04:23:09+10:00',
        gitBranch: 'v9.9.9',
        runnerId: '1234567890',
        cpuAbi: 'arm64-v8a',
        osVersion: 'Android 15 (API 35)',
        compileSdk: '36',
        kotlinVersion: '2.3.20',
      );
      final body = params(info)['body']!;
      expect(body, contains('cfg-pia-wg: v9.9.9 build 999'));
      expect(body, contains('Commit hash: abc1234'));
      expect(body, contains('Kotlin: 2.3.20'));
      // Fenced so GitHub renders it verbatim rather than collapsing the lines.
      expect(body, contains('```text'));
    });

    test('reports the detected router firmware, or says it is unknown', () {
      resetRouterFirmware();
      expect(params(null)['body'], contains('Router firmware: not detected this session'));

      setRouterFirmware(RouterFirmware.stock);
      addTearDown(resetRouterFirmware);
      expect(params(null)['body'], contains('Router firmware: stock'));
    });

    // A local holding the firmware TYPE was called `firmware`, and shadowed the version passed in.
    test('carries the firmware type AND the version read from the router', () {
      resetRouterFirmware();
      final body = Uri.parse(bugReportUrl(null, firmware: '3.0.0.4.388_25127', firmwareType: 'stock'))
          .queryParameters['body']!;
      expect('Router firmware: stock 3.0.0.4.388_25127'.allMatches(body), hasLength(1));
      // ID-053: once. The version was repeated as a "Router firmware version" bullet under the block.
      expect(body, isNot(contains('Router firmware version')));
      expect('3.0.0.4.388_25127'.allMatches(body), hasLength(1));
    });

    test('carries the licence status', () {
      final body = Uri.parse(bugReportUrl(null, licence: 'homegrown')).queryParameters['body']!;
      expect(body, contains('License status: homegrown'));
    });

    test('stays well inside a usable URL length', () {
      expect(bugReportUrl(BuildInfo.unknown()).length, lessThan(2000));
    });
  });
  testWidgets('renders the build metadata supplied by the platform channel', (tester) async {
    _mockChannel(tester, (call) async {
      expect(call.method, kGetBuildInfoMethod);
      return _hostReply;
    });

    await _pumpAbout(tester);

    expect(find.textContaining('cfg-pia-wg: v9.9.9 build 999', findRichText: true), findsOneWidget);
    expect(find.textContaining('Built by: Google Play at 2026-07-29 03:34:57 UTC', findRichText: true), findsOneWidget);
    // A test build has no store key, so it is a homegrown copy.
    expect(find.textContaining('License status: homegrown', findRichText: true), findsOneWidget);
    expect(find.textContaining('Build type: release', findRichText: true), findsOneWidget);
    expect(find.textContaining('Commit hash: abc1234', findRichText: true), findsOneWidget);
    expect(find.textContaining('Git branch/tag: v9.9.9', findRichText: true), findsOneWidget);
    expect(find.textContaining('Build runner ID: 1234567890', findRichText: true), findsOneWidget);
    expect(find.textContaining('CPU Architecture (ABI): arm64-v8a', findRichText: true), findsOneWidget);
    // ID-395: the phone's Android version, which is what the row always showed; it was labelled the target.
    expect(find.textContaining('Android version: Android 15 (API 35)', findRichText: true), findsOneWidget);
    expect(find.textContaining('Target Android version', findRichText: true), findsNothing);
    expect(find.textContaining('Compile SDK: 36', findRichText: true), findsOneWidget);
    expect(find.textContaining('Kotlin: 2.3.20', findRichText: true), findsOneWidget);
  });

  // ID-395. What ios/Runner/AppDelegate.swift answers, in the shape it answers it.
  testWidgets('on iOS the rows name iOS things, read from the same channel', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    // Reset by a teardown too, so a failure here can't leave every later test running as iOS.
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    _mockChannel(tester, (call) async => const <String, String>{
          'versionName': '0.8.134',
          'buildNumber': '504',
          'installer': 'TestFlight',
          'buildTimestamp': '2026-10-19 01:02:03 UTC',
          'buildType': 'release',
          'commitHash': 'def5678',
          'commitDate': '2026-10-19T12:00:00+11:00',
          'gitBranch': 'v0.8.134',
          'runnerId': '9876543210',
          'cpuAbi': 'arm64',
          'osVersion': 'iOS 27.0',
          'compileSdk': 'iOS 26.0 SDK, minimum iOS 15.0',
          'xcodeVersion': '26.1 (17B55)',
        });

    await _pumpAbout(tester);

    for (final line in const [
      'cfg-pia-wg: v0.8.134 build 504',
      'Built by: TestFlight at 2026-10-19 01:02:03 UTC',
      'Commit hash: def5678',
      'Git branch/tag: v0.8.134',
      'Build runner ID: 9876543210',
      'CPU Architecture: arm64',
      'iOS version: iOS 27.0',
      'iOS SDK: iOS 26.0 SDK, minimum iOS 15.0',
      'Xcode: 26.1 (17B55)',
    ]) {
      expect(find.textContaining(line, findRichText: true), findsOneWidget, reason: line);
    }
    for (final android in const ['(ABI)', 'Android version', 'Compile SDK', 'Kotlin']) {
      expect(find.textContaining(android, findRichText: true), findsNothing, reason: android);
    }

    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  // Under `flutter test` there is no native side at all, so this is the path CI actually takes.
  testWidgets('falls back to unknown when the channel is unavailable', (tester) async {
    _mockChannel(tester, (call) async => throw MissingPluginException('no host'));

    await _pumpAbout(tester);

    expect(find.textContaining('cfg-pia-wg: v$kUnknownBuildValue build $kUnknownBuildValue', findRichText: true), findsOneWidget);
    expect(find.textContaining('Commit hash: $kUnknownBuildValue', findRichText: true), findsOneWidget);
    expect(find.textContaining('Kotlin: $kUnknownBuildValue', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('falls back to unknown when the host raises a PlatformException', (tester) async {
    _mockChannel(tester, (call) async => throw PlatformException(code: 'ERR'));

    await _pumpAbout(tester);

    expect(find.textContaining('Build type: $kUnknownBuildValue', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // A partial reply must degrade one row at a time rather than throwing.
  testWidgets('fills in unknown for keys the host omits', (tester) async {
    _mockChannel(tester, (call) async => <String, String>{'versionName': '1.2.3', 'buildNumber': '7'});

    await _pumpAbout(tester);

    expect(find.textContaining('cfg-pia-wg: v1.2.3 build 7', findRichText: true), findsOneWidget);
    expect(find.textContaining('Commit hash: $kUnknownBuildValue', findRichText: true), findsOneWidget);
  });

  testWidgets('lists every project link', (tester) async {
    _mockChannel(tester, (call) async => _hostReply);

    await _pumpAbout(tester);

    // The label IS the link since 422; the URL is not shown. A raw GitHub blob URL is 70-odd
    // characters that wrap across two lines on a phone and tell the reader nothing.
    const expected = ['ReadMe', 'Change log', 'Security policy', 'Privacy policy'];
    for (final line in expected) {
      expect(find.textContaining(line, findRichText: true), findsOneWidget, reason: line);
    }

    // Order matters: the repository link sits below Privacy policy.
    final labels = RegExp(r'^(ReadMe|Change log|Security policy|Privacy policy)$');
    final rendered = tester
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
        .where(labels.hasMatch)
        .toList();
    expect(rendered, expected);
  });

  // The app updates from the store while the deployed script only changes on a deploy, so "which
  // script is actually on my router" is a question this screen exists to answer.
  group('deployed watchdog script version', () {
    testWidgets('offers a login when the session has no connection', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      // Two rows offer it now, the script version and the watchdog history. Either fetches both,
      // because one round trip answers both questions.
      expect(find.textContaining(kScriptLoginPrompt, findRichText: true), findsNWidgets(2));
    });

    testWidgets('reads it without prompting when the session already has one', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      final ssh = RecordingSSHClient(
        responder: (_) => '/jffs/cfg-pia-wg/watchdog_wgc1.sh:# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.49 build 419; *do* *not* edit.',
      );
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);

      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh)),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('v0.8.49 build 419', findRichText: true), findsOneWidget);
      expect(find.textContaining(kScriptLoginPrompt, findRichText: true), findsNothing);
      // One command for the versions and one for the scripts' health (ID-486), not a probe per slot:
      // each reads every deployed script at once.
      expect(ssh.commands.where((x) => x.contains('watchdog_wgc')).length, 2);
    });

    // The app updates from the store and the script only on a deploy, so they drift apart silently.
    testWidgets('an older deployed script is amber and offers a redeploy; a current one offers nothing', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      appVersionLabel = 'v0.8.76 build 446';
      addTearDown(() => appVersionLabel = '');

      Future<void> pumpWith(String deployed) async {
        final ssh = RecordingSSHClient(
          responder: (_) => '/jffs/cfg-pia-wg/watchdog_wgc1.sh:# watchdog_wgc1.sh - auto-generated by cfg-pia-wg $deployed; *do* *not* edit.',
        );
        final c = _quietController()
          ..routerIp = '192.168.1.1'
          ..sshUsername = 'admin'
          ..sshPassword = 'pw'
          ..routerConnected = true;
        addTearDown(c.dispose);
        await tester.pumpWidget(MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ));
        await tester.pumpAndSettle();
      }

      TextSpan? spanFor(String text) {
        TextSpan? found;
        for (final t in tester.widgetList<Text>(find.byType(Text))) {
          t.textSpan?.visitChildren((span) {
            if (span is TextSpan && span.text == text) found = span;
            return found == null;
          });
        }
        return found;
      }

      await pumpWith('v0.8.49 build 419');
      expect(spanFor('v0.8.49 build 419')?.style?.color, kWarn);
      expect(find.byKey(const Key('about_redeploy_scripts')), findsOneWidget);

      // ID-085: it says what it does, wears the amber of the row it fixes, and sits with the other
      // actions - centred, on its own line above them - rather than wedged into the build details.
      expect(find.text('UPDATE WATCHDOG VERSION'), findsOneWidget);
      final update = tester.widget<OutlinedButton>(find.byKey(const Key('about_redeploy_scripts')));
      expect(update.style!.side!.resolve(<WidgetState>{})!.color, kWarn);
      final updateRect = tester.getRect(find.byKey(const Key('about_redeploy_scripts')));
      final copyRect = tester.getRect(find.byKey(const Key('about_copy_build_info')));
      expect(updateRect.bottom, lessThanOrEqualTo(copyRect.top), reason: 'above the other two');
      final screen = tester.getRect(find.byType(AboutScreen));
      expect(updateRect.center.dx, moreOrLessEquals(screen.center.dx, epsilon: 1), reason: 'centred');

      await tester.pumpWidget(const SizedBox());
      await pumpWith('v0.8.76 build 446');
      expect(spanFor('v0.8.76 build 446')?.style?.color, isNot(kWarn));
      expect(find.byKey(const Key('about_redeploy_scripts')), findsNothing);
    });

    // 2026-10-01: two watchdogs running, wgc1's header without a version, and ABOUT said "not
    // deployed". Now each slot is shown, and a mix is offered the update.
    testWidgets('two slots on different versions show each, and are offered the update', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      appVersionLabel = 'v0.8.118 build 488';
      addTearDown(() => appVersionLabel = '');
      final ssh = RecordingSSHClient(
        responder: (_) => '/jffs/cfg-pia-wg/watchdog_wgc1.sh:# watchdog_wgc1.sh - auto-generated by cfg-pia-wg ; *do* *not* edit.\n'
            '/jffs/cfg-pia-wg/watchdog_wgc5.sh:# watchdog_wgc5.sh - auto-generated by cfg-pia-wg v0.8.105 build 475; *do* *not* edit.',
      );
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);

      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh)),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('wgc1: version not recorded, wgc5: v0.8.105 build 475', findRichText: true), findsOneWidget);
      expect(find.textContaining('not deployed', findRichText: true), findsNothing);
      expect(find.textContaining('UPDATE WATCHDOG VERSION', findRichText: true), findsWidgets);
    });

    // ID-157: a Play build installed over a newer sideloaded one leaves the router's script AHEAD of
    // the app. Then the app is the one behind: its version goes red, the script's stays amber.
    testWidgets('a script newer than the app turns the app version red and keeps the update offer', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      appVersionLabel = 'v0.8.87 build 457';
      addTearDown(() => appVersionLabel = '');
      final ssh = RecordingSSHClient(
        responder: (_) => '/jffs/cfg-pia-wg/watchdog_wgc1.sh:# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.88 build 458; *do* *not* edit.',
      );
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh)),
        ),
      ));
      await tester.pumpAndSettle();

      final colours = <String, Color?>{};
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        t.textSpan?.visitChildren((span) {
          if (span is TextSpan && span.text != null) colours[span.text!] = span.style?.color;
          return true;
        });
      }
      expect(colours['v0.8.88 build 458'], kWarn);
      expect(colours.entries.where((e) => e.value == kError && e.key.startsWith('v')), hasLength(1),
          reason: "the app's own version, in the first line");
      expect(find.byKey(const Key('about_redeploy_scripts')), findsOneWidget);
    });

    test('buildNumberOf reads the build out of a version label', () {
      expect(buildNumberOf('v0.8.88 build 458'), 458);
      expect(buildNumberOf('not deployed'), isNull);
    });

    // The issue body goes to whoever reads the report, not to the user standing in front of the
    // app - "login to router to retrieve" is an instruction, and tells a reader nothing.
    test('the GitHub issue body says UNKNOWN rather than the login prompt', () {
      expect(bugReportUrl(null, scriptStatus: kScriptLoginPrompt), contains('UNKNOWN'));
      expect(bugReportUrl(null, scriptStatus: kScriptLoginPrompt), isNot(contains('login+to+router')));
      // Query encoding turns spaces into '+', so decode before looking for the version.
      expect(Uri.decodeFull(bugReportUrl(null, scriptStatus: 'v0.8.53 build 423')).replaceAll('+', ' '),
          contains('v0.8.53 build 423'));
    });

    // The same three counters the alert emails carry, shortened for the width here: the email says
    // "recorded 4 successful and 1 failed reconfigurations", this says the same in fewer words.
    testWidgets('shows the watchdog history when the router has counters', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('cfg_pia_wg_sdate')) {
          return '# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.57 build 427; *do* *not* edit.'
              '\n@@CFGPIAWGABOUT@@\n2026-09-01@@4@@1';
        }
        return '';
      });
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);

      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh)),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Since 2026-09-01: 4 successful & 1 unsuccessful reconfigures', findRichText: true),
          findsOneWidget);
      // One round trip for both rows.
      expect(ssh.commands.where((x) => x.contains('cfg_pia_wg_sdate')).length, 1);
    });

    // An untouched router has no counters, and an empty row where a fact would be is worse than no
    // row at all.
    testWidgets('shows no history row at all when the router has never recorded any', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);

      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: (_) => ''))),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('about_watchdog_history')), findsNothing);
    });

    testWidgets('says "not deployed" when the router has no script at all', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);

      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: (_) => ''))),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('not deployed', findRichText: true), findsOneWidget);
    });
  });

  // ID-476: UPDATE WATCHDOG VERSION changes the router, so what a tap does is held here, not only
  // that the button appears. The fake router reports wgc1's script as old until the app writes it.
  group('UPDATE WATCHDOG VERSION', () {
    const oldHeader = '# watchdog_wgc1.sh - auto-generated by cfg-pia-wg v0.8.49 build 419; *do* *not* edit.';
    const scriptPath = '/jffs/cfg-pia-wg/watchdog_wgc1.sh';

    RecordingSSHClient router({String firmwareTag = 'merlin', Completer<void>? gate}) {
      late final RecordingSSHClient ssh;
      String answer(String cmd) {
        if (cmd == 'nvram get 3rd-party') return firmwareTag;
        if (cmd.contains("[ -s '")) return '1';
        if (cmd.startsWith(kDeployedScriptHeaderCommand)) {
          final written = ssh.files[scriptPath]?.toString();
          final header = written == null ? oldHeader : written.split('\n').firstWhere((l) => l.contains('auto-generated by'));
          return '$scriptPath:$header';
        }
        return '';
      }

      ssh = gate == null ? RecordingSSHClient(responder: answer) : _GatedClient(answer, gate);
      return ssh;
    }

    Future<SessionController> pumpConnected(WidgetTester tester, RecordingSSHClient ssh, {bool unlocked = true}) async {
      _mockChannel(tester, (call) async => _hostReply);
      appVersionLabel = 'v0.8.76 build 446';
      addTearDown(() => appVersionLabel = '');
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      c.setUnlocked(unlocked);
      addTearDown(c.dispose);
      await tester.pumpWidget(MaterialApp(
        home: SessionScope(controller: c, child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh))),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('about_redeploy_scripts')), findsOneWidget, reason: 'the old script is offered the update');
      return c;
    }

    Future<void> tapUpdate(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('about_redeploy_scripts')));
      await tester.tap(find.byKey(const Key('about_redeploy_scripts')));
      await tester.pumpAndSettle();
    }

    testWidgets('rewrites the deployed script, says so, and shows the new version', (tester) async {
      final ssh = router();
      final c = await pumpConnected(tester, ssh);

      await tapUpdate(tester);

      expect(ssh.files[scriptPath]?.toString(), contains('auto-generated by cfg-pia-wg v0.8.76 build 446'));
      expect(find.text('Watchdog script updated on wgc1.'), findsOneWidget, reason: 'the snackbar');
      expect(c.log.any((e) => e.message.contains('Watchdog script updated on wgc1.') && e.isSuccess), isTrue);
      expect(find.byKey(const Key('about_redeploy_scripts')), findsNothing, reason: 'read back: the script is current now');
    });

    // ID-486: on 2026-10-29 a script cut short kept the current version in its header, and this screen
    // called it up to date.
    testWidgets('a damaged script at the current version is red, logged, and offered the update', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      appVersionLabel = 'v0.8.184 build 554';
      addTearDown(() => appVersionLabel = '');
      const header = '# watchdog_wgc5.sh - auto-generated by cfg-pia-wg v0.8.184 build 554; *do* *not* edit.';
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.startsWith(kDeployedScriptHeaderCommand)) return '/jffs/cfg-pia-wg/watchdog_wgc5.sh:$header';
        if (cmd == kScriptHealthCommand) return 'wgc5|1|1|7940|$header|else';
        return '';
      });
      final c = _quietController()
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(MaterialApp(
        home: SessionScope(controller: c, child: Scaffold(body: AboutScreen(testClientFactory: (_, _, _) async => ssh))),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('v0.8.184 build 554, DAMAGED: watchdog_wgc5.sh', findRichText: true), findsOneWidget);
      final rich = tester.widget<RichText>(find.textContaining('DAMAGED', findRichText: true).first);
      Color? colour;
      rich.text.visitChildren((s) {
        if (s is TextSpan && (s.text ?? '').contains('DAMAGED')) {
          colour = s.style?.color;
          return false;
        }
        return true;
      });
      expect(colour, kError);
      expect(find.byKey(const Key('about_redeploy_scripts')), findsOneWidget);
      expect(c.log.any((e) => e.isError && e.message.contains('ERROR: watchdog_wgc5.sh on the router is damaged (7940 bytes')), isTrue);
      expect(ssh.commands.any((x) => x.startsWith('logger') && x.contains('watchdog_wgc5.sh on the router is damaged')), isTrue,
          reason: 'red in the router log too');
    });

    // ID-483: leaving part-way dropped the result, and a failure with it, on 2026-10-29.
    testWidgets('the screen is held while the scripts are written', (tester) async {
      final gate = Completer<void>();
      await pumpConnected(tester, router(gate: gate));
      await tester.ensureVisible(find.byKey(const Key('about_redeploy_scripts')));
      await tester.tap(find.byKey(const Key('about_redeploy_scripts')));
      await tester.pump();
      final scope = tester.widget<PopScope<Object?>>(find.byWidgetPredicate((w) => w is PopScope).first);
      expect(scope.canPop, isFalse, reason: 'back is refused while the write runs');
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<PopScope<Object?>>(find.byWidgetPredicate((w) => w is PopScope).first).canPop, isTrue);
    });

    testWidgets('locked: the paywall comes first, and closing it writes nothing', (tester) async {
      final ssh = router();
      final c = await pumpConnected(tester, ssh, unlocked: false);

      await tapUpdate(tester);
      expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
      expect(c.log.any((e) => e.message.contains('Paywall shown for watchdog REDEPLOY.')), isTrue);
      await tester.ensureVisible(find.byKey(const Key('paywall_close')));
      await tester.tap(find.byKey(const Key('paywall_close')));
      await tester.pumpAndSettle();

      expect(ssh.files, isEmpty, reason: 'nothing written to the router');
      expect(ssh.commands, isNot(contains('nvram get 3rd-party')), reason: 'the redeploy never started');
    });

    testWidgets('a firmware it does not know: says so, and writes nothing', (tester) async {
      final ssh = router(firmwareTag: 'koolshare');
      await pumpConnected(tester, ssh);

      await tapUpdate(tester);

      expect(find.textContaining('Could not update the watchdog script: this router firmware is not supported'), findsOneWidget);
      expect(ssh.files, isEmpty);
    });
  });

  // ID-476: the link both rows offer when the session has no router. Cancelling leaves it offered.
  testWidgets('"login to router to retrieve" asks for the login, and a cancel leaves the link', (tester) async {
    _mockChannel(tester, (call) async => _hostReply);
    await _pumpAbout(tester);

    final link = find.textContaining(kScriptLoginPrompt, findRichText: true).first;
    await tester.ensureVisible(link);
    await tester.tapOnText(find.textRange.ofSubstring(kScriptLoginPrompt).first);
    await tester.pumpAndSettle();
    expect(find.text('CONTINUE'), findsOneWidget, reason: 'the router login dialog');

    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(find.text('CONTINUE'), findsNothing);
    expect(find.textContaining(kScriptLoginPrompt, findRichText: true), findsNWidgets(2));
  });

  group('build info copy', () {
    // Reported: pasting a selection ran every row together ("...debugCommit hash: ..."), because
    // SelectionArea joins the text of separate widgets with no separator. The rows now share one
    // Text, so the line breaks are part of the text and travel with the selection.
    testWidgets('the block is a single Text carrying its own line breaks', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      final block = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
          .firstWhere((t) => t.contains('Commit hash: '), orElse: () => '');

      expect(block, isNotEmpty, reason: 'the build info should live in one Text widget');
      final lines = block.split('\n');
      expect(lines.first, 'cfg-pia-wg: v9.9.9 build 999');
      expect(lines, contains('Commit hash: abc1234'));
      expect(lines, contains('Kotlin: 2.3.20'));
      // The exact defect: a label glued onto the previous row's value.
      expect(block, isNot(contains('releaseCommit hash')));
    });

    testWidgets('COPY BUILD INFO puts the same newline-separated text on the clipboard', (tester) async {
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      // The copy goes to the host, which marks it sensitive (ID-313); that is the whole path now.
      messenger.setMockMethodCallHandler(clipboardChannel, (call) async {
        if (call.method == kCopySensitiveMethod) copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(clipboardChannel, null));

      _mockChannel(tester, (call) async => _hostReply);
      // A controller with the real clipboard writer, so this exercises the whole path down to
      // Clipboard.setData rather than stopping at an injected fake.
      final c = SessionController(tickInterval: const Duration(hours: 1));
      await _pumpAbout(tester, controller: c);

      await tester.ensureVisible(find.byKey(const Key('about_copy_build_info')));
      await tester.tap(find.byKey(const Key('about_copy_build_info')));
      await tester.pumpAndSettle();

      addTearDown(c.dispose);
      expect(copied, isNotNull);
      expect(copied, startsWith('cfg-pia-wg: v9.9.9 build 999\nWatchdog script'),
          reason: 'the version line is the first ROW of the block, not a heading over it');
      expect(copied, contains('\nCommit hash: abc1234\n'));
      expect(copied, endsWith('Kotlin: 2.3.20'));
      expect(copied, isNot(contains('releaseCommit hash')));
    });

    // Build info is not a secret: copying it must not arm the 60s auto-clear meant for
    // credentials, and it must stand down a countdown an earlier config copy left running -
    // otherwise that deadline wipes the build info the user just copied.
    testWidgets('does not arm the auto-clear, and stands down a running one', (tester) async {
      final c = _quietController();
      await c.copyToClipboard('[Interface] secret');
      expect(c.clipboardSeconds, greaterThan(0));

      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester, controller: c);

      await tester.ensureVisible(find.byKey(const Key('about_copy_build_info')));
      await tester.tap(find.byKey(const Key('about_copy_build_info')));
      await tester.pumpAndSettle();

      expect(c.clipboardSeconds, 0);
      expect(c.log, isEmpty, reason: 'nothing was auto cleared');

      await tester.pumpWidget(const SizedBox());
      c.dispose(); // in-body: the arming copy started a tick timer the binding would flag
    });
  });

  group('create GitHub issue', () {
    testWidgets('sits alongside COPY BUILD INFO', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      expect(find.byKey(const Key('about_create_issue')), findsOneWidget);
      expect(find.text('CREATE GITHUB ISSUE'), findsOneWidget);

      // Same row: at the default 800px test width both fit, so their centres share a y.
      final copy = tester.getCenter(find.byKey(const Key('about_copy_build_info')));
      final issue = tester.getCenter(find.byKey(const Key('about_create_issue')));
      expect(issue.dy, copy.dy);
      expect(issue.dx, greaterThan(copy.dx), reason: 'the issue button sits to the right');
    });

    // ID-051: the two buttons sat right under the watchdog history line, against the left edge.
    testWidgets('sits clear of the watchdog history line, centred under it', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      final history = find.byKey(const Key('about_watchdog_history'));
      expect(history, findsOneWidget);
      final copy = tester.getRect(find.byKey(const Key('about_copy_build_info')));
      final issue = tester.getRect(find.byKey(const Key('about_create_issue')));
      expect(copy.top - tester.getRect(history).bottom, greaterThanOrEqualTo(20));

      final row = tester.getRect(find.ancestor(of: find.byKey(const Key('about_copy_build_info')), matching: find.byType(Wrap)).first);
      expect((copy.left + issue.right) / 2, moreOrLessEquals(row.center.dx, epsilon: 1), reason: 'centred in the full width');
      expect(row.width, tester.getRect(history).width, reason: 'the row spans the column, so centring means something');
    });

    // ID-1159: the button asks for the router login, shows the report, and opens GitHub from there.
    testWidgets('shows the report, then opens the new-issue form asking for it to be pasted', (tester) async {
      final launched = <String>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'launch') launched.add((call.arguments as Map)['url'] as String);
        return true; // also answers canLaunch
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      await tester.ensureVisible(find.byKey(const Key('about_create_issue')));
      await tester.tap(find.byKey(const Key('about_create_issue')));
      await tester.pumpAndSettle();
      // No login given: the report holds the build details alone.
      await tester.tap(find.byKey(const Key('about_ssh_cancel')));
      await tester.pumpAndSettle();
      final report = tester.widget<SelectableText>(find.byKey(const Key('report_text'))).data!;
      expect(report, contains('cfg-pia-wg: v9.9.9 build 999'));
      expect(launched, isEmpty);

      await tester.ensureVisible(find.byKey(const Key('report_send')));
      await tester.tap(find.byKey(const Key('report_send')));
      await tester.pumpAndSettle();
      expect(launched, hasLength(1));
      expect(launched.single, startsWith('https://github.com/ExponentiallyDigital/cfg-pia-wg/issues/new?'));
      expect(Uri.parse(launched.single).queryParameters['body'], contains('Paste the report here.'));
    });
  });

  // The cached PIA CA lives on the router, so this button is the only part of ABOUT that needs
  // SSH. Session-only credentials, so it has to cope with not having them.
  group('text selection', () {
    testWidgets('the whole screen is one selection region', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      expect(find.byType(SelectionArea), findsOneWidget);
      // Build info, links and the licence text all sit inside it, so a drag or Select all spans
      // the lot and copies to the system clipboard.
      for (final needle in ['Commit hash', 'Privacy policy', 'GNU GENERAL PUBLIC LICENSE']) {
        expect(
          find.descendant(of: find.byType(SelectionArea), matching: find.textContaining(needle, findRichText: true)),
          findsWidgets,
          reason: needle,
        );
      }
    });

    // A SelectableText nested inside a SelectionArea keeps its own private selection and the region
    // skips it, which would silently punch holes in a "select all".
    testWidgets('no SelectableText is nested inside the region', (tester) async {
      _mockChannel(tester, (call) async => _hostReply);
      await _pumpAbout(tester);

      expect(
        find.descendant(of: find.byType(SelectionArea), matching: find.byType(SelectableText)),
        findsNothing,
      );
    });
  });

  testWidgets('no longer links to the repository root', (tester) async {
    _mockChannel(tester, (call) async => _hostReply);

    await _pumpAbout(tester);

    expect(find.textContaining('GitHub source code repository', findRichText: true), findsNothing);
    // No project URL is rendered at all now - the four labels carry the links.
    expect(find.textContaining('/blob/main/', findRichText: true), findsNothing);
    expect(find.byKey(const Key('about_link_0')), findsOneWidget);
  });

  testWidgets('no longer links to ARCHITECTURE.md', (tester) async {
    _mockChannel(tester, (call) async => _hostReply);

    await _pumpAbout(tester);

    expect(find.textContaining('ARCHITECTURE.md', findRichText: true), findsNothing);
    // "CPU Architecture (ABI)" is a build-info row and must survive the removal.
    expect(find.textContaining('CPU Architecture (ABI)', findRichText: true), findsOneWidget);
  });

  testWidgets('embeds the full GPL v3 licence text', (tester) async {
    _mockChannel(tester, (call) async => _hostReply);

    await _pumpAbout(tester);

    expect(find.textContaining('GNU GENERAL PUBLIC LICENSE'), findsOneWidget);
    expect(find.textContaining('TERMS AND CONDITIONS'), findsOneWidget);
    expect(find.textContaining('END OF TERMS AND CONDITIONS'), findsOneWidget);
  });

  // End-to-end for the reported bug: open the real dialog and check a package heads one section.
  testWidgets('licenses dialog lists each package once, with all of its notices', (tester) async {
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);
    LicenseRegistry.addLicense(() async* {
      yield const LicenseEntryWithLineBreaks(['accessibility'], 'Copyright 2009 Chromium');
      yield const LicenseEntryWithLineBreaks(['accessibility'], 'Copyright 2010 Chromium');
      yield const LicenseEntryWithLineBreaks(['accessibility', 'skia'], 'Copyright 2013 Chromium');
    });

    _mockChannel(tester, (call) async => _hostReply);
    await _pumpAbout(tester);

    // Drive the "licenses" link's recogniser: a TextSpan tap target cannot be tapped directly.
    final span = tester.widget<Text>(find.byKey(const Key('about_licenses_link'))).textSpan! as TextSpan;
    (span.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pumpAndSettle();

    // One heading per package, not one per licence text.
    expect(find.text('accessibility'), findsOneWidget);
    expect(find.text('skia'), findsOneWidget);
    // Every notice still shown under its package.
    for (final year in ['2009', '2010', '2013']) {
      expect(find.textContaining('Copyright $year Chromium'), findsWidgets, reason: year);
    }
  });


  testWidgets('the licences link is the LAST of the links, not a line of its own', (tester) async {
    // It used to sit alone below them. It goes to the same kind of place as the other four, so it
    // belongs in the same set. The row WRAPS on a narrow screen, which is why this asserts reading
    // order rather than a shared y - on a phone these will be two rows and that is by design.
    _mockChannel(tester, (call) async => _hostReply);
    await _pumpAbout(tester);

    final keys = ['about_link_0', 'about_link_1', 'about_link_2', 'about_link_3', 'about_licenses_link'];
    final positions = [for (final k in keys) tester.getCenter(find.byKey(Key(k)))];
    for (var i = 1; i < positions.length; i++) {
      final prev = positions[i - 1], here = positions[i];
      final after = here.dy > prev.dy + 1 || (here.dy < prev.dy + 1 && here.dx > prev.dx);
      expect(after, isTrue, reason: '${keys[i]} must read after ${keys[i - 1]}');
    }
  });

  // ID-089 and ID-110: the links are a centred set of destinations, and nothing there is underlined.
  testWidgets('the links line is centred and carries no underline', (tester) async {
    _mockChannel(tester, (call) async => _hostReply);
    await _pumpAbout(tester);

    final row = tester.widget<Wrap>(find.ancestor(
      of: find.byKey(const Key('about_link_0')),
      matching: find.byType(Wrap),
    ));
    expect(row.alignment, WrapAlignment.center);

    for (final key in ['about_link_0', 'about_link_1', 'about_link_2', 'about_link_3', 'about_licenses_link']) {
      final span = tester.widget<Text>(find.byKey(Key(key))).textSpan! as TextSpan;
      expect(span.style?.decoration, isNot(TextDecoration.underline), reason: key);
      expect(span.style?.color, kHighlight, reason: '$key still reads as a link');
      expect(span.recognizer, isNotNull, reason: '$key is still tappable');
    }
  });

  testWidgets('a section rule sits above and below the links line', (tester) async {
    // The screen is three unrelated things stacked - build information, links, and several
    // hundred lines of licence text - and without a break they read as one wall.
    _mockChannel(tester, (call) async => _hostReply);
    await _pumpAbout(tester);

    final rules = find.byWidgetPredicate((w) => w is FractionallySizedBox && w.widthFactor == 0.25);
    expect(rules, findsNWidgets(2));

    final links = tester.getCenter(find.byKey(const Key('about_link_0'))).dy;
    final ys = tester.widgetList(rules).toList().asMap().keys.map((i) => tester.getCenter(rules.at(i)).dy).toList()
      ..sort();
    expect(ys.first, lessThan(links), reason: 'one above the links');
    expect(ys.last, greaterThan(links), reason: 'and one below, before the licence text');
  });
}

/// A fake router whose first write waits on [gate], so a test can look at the screen mid-update.
class _GatedClient extends RecordingSSHClient {
  _GatedClient(String Function(String) responder, this.gate) : super(responder: responder);

  final Completer<void> gate;

  @override
  Future<Uint8List> run(
    String command, {
    Map<String, String>? environment,
    bool runInPty = false,
    bool stderr = true,
    bool stdout = true,
  }) async {
    if (command.startsWith('cat > ')) await gate.future;
    return super.run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
  }
}
