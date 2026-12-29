// test/screens/settings_screen_test.dart - the screen that undoes what the app has done.
//
// DEL PIA CERT and FORGET ROUTER IP moved here from ABOUT in 422, and their tests came with them.
// ABOUT is a page people open to read; every button on this one destroys something.
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/battery_optimisation.dart' show kBatteryOptimisedText;
import 'package:cfg_pia_wg/build_info_service.dart' show buildInfoChannel, kGetDeviceNameMethod;
import 'package:cfg_pia_wg/entitlement.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/router_host_keys.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:cfg_pia_wg/screens/settings_screen.dart';
import 'package:cfg_pia_wg/server_list_signature.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widget_key.dart';
import 'package:cfg_pia_wg/widget_key_service.dart' show widgetKeyLine;
import 'package:cfg_pia_wg/widgets/ssh_creds_dialog.dart';
import 'package:cfg_pia_wg/widget_bridge.dart' show buildWidgetData;
import 'package:cfg_pia_wg/widget_status.dart' show WidgetStatus, WidgetTunnelInfo;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import '../watchdog_test_utils.dart';
import '../widget_key_router_fake.dart';

/// Stands in for the widget's own storage, answering as the home_widget plugin does: null deletes a value.
Map<String, Object?> _widgetStorage({void Function()? onRedraw}) {
  final shown = <String, Object?>{};
  const channel = MethodChannel('home_widget');
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'getWidgetData':
        return shown[args['id']];
      case 'saveWidgetData':
        args['data'] == null ? shown.remove(args['id']) : shown[args['id'] as String] = args['data'];
      case 'updateWidget':
        onRedraw?.call();
    }
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return shown;
}

/// A reading as a refresh saves it, naming a region and a device.
Map<String, Object> _oneTunnelShown() => buildWidgetData(
    WidgetStatus(
      tunnels: const [WidgetTunnelInfo(slot: 1, region: 'Oslo', up: true, handshakeAgeSeconds: 0, pinnedDeviceNames: ['TABLET'])],
      checkedAt: DateTime(2026, 12, 28),
    ),
    now: DateTime(2026, 12, 28),
    canRefresh: true);

/// In-memory stand-in for [RouterPrefs]. A widget test body runs under fake async, which drives
/// timers and microtasks but does NOT complete real file I/O - so a store backed by the filesystem
/// leaves the await hanging and the test reports "did not complete" rather than failing usefully.
/// The router's SSH key, always deletable: the real store is inert under test.
class _MemoryHostKeys extends RouterHostKeys {
  int forgotten = 0;

  @override
  Future<bool> forgetAll() async {
    forgotten++;
    return true;
  }
}

class _MemoryRouterPrefs extends RouterPrefs {
  String value = '';

  @override
  Future<String> load() async => value;

  @override
  Future<String> remember(String ip) async => value = ip.trim();

  @override
  Future<void> forget() async => value = '';
}

/// In-memory stand-in for the phone's copy of the last server list that passed (ID-325), for the
/// file I/O reason above.
class _MemoryServerListStore extends ServerListStore {
  _MemoryServerListStore({this.held = false, this.fails = false});
  bool held;
  final bool fails;

  @override
  Future<bool> remove() async {
    if (fails) throw const FileSystemException('still there after the delete');
    final was = held;
    held = false;
    return was;
  }
}

SessionController _quietController() => SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

Future<void> _pumpSettings(WidgetTester tester, {SessionController? controller}) async {
  // Scaffold mirrors production, where AppChrome supplies one above the Navigator; the
  // confirmation snackbars need it.
  final c = controller ?? _quietController();
  if (controller == null) addTearDown(c.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: SessionScope(
        controller: c,
        child: const Scaffold(body: SettingsScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // Reported from a tablet on 423: DEL PIA CERT, the ABOUT script-version link and the router log
  // all tried to connect to 192.168.50.1 instead of asking for credentials. Opening MANAGE writes
  // the FACTORY DEFAULT address into routerIp before the user types anything, so a test of "are
  // these three fields filled in" says yes for a session that has never reached a router.
  group('asks before acting when no connection has been made', () {
    testWidgets('a filled-in but never-connected session still gets the login prompt', (tester) async {
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = kDefaultRouterIp
        ..sshUsername = 'admin'
        ..sshPassword = 'pw';
      // routerConnected deliberately left false - that is the whole point.
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: (_) => '')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(find.byType(SshCredsDialog), findsOneWidget);
      expect(c.canReuseRouterSession, isFalse);
    });

    testWidgets('a connected session is not asked again', (tester) async {
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: (_) => '')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(find.byType(SshCredsDialog), findsNothing);
      expect(find.byKey(const Key('settings_del_cert_confirm')), findsOneWidget);
    });
  });

  // Puts a router back the way the app found it. The one thing it must never do is leave a
  // half-undone router: restore the boot scripts BEFORE removing the directory, so a failure at
  // the last step still leaves a router that boots the way it did originally.
  // ID-733: Merlin has no boot scripts the app replaced, so UNINSTALL does not say it restores them there. ID-734: a
  // purchase belongs to a Google or an Apple account, whichever store the build came from.
  group('wording that depends on the build and the firmware (ID-733, ID-734)', () {
    Future<void> pumpSettings(WidgetTester tester, RouterFirmware firmware) async {
      setRouterFirmware(firmware);
      addTearDown(resetRouterFirmware);
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(controller: c, child: Scaffold(body: SettingsScreen(testRestore: () async => true))),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('on stock, UNINSTALL says it restores the two boot scripts', (tester) async {
      await pumpSettings(tester, RouterFirmware.stock);
      expect(find.textContaining('and restores the boot scripts it replaced.'), findsOneWidget);
    });

    testWidgets('on Merlin, UNINSTALL says nothing about boot scripts, and still says what it deletes', (tester) async {
      await pumpSettings(tester, RouterFirmware.merlin);
      expect(find.textContaining('boot scripts'), findsNothing);
      expect(find.textContaining('Removes everything the app put on your router. Your VPN tunnels are left alone.'), findsOneWidget);
    });

    // ID-1306: on Merlin a tunnel's own kill switch, when it is on, still holds its devices while it is down.
    for (final (firmware, says, not) in [
      (RouterFirmware.stock, 'lose the fail-closed guard: while their tunnel is down', "Merlin's own kill switch"),
      (RouterFirmware.merlin, "Merlin's own kill switch prevents that only while it's on", 'lose the fail-closed guard'),
    ]) {
      testWidgets("on ${firmware.name}, UNINSTALL's question says what happens to pinned devices there", (tester) async {
        await pumpSettings(tester, firmware);
        await tester.ensureVisible(find.byKey(const Key('settings_uninstall')));
        await tester.tap(find.byKey(const Key('settings_uninstall')));
        await tester.pumpAndSettle();
        expect(find.textContaining(says), findsOneWidget);
        expect(find.textContaining(not), findsNothing);
      });
    }

    // ID-1327: each phone names its own account, and neither names the other's.
    for (final (platform, account, other) in [
      (TargetPlatform.android, 'Google account', 'Apple'),
      (TargetPlatform.iOS, 'Apple Account', 'Google'),
    ]) {
      testWidgets('RESTORE PURCHASE on ${platform.name} names the $account', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await pumpSettings(tester, RouterFirmware.stock);
          final note = find.textContaining('The purchase is bound to your $account.');
          expect(note, findsOneWidget);
          expect(tester.widget<Text>(note).data, isNot(contains(other)));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  group('uninstall from router', () {
    late Map<String, Object?> shown;
    late WidgetKeyStore store;
    var cancelled = 0;

    setUp(() {
      shown = _widgetStorage();
      FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform({});
      store = WidgetKeyStore();
      cancelled = 0;
    });

    Future<RecordingSSHClient> pumpAndConfirm(
      WidgetTester tester, {
      bool backupsExist = true,
      String Function(String cmd)? responder,
    }) async {
      final ssh = RecordingSSHClient(
        responder:
            responder ??
            (cmd) {
              if (!cmd.contains('.old')) return '';
              return backupsExist ? 'RESTORED' : 'REMOVED';
            },
      );
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(
                testClientFactory: (_, _, _) async => ssh,
                testWidgetKeyStore: store,
                testCancelRefresh: () async => cancelled++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall')));
      await tester.tap(find.byKey(const Key('settings_uninstall')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_confirm')));
      await tester.tap(find.byKey(const Key('settings_uninstall_confirm')));
      await tester.pumpAndSettle();
      // The second ask. This is the one action in the app that cannot be undone from inside it.
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_really')));
      await tester.tap(find.byKey(const Key('settings_uninstall_really')));
      await tester.pumpAndSettle();
      return ssh;
    }

    // ID-1270: with no key left on the router, as after another device's REMOVE, this phone's own part was skipped.
    testWidgets('clears what this phone keeps for the widget, though the router has no key left', (tester) async {
      await store.save(generateWidgetKeyPair().seed);
      shown.addAll(_oneTunnelShown());
      expect('$shown', allOf(contains('Oslo'), contains('TABLET')), reason: 'there is something to delete');
      await pumpAndConfirm(tester);

      expect(await store.exists(), isFalse);
      expect(shown.keys.toSet(), {'badge', 'compact_badge_text', 'refresh_label'});
      expect(cancelled, 1);
    });

    testWidgets('restores both boot scripts, then removes the app directory', (tester) async {
      final ssh = await pumpAndConfirm(tester, backupsExist: true);

      final order = ssh.commands.where((c) => c.contains('.old') || c.contains('rm -rf')).toList();
      expect(order.length, 3, reason: 'two scripts and the directory');
      // Cron and NVRAM go too, or an "uninstalled" router keeps firing a schedule at a script that
      // is not there and keeps the app's settings for the next person to wonder about.
      expect(ssh.commands.contains('cru l'), isTrue);
      expect(ssh.commands.any((c) => c.contains('nvram unset cfg_pia_wg_user')), isTrue);
      expect(order[0], contains('S50downloadmaster.old'));
      expect(order[1], contains('S50asuslighttpd.old'));
      expect(order[2], contains('rm -rf'));
      expect(order[2], contains(kRouterAppDir));

      expect(find.textContaining('Restored the original S50downloadmaster'), findsOneWidget);
      expect(find.textContaining('Restored the original S50asuslighttpd'), findsOneWidget);
      // Cron entries are gone but a running watchdog process is not, and the firmware keeps its own
      // idea of what is configured until it restarts.
      expect(find.text('Please restart your router.'), findsOneWidget);
    });

    // A missing .old means the original was gone before the app ever wrote a backup - true for
    // anyone who installed before 419. Removing the app's copy is right; claiming to have restored
    // something is not.
    testWidgets('says so when there was no original to put back', (tester) async {
      await pumpAndConfirm(tester, backupsExist: false);
      expect(find.textContaining('no original was saved to put back'), findsWidgets);
    });

    // ID-287, END-2: run on a router already uninstalled, it said it had removed the guard rules and
    // the app's NVRAM settings, and asked for a restart, when there was nothing there at all.
    testWidgets('a second uninstall says nothing was there, in red, and asks for no restart', (tester) async {
      await pumpAndConfirm(
        tester,
        responder: (cmd) {
          if (cmd.contains('.old')) return 'NOTOURS';
          if (cmd.contains('grep -c')) return '0';
          if (cmd.contains('rm -rf')) return 'ABSENT';
          return '';
        },
      );

      expect(find.text('No routing rules to remove'), findsOneWidget);
      expect(find.text('No app settings in NVRAM to remove'), findsOneWidget);
      expect(find.textContaining('Removed'), findsOneWidget, reason: 'only the heading, "Removed from the router"');
      for (final text in [
        'No routing rules to remove',
        'Left S50downloadmaster alone - it is not ours',
        'No watchdog schedules to remove',
        'No app settings in NVRAM to remove',
        'No $kRouterAppDir to remove',
      ]) {
        expect(tester.widget<Text>(find.text(text)).style?.color, kError, reason: text);
      }
      expect(find.text('Please restart your router.'), findsNothing);
    });

    testWidgets('CANCEL touches nothing', (tester) async {
      final ssh = RecordingSSHClient(responder: (_) => '');
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall')));
      await tester.tap(find.byKey(const Key('settings_uninstall')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_cancel')));
      await tester.tap(find.byKey(const Key('settings_uninstall_cancel')));
      await tester.pumpAndSettle();

      expect(ssh.commands, isEmpty);
    });

    // Tunnels, watchdog settings and cron entries are NOT part of this, and the prompt says so -
    // an uninstall that silently tore down a working VPN would be a much bigger action.
    testWidgets('the prompt says what it does NOT remove', (tester) async {
      useStock();
      final c = SessionController(tickInterval: const Duration(hours: 1));
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall')));
      await tester.tap(find.byKey(const Key('settings_uninstall')));
      await tester.pumpAndSettle();

      expect(find.textContaining('are NOT touched'), findsOneWidget);
      // Hostile review (ID-346): UNINSTALL removes the guard and leaves the pins.
      expect(find.textContaining('lose the fail-closed guard'), findsOneWidget);
      // In the pop-up as well as in the row's own note behind it.
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('everything the app put on your router')), findsOneWidget);
      // ID-1326: it takes the widgets' keys too, and the question didn't say so.
      expect(find.textContaining('widget keys'), findsOneWidget);
      expect(find.textContaining("Manage them from your router's web page"), findsOneWidget);
    });

    // A second ask, because REMOVE on the first dialog is one tap from a screen full of buttons
    // and this is the only action in the app that cannot be undone from inside it.
    testWidgets('a second confirmation stands between REMOVE and the router', (tester) async {
      final ssh = RecordingSSHClient(responder: (_) => '');
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall')));
      await tester.tap(find.byKey(const Key('settings_uninstall')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_confirm')));
      await tester.tap(find.byKey(const Key('settings_uninstall_confirm')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Are you sure?'), findsOneWidget);
      // The one moment in the app where asking for a review is fair: the user is leaving, and why
      // they are leaving is the most useful thing they could tell us.
      expect(find.textContaining('leaving us a review'), findsOneWidget);
      expect(find.textContaining('on the Google Play store', findRichText: true), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_really_cancel')));
      await tester.tap(find.byKey(const Key('settings_uninstall_really_cancel')));
      await tester.pumpAndSettle();
      expect(ssh.commands, isEmpty, reason: 'cancelling the second ask touches nothing');
    });

    // ID-417: on iOS the ask names the App Store, now there is a listing (ID-427), and never Google Play.
    testWidgets('on iOS, the second ask names the App Store, not Google Play', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      // Reset by a teardown too, so a failure here can't leave every later test running as iOS.
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final ssh = RecordingSSHClient(responder: (_) => '');
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall')));
      await tester.tap(find.byKey(const Key('settings_uninstall')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_confirm')));
      await tester.tap(find.byKey(const Key('settings_uninstall_confirm')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Are you sure?'), findsOneWidget);
      expect(find.textContaining('on the App Store with why', findRichText: true), findsOneWidget);
      expect(find.textContaining('Google Play', findRichText: true), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('settings_uninstall_really_cancel')));
      await tester.tap(find.byKey(const Key('settings_uninstall_really_cancel')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('REMOVE CACHED PIA CERT', () {
    Future<void> pumpWithSsh(WidgetTester tester, SessionController c, RecordingSSHClient ssh) async {
      addTearDown(() => c.dispose());
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    SessionController connectedController() => SessionController(tickInterval: const Duration(hours: 1))
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;

    // Every action on this screen is a full-width row with a line under it saying what it removes.
    // A bare label leaves the user guessing how much, which is not a guess to invite here.
    testWidgets('each action is a full-width row that explains what it removes', (tester) async {
      await _pumpSettings(tester);

      // Andrew's order, 2026-11-04 (ID-514): by how often each is used, REBOOT ROUTER first and the
      // uninstall last. RESTORE PURCHASE sits between SECURE STARTUP and FORGET ROUTER IP on a store
      // build; a test build has no store key, so it is not shown here.
      const keys = [
        'settings_reboot_router',
        'settings_widget_key',
        'settings_secure_startup',
        'settings_forget_router_ip',
        'settings_del_pia_servers',
        'settings_del_pia_cert',
        'settings_max_vpns',
        'settings_uninstall',
      ];
      for (final key in keys) {
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
      expect(find.text('UNINSTALL FEATURES DEPLOYED TO ROUTER'), findsOneWidget);
      // Stacked in exactly that order.
      final tops = [for (final k in keys) tester.getCenter(find.byKey(Key(k))).dy];
      expect(tops, orderedEquals(List.of(tops)..sort()));
      // The two category headings are gone: four rows that each say what they touch do not need
      // sorting into "ROUTER" and "THIS DEVICE".
      expect(find.text('ROUTER'), findsNothing);
      expect(find.text('THIS DEVICE'), findsNothing);
      expect(tester.takeException(), isNull, reason: 'no overflow');
    });

    // ID-514: each row's name and icon in its own colour, and the three that make major changes red.
    testWidgets('each row is in its own colour, and only the major changes are red', (tester) async {
      await _pumpSettings(tester);
      Color? labelColour(String label) => tester.widget<Text>(find.text(label)).style?.color;
      for (final label in ['REBOOT ROUTER', 'MAX ACTIVE VPNS', 'UNINSTALL FEATURES DEPLOYED TO ROUTER']) {
        expect(labelColour(label), kError, reason: label);
      }
      expect(labelColour('HOME SCREEN WIDGET KEY'), kSettingsRowColours['settings_widget_key']);
      expect(labelColour('REMOVE CACHED PIA CERT'), kSettingsRowColours['settings_del_pia_cert']);
      expect(kSettingsRowColours.values.toSet(), hasLength(kSettingsRowColours.length), reason: 'no two rows share a colour');
      expect(kSettingsRowColours.values, isNot(contains(kError)));
    });

    // ID-438: iOS has the home screen widget too, so it has the key's row, with the others.
    testWidgets('on iOS there is a HOME SCREEN WIDGET KEY, and the other rows are all there', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      // Reset by a teardown too, so a failure here can't leave every later test running as iOS.
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _pumpSettings(tester);

      expect(find.byKey(const Key('settings_widget_key')), findsOneWidget);
      expect(find.text('HOME SCREEN WIDGET KEY'), findsOneWidget);
      for (final key in const ['settings_forget_router_ip', 'settings_uninstall']) {
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }

      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });

    // RESTORE PURCHASE is the one row here that gives something back rather than taking it away,
    // and it is conditional: a build with no store key cannot sell and so has nothing to restore.
    // Showing it there would offer a recovery that can only ever report "no purchase found".
    testWidgets('RESTORE PURCHASE is absent in a build that cannot sell', (tester) async {
      await _pumpSettings(tester);

      expect(Entitlement.purchasingAvailable, isFalse, reason: 'no --dart-define under flutter test');
      expect(find.byKey(const Key('settings_restore_purchase')), findsNothing);
    });

    // ABOUT is reachable without ever visiting a router screen, so the credentials are asked for
    // here rather than sending the user away to fetch them.
    testWidgets('asks for router credentials inline when the session has none', (tester) async {
      final ssh = RecordingSSHClient(responder: (_) => 'DELETED');
      final c = SessionController(tickInterval: const Duration(hours: 1)); // no ip/user/pass
      await pumpWithSsh(tester, c, ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(find.text('Router SSH details'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Router IP'), '192.168.1.1');
      await tester.enterText(find.widgetWithText(TextFormField, 'SSH Username'), 'admin');
      await tester.enterText(find.widgetWithText(TextFormField, 'SSH Password'), 'pw');
      await tester.tap(find.byKey(const Key('about_ssh_continue')));
      await tester.pumpAndSettle();

      // Straight on to the confirmation, then the delete.
      await tester.ensureVisible(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.tap(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.pumpAndSettle();

      expect(ssh.ran(kPiaCaCertPath), isTrue);
      // Kept in the session, so a router screen opened afterwards is already filled in.
      expect(c.routerIp, '192.168.1.1');
      expect(c.sshUsername, 'admin');
      expect(c.sshPassword, 'pw');
    });

    // Reported from a device: the keyboard covered the credentials form. On a short viewport the
    // form is allowed to scroll - what it must never do is overflow, or leave a field stranded
    // under the keyboard with no way to reach it. (The in-chrome case, where the bug actually
    // showed, is covered by edge_to_edge_test.dart.)
    testWidgets('the credentials form scrolls rather than hiding under the keyboard', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(400, 800);
      tester.view.viewInsets = const FakeViewPadding(bottom: 500);
      addTearDown(tester.view.reset);

      final ssh = RecordingSSHClient();
      await pumpWithSsh(tester, SessionController(tickInterval: const Duration(hours: 1)), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'no overflow');
      const keyboardTop = 800.0 - 500.0;
      final ip = find.widgetWithText(TextFormField, 'Router IP');
      expect(tester.getRect(ip).height, greaterThan(0), reason: 'the form collapsed');
      expect(tester.getRect(ip).bottom, lessThanOrEqualTo(keyboardTop));

      // Everything below the fold has to be reachable by scrolling.
      await tester.scrollUntilVisible(find.byKey(const Key('about_ssh_continue')), -60, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const Key('about_ssh_continue'))).bottom, lessThanOrEqualTo(keyboardTop));
    });

    // Reported: the form opened empty while the router screens start from the usual defaults.
    testWidgets('starts from the same defaults as the router screens', (tester) async {
      final ssh = RecordingSSHClient();
      await pumpWithSsh(tester, SessionController(tickInterval: const Duration(hours: 1)), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, kDefaultRouterIp), findsOneWidget);
      // The username is deliberately NOT prefilled - a password manager will not overwrite a field
      // that already has content, so a default costs a manual clear before every autofill.
      expect(find.widgetWithText(TextFormField, kDefaultSshUsername), findsNothing);
    });

    testWidgets('a session value beats the default', (tester) async {
      final ssh = RecordingSSHClient();
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '10.0.0.1'
        ..sshUsername = 'root'; // no password, so the form still opens
      await pumpWithSsh(tester, c, ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, '10.0.0.1'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'root'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, kDefaultRouterIp), findsNothing);
    });

    testWidgets('an incomplete credentials form is refused', (tester) async {
      final ssh = RecordingSSHClient();
      await pumpWithSsh(tester, SessionController(tickInterval: const Duration(hours: 1)), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'Router IP'), '192.168.1.1');
      await tester.tap(find.byKey(const Key('about_ssh_continue')));
      await tester.pumpAndSettle();

      expect(find.textContaining('are all required'), findsOneWidget);
      expect(ssh.commands, isEmpty);
    });

    testWidgets('cancelling the credentials form touches nothing', (tester) async {
      final ssh = RecordingSSHClient();
      final c = SessionController(tickInterval: const Duration(hours: 1));
      await pumpWithSsh(tester, c, ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('about_ssh_cancel')));
      await tester.pumpAndSettle();

      expect(ssh.commands, isEmpty);
      expect(c.routerIp, isEmpty);
      expect(find.byKey(const Key('settings_del_cert_confirm')), findsNothing);
    });

    testWidgets('credentials already in the session go straight to the confirmation', (tester) async {
      final ssh = RecordingSSHClient(responder: (_) => 'DELETED');
      await pumpWithSsh(tester, connectedController(), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();

      expect(find.text('Router SSH details'), findsNothing);
      expect(find.byKey(const Key('settings_del_cert_confirm')), findsOneWidget);
    });

    testWidgets('CANCEL leaves the router alone', (tester) async {
      final ssh = RecordingSSHClient();
      await pumpWithSsh(tester, connectedController(), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_del_cert_cancel')));
      await tester.tap(find.byKey(const Key('settings_del_cert_cancel')));
      await tester.pumpAndSettle();

      expect(ssh.commands, isEmpty);
    });

    testWidgets('DELETE removes the cert from the app directory and confirms', (tester) async {
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('pia_ca') ? 'DELETED' : '');
      final c = connectedController();
      await pumpWithSsh(tester, c, ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.tap(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.pumpAndSettle();

      expect(ssh.ran(kPiaCaCertPath), isTrue);
      expect(ssh.ran('/jffs/pia_ca.rsa.4096.crt'), isFalse, reason: 'the cert moved into the app directory');
      expect(find.text('Cached PIA certificate deleted.'), findsOneWidget);
      expect(c.log.any((e) => e.message.contains('Deleted cached PIA certificate')), isTrue);
    });

    testWidgets('reports when there was nothing cached', (tester) async {
      final ssh = RecordingSSHClient(responder: (_) => 'ABSENT');
      await pumpWithSsh(tester, connectedController(), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.tap(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.pumpAndSettle();

      expect(find.text('No cached PIA certificate on the router.'), findsOneWidget);
    });

    testWidgets('a failed SSH round trip is reported, not swallowed', (tester) async {
      final ssh = RecordingSSHClient(throwOn: ['pia_ca']);
      await pumpWithSsh(tester, connectedController(), ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.tap(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not delete the cached certificate'), findsOneWidget);
    });
  });

  // ── FORGET ROUTER IP ────────────────────────────────────────────────────────────────────────
  //
  // The router address is the only thing the app writes to device storage, so the promise that it
  // can be cleared has to be real. The button is also the only place a user can see that anything
  // IS stored, which is why it is greyed rather than hidden when there is nothing to forget.
  group('FORGET ROUTER IP', () {
    late _MemoryRouterPrefs prefs;
    late _MemoryHostKeys keys;

    setUp(() {
      prefs = _MemoryRouterPrefs();
      keys = _MemoryHostKeys();
    });

    SessionController controllerWith() {
      final c = SessionController(
          tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {}, routerPrefs: prefs, hostKeys: keys);
      addTearDown(c.dispose);
      return c;
    }

    testWidgets('is greyed out when nothing is stored', (tester) async {
      await _pumpSettings(tester, controller: controllerWith());

      final button = tester.widget<OutlinedButton>(find.byKey(const Key('settings_forget_router_ip')));
      expect(button.onPressed, isNull);
    });

    testWidgets('clears the stored address, and greys itself out once it has', (tester) async {
      final c = controllerWith();
      await c.rememberRouterIp('192.168.1.1');
      await _pumpSettings(tester, controller: c);

      expect(tester.widget<OutlinedButton>(find.byKey(const Key('settings_forget_router_ip'))).onPressed, isNotNull);

      await tester.ensureVisible(find.byKey(const Key('settings_forget_router_ip')));
      await tester.tap(find.byKey(const Key('settings_forget_router_ip')));
      await tester.pumpAndSettle();
      // ID-052: it asks first, naming the address it is about to delete.
      // ID-1326: it said nothing else was removed, though the key has gone with the address since ID-308 and the staged changes
      // since ID-1181. Both are seen to go below, so the text and the button are held together.
      expect(find.textContaining("Deletes 192.168.1.1 and the router's saved SSH key from this phone, and any DEVICES changes you haven't applied."),
          findsOneWidget);
      expect(find.textContaining('nothing else'), findsNothing);
      c.stagedAssignments['192.168.1.30'] = 5;
      await tester.ensureVisible(find.byKey(const Key('settings_forget_ip_confirm')));
      await tester.tap(find.byKey(const Key('settings_forget_ip_confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Remembered router address and its SSH key deleted from device storage.'), findsOneWidget);
      expect(c.rememberedRouterIp, '');
      expect(await prefs.load(), '');
      expect(keys.forgotten, 1);
      expect(c.stagedAssignments, isEmpty);
      // The form goes back to the shipped default, not to a stale value.
      expect(c.routerIpPrefill, kDefaultRouterIp);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('settings_forget_router_ip'))).onPressed, isNull);
    });

    testWidgets('CANCEL keeps the address, and logs nothing', (tester) async {
      final c = controllerWith();
      await c.rememberRouterIp('192.168.1.1');
      await _pumpSettings(tester, controller: c);

      await tester.ensureVisible(find.byKey(const Key('settings_forget_router_ip')));
      await tester.tap(find.byKey(const Key('settings_forget_router_ip')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_forget_ip_cancel')));
      await tester.tap(find.byKey(const Key('settings_forget_ip_cancel')));
      await tester.pumpAndSettle();

      expect(c.rememberedRouterIp, '192.168.1.1');
      expect(await prefs.load(), '192.168.1.1');
      expect(c.log.any((e) => e.message.contains('deleted from device storage')), isFalse);
    });

    // ID-052: the app log named the wrong screen.
    testWidgets('remembering an address points at SETTINGS, where the button is', (tester) async {
      final c = controllerWith();
      await c.rememberRouterIp('192.168.1.1');
      expect(c.log.last.message, contains('FORGET ROUTER IP on the SETTINGS screen'));
      expect(c.log.any((e) => e.message.contains('About screen')), isFalse);
    });

    testWidgets('the inline SSH prompt prefills with the remembered address', (tester) async {
      final c = controllerWith();
      await c.rememberRouterIp('192.168.1.1');
      await _pumpSettings(tester, controller: c);

      // No session credentials, so DEL PIA CERT asks for them - and should not make the user
      // retype an address the app already knows.
      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, '192.168.1.1'), findsOneWidget);
    });
  });

  group('REBOOT ROUTER', () {
    SessionController connected() => SessionController(tickInterval: const Duration(hours: 1))
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;

    Future<void> pump(
      WidgetTester tester,
      SessionController c,
      RecordingSSHClient ssh, {
      Future<bool> Function(String host, int port)? answers,
      DateTime Function()? now,
    }) async {
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(
                testClientFactory: (_, _, _) async => ssh,
                testRouterAnswers: answers ?? (_, _) async => false,
                testNow: now,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> confirmReboot(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('settings_reboot_router')));
      await tester.tap(find.byKey(const Key('settings_reboot_router')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_reboot_confirm')));
      await tester.tap(find.byKey(const Key('settings_reboot_confirm')));
      await tester.pumpAndSettle();
    }

    String percent(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('reboot_progress_percent'))).data!;

    testWidgets('asks first, and CANCEL sends nothing', (tester) async {
      final ssh = RecordingSSHClient(responder: (_) => '');
      final c = connected();
      await pump(tester, c, ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_reboot_router')));
      await tester.tap(find.byKey(const Key('settings_reboot_router')));
      await tester.pumpAndSettle();
      expect(find.text('Are you sure? This will disconnect all devices including WiFi connections.'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('settings_reboot_cancel')));
      await tester.tap(find.byKey(const Key('settings_reboot_cancel')));
      await tester.pumpAndSettle();
      expect(ssh.ran('reboot'), isFalse);
      expect(
        c.log.any((e) => e.message.contains('reboot requested')),
        isFalse,
        reason: 'a cancelled reboot must not claim one was requested',
      );
    });

    testWidgets('clears a ghost service marker BEFORE asking the router to reboot', (tester) async {
      // Measured 2026-09-10: a wedged queue discards a reboot request like any other event, and
      // the web interface reported a reboot that never happened. A recovery control that can
      // silently do nothing is worse than no control at all.
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('rc_service') ? 'restart_vpnc@@999@@dead' : '');
      final c = connected();
      await pump(tester, c, ssh);

      await tester.ensureVisible(find.byKey(const Key('settings_reboot_router')));
      await tester.tap(find.byKey(const Key('settings_reboot_router')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_reboot_confirm')));
      await tester.tap(find.byKey(const Key('settings_reboot_confirm')));
      await tester.pumpAndSettle();

      final cleared = ssh.commands.indexWhere((c) => c.contains('rc_service='));
      // One command, flush then reboot, so nothing can run between the two.
      final reboot = ssh.commands.indexOf('sync; reboot');
      expect(cleared, isNot(-1), reason: 'the ghost has to be cleared');
      expect(reboot, isNot(-1), reason: 'and the reboot still has to be sent');
      expect(cleared, lessThan(reboot));
      // ID-054: a count to 100 seconds replaces the one-line snackbar.
      expect(find.text('Rebooting the router'), findsOneWidget);
      // The router log records it too, but that log is on the device going down. The app log is
      // the one still readable while it comes back.
      expect(c.log.any((e) => e.message.contains('Router reboot requested')), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });

    // ID-054: a count to 100 seconds, one per cent a second, as the ASUS WebUI shows.
    testWidgets('counts one per cent a second, with no buttons', (tester) async {
      await pump(tester, connected(), RecordingSSHClient(responder: (_) => ''));
      await confirmReboot(tester);

      expect(percent(tester), '0%');
      final dialog = find.ancestor(of: find.text('Rebooting the router'), matching: find.byType(AlertDialog));
      expect(find.descendant(of: dialog, matching: find.byType(OutlinedButton)), findsNothing);
      expect(find.descendant(of: dialog, matching: find.byType(TextButton)), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(percent(tester), '1%');
      await tester.pump(const Duration(seconds: 9));
      expect(percent(tester), '10%');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });

    // The router is often back well before 100. It closes then - but only once it has gone down first, or a
    // check in the seconds before the reboot takes hold would close it at once.
    testWidgets('closes as soon as the router answers again, having gone down first', (tester) async {
      final c = connected();
      final replies = [true, false, true];
      var calls = 0;
      Future<bool> answers(String host, int port) async => replies[calls < replies.length ? calls++ : replies.length - 1];
      // A new boot id after the restart, as the kernel gives (ID-335).
      var bootReads = 0;
      await pump(
        tester,
        c,
        RecordingSSHClient(responder: (cmd) => cmd.contains('boot_id') ? (bootReads++ == 0 ? 'boot-before' : 'boot-after') : ''),
        answers: answers,
      );
      await confirmReboot(tester);

      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Rebooting the router'), findsOneWidget, reason: 'answering before it went down means nothing');
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Rebooting the router'), findsOneWidget, reason: 'down');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('Rebooting the router'), findsNothing);
      expect(c.log.last.message, endsWith('] The router restarted and answered again after 9 seconds.'));
      expect(c.log.last.isSuccess, isTrue);
    });

    // ID-335: one failed probe and one answer read as a reboot, whether or not the router restarted.
    testWidgets('a router that answers with the same boot id has not restarted, and is not called rebooted', (tester) async {
      final c = connected();
      final replies = [false, true];
      var calls = 0;
      Future<bool> answers(String host, int port) async => replies[calls < replies.length ? calls++ : replies.length - 1];
      await pump(tester, c, RecordingSSHClient(responder: (cmd) => cmd.contains('boot_id') ? 'same-boot' : ''), answers: answers);
      await confirmReboot(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(c.log.last.message, contains('it has not restarted'));
      expect(c.log.last.isWarning, isTrue);
    });

    // ID-707: past 100 seconds the app went quiet, so a reboot that took 130 s never had its time in the log.
    final start = DateTime(2026, 11, 25, 10);

    testWidgets('stops at 100 seconds and says the router has not answered, then keeps watching', (tester) async {
      var t = start;
      final c = connected();
      await pump(tester, c, RecordingSSHClient(responder: (_) => ''), now: () => t);
      await confirmReboot(tester);

      await tester.pump(const Duration(seconds: 99));
      expect(percent(tester), '99%');
      t = start.add(const Duration(seconds: 100));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Rebooting the router'), findsNothing);
      expect(c.log.last.message, contains('has not answered after 100 seconds'));
      expect(c.log.last.message, contains('keeps watching'));
      expect(c.log.last.isWarning, isTrue);
      // Let the watcher run out, so no timer is left pending: the clock is past its 10 minutes.
      t = start.add(const Duration(minutes: 11));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
    });

    testWidgets('a router that answers after the countdown has its real time logged', (tester) async {
      var t = start;
      var up = false;
      final c = connected();
      await pump(tester, c, RecordingSSHClient(responder: (_) => ''), answers: (_, _) async => up, now: () => t);
      await confirmReboot(tester);

      await tester.pump(const Duration(seconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Rebooting the router'), findsNothing);

      t = start.add(const Duration(seconds: 130));
      up = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      final line = c.log.where((e) => e.message.contains('The router answered again after 130 seconds.'));
      expect(line, hasLength(1), reason: c.log.map((e) => e.message).join(' | '));
      // Andrew, 2026-11-25: teal, not amber, and without "Whether it restarted could not be checked."
      expect(line.single.message, endsWith('The router answered again after 130 seconds.'), reason: 'nothing after it');
      expect(line.single.isSuccess, isTrue);
      expect(line.single.isWarning, isFalse);
    });

    testWidgets('a router that never answers is reported after 10 minutes, once', (tester) async {
      var t = start;
      final c = connected();
      await pump(tester, c, RecordingSSHClient(responder: (_) => ''), now: () => t);
      await confirmReboot(tester);

      await tester.pump(const Duration(seconds: 100));
      await tester.pumpAndSettle();
      t = start.add(const Duration(minutes: 10, seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();

      final still = c.log.where((e) => e.message.contains('still not answered 10 minutes after')).toList();
      expect(still, hasLength(1));
      expect(still.single.isWarning, isTrue);
    });

    testWidgets('the back key leaves it, and nothing more happens', (tester) async {
      final c = connected();
      await pump(tester, c, RecordingSSHClient(responder: (_) => ''));
      await confirmReboot(tester);
      await tester.pump(const Duration(seconds: 5));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Rebooting the router'), findsNothing);

      final logged = c.log.length;
      await tester.pump(const Duration(seconds: 120));
      expect(c.log, hasLength(logged), reason: 'the count stopped when it closed');
    });
  });

  // A user decision behind a visible warning. Stock only: Merlin has no such limit.
  group('maximum active VPNs', () {
    // Remembers a write, as the router does, so the read-back after it sees the new value (ID-338).
    RecordingSSHClient router({String tag = '', String current = '2'}) {
      var value = current;
      return RecordingSSHClient(
        responder: (cmd) {
          final set = RegExp(r'nvram set vpnc_max_conn=(\d+)').firstMatch(cmd);
          if (set != null) value = set.group(1)!;
          if (cmd.contains('3rd-party')) return tag;
          if (cmd.contains('nvram get vpnc_max_conn')) return value;
          return '';
        },
      );
    }

    Future<void> open(WidgetTester tester, RecordingSSHClient ssh) async {
      final c = SessionController(tickInterval: const Duration(hours: 1), routerPrefs: _MemoryRouterPrefs())
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        SessionScope(
          controller: c,
          child: MaterialApp(
            home: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_max_vpns')));
      await tester.tap(find.byKey(const Key('settings_max_vpns')));
      await tester.pumpAndSettle();
    }

    testWidgets('warns plainly, refuses a number outside 2 to 5, then writes and commits', (tester) async {
      final ssh = router(current: '2');
      await open(tester, ssh);

      expect(find.textContaining('The ASUS supported default is 2, changing this may stop your router from booting.'), findsOneWidget);
      expect(find.textContaining('every VPN on the router'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('max_vpns_field'))).controller!.text, '2');

      await tester.enterText(find.byKey(const Key('max_vpns_field')), '6');
      await tester.tap(find.byKey(const Key('max_vpns_save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a number from 2 to 5.'), findsOneWidget);
      expect(ssh.ran('nvram set vpnc_max_conn'), isFalse);

      await tester.enterText(find.byKey(const Key('max_vpns_field')), '5');
      await tester.tap(find.byKey(const Key('max_vpns_save')));
      await tester.pumpAndSettle();
      expect(ssh.ran('nvram set vpnc_max_conn=5'), isTrue);
      expect(ssh.ran('nvram commit'), isTrue);
    });

    testWidgets('on Merlin, which has no limit, it says so and writes nothing', (tester) async {
      final ssh = router(tag: 'merlin');
      await open(tester, ssh);

      expect(find.byKey(const Key('max_vpns_field')), findsNothing);
      expect(find.textContaining('Merlin has no limit on active VPNs'), findsOneWidget);
      expect(ssh.ran('nvram set vpnc_max_conn'), isFalse);
    });

    // ID-509: and App Review, with no router, is sent this way to the purchase (app-store/review_notes.md).
    testWidgets('a locked user meets the paywall before any question about the router', (tester) async {
      Entitlement.debugSetUnlocked(false);
      addTearDown(() => Entitlement.debugSetUnlocked(null));
      final ssh = router();
      await open(tester, ssh);

      expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
      expect(ssh.commands, isEmpty);
    });
  });

  // ID-356: the ping block, moved here from DEVICES. Stock's filter holds pings for the whole network or
  // not at all, so it is a choice, off by default, explained before it is made.
  group('SECURE STARTUP', () {
    // [applies] false: the router's filter never takes the ping block. [forced]: something else keeps it there.
    RecordingSSHClient router({
      bool blocked = false,
      String tag = '',
      bool pinned = true,
      bool applies = true,
      bool forced = false,
    }) {
      var on = blocked;
      // Whole commands only: the guard script the app writes contains these key names too.
      return RecordingSSHClient(
        responder: (cmd) {
          final c = cmd.trim();
          if (c == 'nvram set cfg_pia_wg_lw_icmp=1') on = true;
          if (c == 'nvram unset cfg_pia_wg_lw_icmp') on = false;
          if (c.contains('3rd-party')) return tag;
          if (c == 'nvram get cfg_pia_wg_lw_icmp') return on ? '1' : '';
          if (c == 'nvram get filter_lw_icmp_x') return forced || (on && pinned && applies) ? '8' : '';
          if (c == 'nvram get vpnc_dev_policy_list') return pinned ? '1>192.168.1.50>>5>' : '';
          return '';
        },
      );
    }

    Future<SessionController> open(WidgetTester tester, RecordingSSHClient ssh) async {
      addTearDown(resetRouterFirmware);
      final c = SessionController(tickInterval: const Duration(hours: 1), routerPrefs: _MemoryRouterPrefs())
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      addTearDown(c.dispose);
      await tester.pumpWidget(
        SessionScope(
          controller: c,
          child: MaterialApp(
            home: Scaffold(body: SettingsScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_secure_startup')));
      await tester.tap(find.byKey(const Key('settings_secure_startup')));
      await tester.pumpAndSettle();
      return c;
    }

    bool selected(WidgetTester tester, String key) =>
        tester.widget<Icon>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Icon))).icon ==
        Icons.radio_button_checked;

    bool saveEnabled(WidgetTester tester) =>
        tester.widget<OutlinedButton>(find.byKey(const Key('secure_startup_save'))).onPressed != null;

    testWidgets('says what it does under the button, with a shield', (tester) async {
      await _pumpSettings(tester);
      expect(find.text('SECURE STARTUP'), findsOneWidget);
      expect(find.text('Stops devices on a VPN leaking pings while the router starts.'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const Key('settings_secure_startup')), matching: find.byIcon(Icons.security_outlined)),
        findsOneWidget,
      );
    });

    testWidgets('is hidden once the router is known to be Merlin, whose kill switch covers it', (tester) async {
      useMerlin();
      await _pumpSettings(tester);
      expect(find.byKey(const Key('settings_secure_startup')), findsNothing);
    });

    testWidgets('opens on ALLOW, the default, explains both, and CANCEL changes nothing', (tester) async {
      final ssh = router();
      await open(tester, ssh);

      expect(find.text('Secure startup'), findsOneWidget);
      expect(selected(tester, 'secure_startup_allow'), isTrue);
      expect(selected(tester, 'secure_startup_block'), isFalse);
      expect(find.text('ALLOW pings (default)'), findsOneWidget);
      final text = tester.widget<RichText>(
        find.descendant(of: find.byKey(const Key('secure_startup_text')), matching: find.byType(RichText)),
      );
      final plain = text.text.toPlainText();
      expect(plain, contains('for a few seconds while the router starts'));
      // ID-368: a change of DNS servers opens no gap since ID-364; a reset of the router's network does.
      expect(plain, contains('about half a minute after its network resets'));
      expect(plain, isNot(contains('DNS servers')));
      expect(plain, contains('showing your real internet address'));
      // What blocking costs is the one part in red.
      const cost = 'devices not on a VPN can never ping anything on the Internet.';
      expect(plain, contains('Block: closes that gap, but $cost'));
      final spans = <TextSpan>[];
      text.text.visitChildren((span) {
        if (span is TextSpan && span.text == cost) spans.add(span);
        return true;
      });
      expect(spans.single.style?.color, kError);
      expect(spans.single.style?.fontWeight, FontWeight.bold);
      expect(saveEnabled(tester), isFalse, reason: 'nothing to save until the other option is picked');

      await tester.tap(find.byKey(const Key('secure_startup_block')));
      await tester.pumpAndSettle();
      expect(saveEnabled(tester), isTrue);
      await tester.tap(find.byKey(const Key('secure_startup_cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Secure startup'), findsNothing);
      expect(ssh.ran('nvram set cfg_pia_wg_lw_icmp'), isFalse);
      expect(ssh.ran('nvram unset cfg_pia_wg_lw_icmp'), isFalse);
    });

    testWidgets('BLOCK writes the setting, runs the guard at once and says what the router holds', (tester) async {
      final ssh = router();
      final c = await open(tester, ssh);
      await tester.tap(find.byKey(const Key('secure_startup_block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('secure_startup_save')));
      await tester.pumpAndSettle();

      final set = ssh.commands.indexOf('nvram set cfg_pia_wg_lw_icmp=1');
      expect(set, greaterThan(-1));
      expect(ssh.commands.indexOf('nvram commit', set), greaterThan(set));
      expect(
        ssh.commands.skip(set).any((x) => x == "'/jffs/cfg-pia-wg/guard.sh'"),
        isTrue,
        reason: "applied now, not at the router's next event",
      );
      expect(c.log.last.message, contains("Secure startup on: devices not on a VPN can't ping the Internet."));
    });

    testWidgets('BLOCK with no device on a VPN is saved for later, and says so', (tester) async {
      final ssh = router(pinned: false);
      final c = await open(tester, ssh);
      await tester.tap(find.byKey(const Key('secure_startup_block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('secure_startup_save')));
      await tester.pumpAndSettle();
      expect(c.log.last.message, endsWith('Secure startup saved. Pings will be blocked once a device is assigned to a VPN.'));
    });

    testWidgets('opens on BLOCK when the router has it, and ALLOW unsets it', (tester) async {
      final ssh = router(blocked: true);
      final c = await open(tester, ssh);
      expect(selected(tester, 'secure_startup_block'), isTrue);
      await tester.tap(find.byKey(const Key('secure_startup_allow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('secure_startup_save')));
      await tester.pumpAndSettle();
      expect(ssh.commands, contains('nvram unset cfg_pia_wg_lw_icmp'));
      expect(c.log.last.message, endsWith('Secure startup off: every device can ping the Internet again.'));
    });

    // ID-368: an outcome that isn't what was asked is a popup to dismiss, not a snackbar gone in four seconds.
    testWidgets("BLOCK the router hasn't applied yet is a Warning popup that says when it will be", (tester) async {
      final ssh = router(applies: false);
      final c = await open(tester, ssh);
      await tester.tap(find.byKey(const Key('secure_startup_block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('secure_startup_save')));
      await tester.pumpAndSettle();
      expect(find.text('Warning'), findsOneWidget);
      expect(find.textContaining('Secure startup is saved but not active yet.'), findsOneWidget);
      expect(find.textContaining('when a tunnel next starts or stops, or the router restarts'), findsOneWidget);
      expect(find.textContaining('every minute'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(c.log.last.isWarning, isTrue);
      expect(c.log.last.isError, isFalse);
      await tester.tap(find.byKey(const Key('error_ok')));
      await tester.pumpAndSettle();
      expect(find.text('Warning'), findsNothing);
    });

    testWidgets('ALLOW while something else still blocks pings is a Warning popup too', (tester) async {
      final ssh = router(blocked: true, forced: true);
      final c = await open(tester, ssh);
      await tester.tap(find.byKey(const Key('secure_startup_allow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('secure_startup_save')));
      await tester.pumpAndSettle();
      expect(find.text('Warning'), findsOneWidget);
      expect(find.textContaining('the router still blocks pings'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(c.log.last.isWarning, isTrue);
    });

    testWidgets('what was asked is a snackbar, not a popup', (tester) async {
      await open(tester, router());
      await tester.tap(find.byKey(const Key('secure_startup_block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('secure_startup_save')));
      await tester.pump();
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Warning'), findsNothing);
    });

    testWidgets('on Merlin it says the kill switch covers this, and writes nothing', (tester) async {
      final ssh = router(tag: 'merlin');
      await open(tester, ssh);
      expect(find.text('Secure startup'), findsNothing);
      expect(find.textContaining("On Merlin, each VPN's own kill switch does this while it's on."), findsOneWidget);
      expect(ssh.ran('cfg_pia_wg_lw_icmp'), isFalse);
    });

    // ID-992: saving writes to the router, so it is paid in both directions; reading stays free.
    for (final (blocked, pick) in [(false, 'secure_startup_block'), (true, 'secure_startup_allow')]) {
      testWidgets('without the unlock it reads, and SAVE after $pick meets the paywall and writes nothing', (tester) async {
        Entitlement.debugSetUnlocked(false);
        addTearDown(() => Entitlement.debugSetUnlocked(null));
        final ssh = router(blocked: blocked);
        final c = await open(tester, ssh);
        expect(find.byKey(const Key('paywall_buy')), findsNothing, reason: 'reading is free');
        expect(selected(tester, blocked ? 'secure_startup_block' : 'secure_startup_allow'), isTrue);

        await tester.tap(find.byKey(Key(pick)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('secure_startup_save')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
        expect(c.log.map((e) => e.message).join('\n'), contains('Paywall shown for settings SECURE STARTUP.'));
        expect(ssh.ran('nvram set cfg_pia_wg_lw_icmp'), isFalse);
        expect(ssh.ran('nvram unset cfg_pia_wg_lw_icmp'), isFalse);
      });
    }
  });

  // ID-046, reported: after logging in on a SETTINGS prompt, MAX ACTIVE VPNS asked for the login again, every
  // time. The credentials were stored but the session was never marked connected, and a session that has not
  // connected is not reused.
  group('a login on SETTINGS is kept for the session', () {
    Future<SessionController> pumpFresh(WidgetTester tester, RecordingSSHClient ssh, {bool unreachable = false}) async {
      final c = SessionController(tickInterval: const Duration(hours: 1), routerPrefs: _MemoryRouterPrefs());
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(
                testClientFactory: (_, _, _) async => unreachable ? throw Exception('Connection refused') : ssh,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return c;
    }

    Future<void> logIn(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_cert')));
      await tester.tap(find.byKey(const Key('settings_del_pia_cert')));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Router IP'), '192.168.1.1');
      await tester.enterText(find.widgetWithText(TextFormField, 'SSH Username'), 'admin');
      await tester.enterText(find.widgetWithText(TextFormField, 'SSH Password'), 'pw');
      await tester.tap(find.byKey(const Key('about_ssh_continue')));
      await tester.pumpAndSettle();
    }

    Future<void> logInAndDeleteCert(WidgetTester tester) async {
      await logIn(tester);
      await tester.ensureVisible(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.tap(find.byKey(const Key('settings_del_cert_confirm')));
      await tester.pumpAndSettle();
    }

    testWidgets('one login covers the next action, as it does everywhere else', (tester) async {
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('pia_ca') ? 'DELETED' : '');
      final c = await pumpFresh(tester, ssh);
      await logInAndDeleteCert(tester);
      expect(c.routerConnected, isTrue);
      expect(c.canReuseRouterSession, isTrue);

      // The action from the report.
      await tester.ensureVisible(find.byKey(const Key('settings_max_vpns')));
      await tester.tap(find.byKey(const Key('settings_max_vpns')));
      await tester.pumpAndSettle();
      expect(find.byType(SshCredsDialog), findsNothing);
      expect(ssh.ran('nvram get 3rd-party'), isTrue, reason: 'it went straight to the router');
    });

    testWidgets('a login that never reached the router is not kept as connected', (tester) async {
      final c = await pumpFresh(tester, RecordingSSHClient(), unreachable: true);
      await logIn(tester);
      // ID-155: the login is checked before the dialog closes, so it stays open with the reason.
      expect(find.byType(SshCredsDialog), findsOneWidget);

      // ID-108: the screen says the plain thing, the log keeps the raw exception.
      expect(find.textContaining('Could not connect to the router at 192.168.1.1'), findsOneWidget);
      expect(c.log.any((e) => e.message.contains('Connection refused')), isTrue);
      expect(c.routerConnected, isFalse);
      expect(c.canReuseRouterSession, isFalse, reason: 'the next action asks again');
      expect(c.routerIp, '192.168.1.1', reason: 'but prefilled with what was typed');
    });
  });

  // Every SETTINGS action says what happened in the app log: what it did, that there was nothing to do, or the
  // error. The ones that act on the router also leave a line in its own log.
  group('every action leaves a line in the logs', () {
    SessionController connected() => SessionController(tickInterval: const Duration(hours: 1), routerPrefs: _MemoryRouterPrefs())
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;

    Future<void> pump(
      WidgetTester tester,
      SessionController c,
      RecordingSSHClient ssh, {
      Future<bool> Function()? restore,
    }) async {
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(testClientFactory: (_, _, _) async => ssh, testRestore: restore),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    bool logged(SessionController c, String text, {bool error = false}) =>
        c.log.any((e) => e.message.contains(text) && e.isError == error);

    testWidgets('REMOVE CACHED PIA CERT: the app log and the router log', (tester) async {
      final c = connected();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('pia_ca') ? 'DELETED' : '');
      await pump(tester, c, ssh);
      await tap(tester, 'settings_del_pia_cert');
      await tap(tester, 'settings_del_cert_confirm');

      expect(logged(c, 'Deleted cached PIA certificate'), isTrue);
      expect(ssh.commands.any((cmd) => cmd.contains('logger -t $kWatchdogLogTag') && cmd.contains('PIA certificate')), isTrue);
    });

    testWidgets('a failure reaches the app log as an error', (tester) async {
      final c = connected();
      await pump(tester, c, RecordingSSHClient(throwOn: ['pia_ca']));
      await tap(tester, 'settings_del_pia_cert');
      await tap(tester, 'settings_del_cert_confirm');

      expect(logged(c, 'Could not delete the cached certificate', error: true), isTrue);
    });

    // Remembers a write, as the router does, so the read-back after it sees the new value (ID-338).
    RecordingSSHClient router({String tag = '', String current = '2'}) {
      var value = current;
      return RecordingSSHClient(
        responder: (cmd) {
          final set = RegExp(r'nvram set vpnc_max_conn=(\d+)').firstMatch(cmd);
          if (set != null) value = set.group(1)!;
          if (cmd.contains('3rd-party')) return tag;
          if (cmd.contains('nvram get vpnc_max_conn')) return value;
          return '';
        },
      );
    }

    testWidgets('MAX ACTIVE VPNS: a new limit in both logs', (tester) async {
      final c = connected();
      final ssh = router();
      await pump(tester, c, ssh);
      await tap(tester, 'settings_max_vpns');
      await tester.enterText(find.byKey(const Key('max_vpns_field')), '3');
      await tap(tester, 'max_vpns_save');

      expect(logged(c, 'Maximum active VPNs set to 3.'), isTrue);
      expect(ssh.commands.any((cmd) => cmd.contains('logger -t') && cmd.contains('Maximum active VPNs set to 3')), isTrue);
    });

    testWidgets('MAX ACTIVE VPNS: the same number again is logged as unchanged, and writes nothing', (tester) async {
      final c = connected();
      final ssh = router(current: '2');
      await pump(tester, c, ssh);
      await tap(tester, 'settings_max_vpns');
      await tap(tester, 'max_vpns_save');

      expect(logged(c, 'Maximum active VPNs left at 2, unchanged.'), isTrue);
      expect(ssh.ran('nvram set vpnc_max_conn'), isFalse);
    });

    testWidgets('MAX ACTIVE VPNS: nothing to change on Merlin, and it says so in the log', (tester) async {
      final c = connected();
      await pump(tester, c, router(tag: 'merlin'));
      await tap(tester, 'settings_max_vpns');

      expect(logged(c, 'Merlin has no limit on active VPNs'), isTrue);
    });

    // ID-047: RESTORE PURCHASE wrote nothing to the app log, where the paywall's restore logs every
    // outcome. ID-091: and it said "Purchase restored" whatever had happened, including when the app
    // was already unlocked and nothing had changed at all.
    for (final (name, wasUnlocked, restore, expected, success, error) in [
      ('a purchase found', false, () async => true, 'Purchase restored', true, false),
      ('the app was already unlocked', true, () async => true, 'already unlocked', false, false),
      ('no purchase', false, () async => false, 'No purchase found', false, false),
      ('the store unreachable', false, () async => throw Exception('offline'), 'Could not reach the store', false, true),
    ]) {
      testWidgets('RESTORE PURCHASE logs that it started, and $name', (tester) async {
        final c = connected()..setUnlocked(wasUnlocked);
        await pump(tester, c, RecordingSSHClient(), restore: restore);
        await tap(tester, 'settings_restore_purchase');

        expect(logged(c, 'Restore started.'), isTrue);
        final outcome = c.log.lastWhere((e) => e.message.contains(expected));
        expect(outcome.isSuccess, success);
        expect(outcome.isError, error);
      });
    }

    // ID-091: a store that cannot be reached is the one outcome that needs an answer, so it is a
    // popup rather than a snack bar - with the store's own wording kept in the log behind it.
    testWidgets('RESTORE PURCHASE shows a popup when the store cannot be reached', (tester) async {
      final c = connected();
      await pump(tester, c, RecordingSSHClient(), restore: () async => throw Exception('offline'));
      await tap(tester, 'settings_restore_purchase');

      expect(find.textContaining('Could not check your purchase with Google Play'), findsOneWidget);
      expect(logged(c, 'Could not reach the store', error: true), isTrue, reason: 'the detail is in the log');
    });
  });

  // ID-376: GENERATE and REMOVE both reach the router now (ID-376 slice 4) - the same credential
  // flow every other action on this screen uses - and only touch the phone's secure storage once
  // the router side has succeeded. Each test gets its own empty in-memory secure store, the way
  // widget_key_test.dart exercises WidgetKeyStore itself.
  group('HOME SCREEN WIDGET KEY', () {
    late Map<String, String> backing;
    late WidgetKeyStore store;

    late Map<String, Object?> shown;
    var redraws = 0;

    setUp(() {
      backing = {};
      FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(backing);
      store = WidgetKeyStore();
      redraws = 0;
      shown = _widgetStorage(onRedraw: () => redraws++);
    });

    void showStatus() => shown.addAll(_oneTunnelShown());

    SessionController connected() => SessionController(tickInterval: const Duration(hours: 1))
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;

    // WorkManager needs a device, so the schedule calls are counted rather than made.
    var scheduled = 0, cancelled = 0;

    setUp(() {
      scheduled = 0;
      cancelled = 0;
    });

    Future<void> openDialog(WidgetTester tester,
        {SessionController? controller, RecordingSSHClient? ssh, Future<bool> Function()? batteryOptimised}) async {
      final c = controller ?? connected();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: c,
            child: Scaffold(
              body: SettingsScreen(
                testWidgetKeyStore: store,
                testClientFactory: (_, _, _) async => ssh ?? RecordingSSHClient(responder: (_) => ''),
                testScheduleRefresh: () async => scheduled++,
                testCancelRefresh: () async => cancelled++,
                testBatteryOptimised: batteryOptimised ?? () async => false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_widget_key')));
      await tester.tap(find.byKey(const Key('settings_widget_key')));
      await tester.pumpAndSettle();
    }

    // ID-1087: a password store that refused left the popup spinning for ever, or GENERATE never finishing.
    OutlinedButton button(WidgetTester tester, String key) => tester.widget<OutlinedButton>(find.byKey(Key(key)));

    testWidgets('a store that cannot be read says why, keeps REMOVE and turns GENERATE off', (tester) async {
      store = _RefusingStore(reading: true);
      await openDialog(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      final status = tester.widget<Text>(find.byKey(const Key('widget_key_status')));
      expect(status.data, startsWith('Widget key: '));
      expect(status.data, contains('entitlement'));
      expect(status.style?.color, kWarn);
      expect(button(tester, 'widget_key_generate').onPressed, isNull);
      expect(button(tester, 'widget_key_remove').onPressed, isNotNull);
      expect(find.byKey(const Key('widget_key_close')), findsOneWidget);
    });

    testWidgets('a key that cannot be saved ends GENERATE with the reason, and the buttons work again', (tester) async {
      store = _RefusingStore(saving: true);
      await openDialog(tester, ssh: FakeKeysRouter('').client);
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data, 'Not set up.');
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_note'))).data, contains('entitlement'));
      expect(button(tester, 'widget_key_generate').onPressed, isNotNull);
      expect(button(tester, 'widget_key_remove').onPressed, isNotNull);
      expect(scheduled, 0);
    });

    // ID-1187: a GENERATE that failed said "Not set up." though the earlier key was still on the phone and the router.
    testWidgets('a GENERATE that fails leaves the earlier key shown as set up', (tester) async {
      await WidgetKeyStore().save(generateWidgetKeyPair().seed);
      store = _RefusingStore(saving: true);
      await openDialog(tester, ssh: FakeKeysRouter('').client);
      final before = tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data;
      expect(before, isNot('Not set up.'));
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('widget_key_note'))).data, contains('entitlement'));
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data, before);
    });

    testWidgets('a copy that cannot be deleted still ends REMOVE, and the app log says so', (tester) async {
      store = _RefusingStore(removing: true);
      showStatus();
      final c = connected();
      final key = widgetKeyLine(generateWidgetKeyPair().publicKeyBytes, comment: widgetKeyComment(deviceName: 'iPhone'));
      await openDialog(tester, controller: c, ssh: FakeKeysRouter(key).client);
      await tester.tap(find.byKey(const Key('widget_key_remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget_key_remove_confirm')));
      await tester.pumpAndSettle();

      expect(button(tester, 'widget_key_remove').onPressed, isNotNull);
      expect(c.log.map((e) => e.message).join('\n'), contains("this phone's copy could not be cleared"));
      expect('$shown', isNot(contains('Oslo')), reason: 'the last status goes whatever became of the key');
    });

    // ID-407: all three, always - REMOVE has to be there for a phone whose own key was lost with its
    // storage, which is just when leftovers on the router stop GENERATE working.
    testWidgets('with no key yet, the dialog says so and offers CLOSE, REMOVE and GENERATE', (tester) async {
      await openDialog(tester);

      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data, 'Not set up.');
      for (final k in ['widget_key_close', 'widget_key_remove', 'widget_key_generate']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.byKey(const Key('widget_key_help')), findsOneWidget);
    });

    // ID-533: the state stands out from the help, with a line under it, and the button names in the help
    // are the colours of their buttons.
    testWidgets('the status is periwinkle with a line under it, and REMOVE and GENERATE in the help match their buttons',
        (tester) async {
      await openDialog(tester);
      // ID-538: the colour of the row that opened it, periwinkle, so it is neither the teal nor the white around it.
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).style?.color, const Color(0xFF8B9CFC));
      expect(kSettingsRowColours['settings_widget_key'], const Color(0xFF8B9CFC));
      expect(find.byKey(const Key('widget_key_status_rule')), findsOneWidget);
      final help = tester.widget<Text>(find.byKey(const Key('widget_key_help'))).textSpan! as TextSpan;
      final coloured = {
        for (final c in help.children!.cast<TextSpan>().where((c) => c.style?.color != null)) c.text: c.style!.color,
      };
      expect(coloured, {'GENERATE': kHighlight, 'REMOVE': kError});
      expect(help.toPlainText(), kWidgetKeyHelp);
    });

    // ID-521: with optimisation on, Android may hold back the widget's refresh until the app is open.
    testWidgets('with battery optimisation on, the dialog says so and offers BATTERY SETTINGS', (tester) async {
      await openDialog(tester, batteryOptimised: () async => true);
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_battery_text'))).data, kBatteryOptimisedText);
      expect(find.byKey(const Key('widget_key_battery')), findsOneWidget);
    });

    testWidgets('with battery optimisation off, there is no warning and no button', (tester) async {
      await openDialog(tester);
      expect(find.byKey(const Key('widget_key_battery_text')), findsNothing);
      expect(find.byKey(const Key('widget_key_battery')), findsNothing);
    });

    testWidgets('back from the settings with optimisation off, the warning goes', (tester) async {
      var optimised = true;
      await openDialog(tester, batteryOptimised: () async => optimised);
      expect(find.byKey(const Key('widget_key_battery_text')), findsOneWidget);

      optimised = false;
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
          AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('widget_key_battery_text')), findsNothing);
    });

    // ID-537: on an iPhone the three buttons were one row 25 pixels wider than the dialog, and GENERATE was
    // cut off. They wrap instead, and each stays whole inside the dialog.
    testWidgets('on a phone-width screen the buttons fit inside the dialog, none cut off', (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openDialog(tester);
      expect(tester.takeException(), isNull);
      final dialog = tester.getRect(find.byType(Dialog));
      for (final k in ['widget_key_close', 'widget_key_remove', 'widget_key_generate']) {
        final r = tester.getRect(find.byKey(Key(k)));
        expect(r.left >= dialog.left && r.right <= dialog.right, isTrue, reason: '$k at $r, dialog $dialog');
      }
    });

    testWidgets('GENERATE installs on the router, reads it back, then saves on the phone', (tester) async {
      final r = FakeKeysRouter('');
      final c = connected();
      await openDialog(tester, controller: c, ssh: r.client);
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(await store.exists(), isTrue);
      expect(widgetKeyLineCount(r.nv), 1);
      // ID-940: the line says what kind of device made it, and when.
      expect(r.nv.trim(), matches(RegExp(r' cfg-pia-wg-widget android \d{4}-\d\d-\d\d$')));
      expect(r.nv.trim().length, lessThan(250), reason: "the web interface's box takes 2,999 characters (ID-467)");
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data, contains('saved on this device'));
      expect(find.byKey(const Key('widget_key_note')), findsNothing, reason: 'the top line has said it');
      // ID-616: the install is in the app log, once, and in the router's.
      expect(c.log.where((e) => e.message.endsWith('Widget key: installed on the router; 1 widget key there now')), hasLength(1));
      expect(r.client.commands.where((cmd) => cmd.startsWith('logger -t ') && cmd.contains('installed on the router; 1 widget key there now')), hasLength(1));
    });

    // The first refresh used to start before the new key was saved, so it used the old one, which the
    // same write had taken off the router, and the widget said it could not reach the router.
    testWidgets('the first refresh after GENERATE runs with the new key, not the one it replaced', (tester) async {
      await store.save(generateWidgetKeyPair().seed);
      final old = await store.read();
      List<int>? atRefresh;
      final c = connected();
      addTearDown(c.dispose);
      await tester.pumpWidget(MaterialApp(
        home: SessionScope(
          controller: c,
          child: Scaffold(
            body: SettingsScreen(
              testWidgetKeyStore: store,
              testClientFactory: (_, _, _) async => FakeKeysRouter('').client,
              testScheduleRefresh: () async => atRefresh = await store.read(),
              testCancelRefresh: () async {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_widget_key')));
      await tester.tap(find.byKey(const Key('settings_widget_key')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(atRefresh, isNotNull, reason: 'a refresh was started');
      expect(atRefresh, isNot(old), reason: 'not with the key GENERATE replaced');
      expect(atRefresh, await store.read(), reason: 'with the key now saved');
    });

    // ID-990: GENERATE writes to the router, so it is paid; the dialog still reads and REMOVE is free.
    testWidgets('without the unlock GENERATE meets the paywall before the router, and saves nothing', (tester) async {
      Entitlement.debugSetUnlocked(false);
      addTearDown(() => Entitlement.debugSetUnlocked(null));
      final r = FakeKeysRouter('');
      final c = connected();
      await openDialog(tester, controller: c, ssh: r.client);
      expect(find.byKey(const Key('widget_key_status')), findsOneWidget);

      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('paywall_pitch_card')).hitTestable(), findsOneWidget, reason: 'on top of the popup');
      expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
      expect(c.log.map((e) => e.message).join('\n'), contains('Paywall shown for settings HOME SCREEN WIDGET KEY GENERATE.'));
      expect(r.client.commands, isEmpty);
      expect(await store.exists(), isFalse);
      expect(scheduled, 0);
    });

    testWidgets('without the unlock REMOVE still works', (tester) async {
      Entitlement.debugSetUnlocked(false);
      addTearDown(() => Entitlement.debugSetUnlocked(null));
      final r = FakeKeysRouter('');
      await openDialog(tester, ssh: r.client);
      await tester.tap(find.byKey(const Key('widget_key_remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget_key_remove_confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paywall_buy')), findsNothing);
      expect(r.client.commands, isNotEmpty);
    });

    // ID-991: the key is labelled with the name the phone gives, said once, at the top, and kept out of both logs.
    testWidgets("the top names the key GENERATE will write, then the key it wrote, with no second message", (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          buildInfoChannel, (call) async => call.method == kGetDeviceNameMethod ? 'Kitchen tablet' : null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(buildInfoChannel, null));
      final r = FakeKeysRouter('');
      final c = connected();
      await openDialog(tester, controller: c, ssh: r.client);
      String status() => tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data!;
      final next = tester.widget<Text>(find.byKey(const Key('widget_key_label'))).textSpan! as TextSpan;
      expect(status(), 'Not set up.');
      expect(next.toPlainText(), 'GENERATE names it "Kitchen tablet".');
      // ID-533: a button's name in this popup is in the button's colour.
      expect(next.children!.cast<TextSpan>().firstWhere((x) => x.text == 'GENERATE').style?.color, kHighlight);
      expect(tester.getTopLeft(find.byKey(const Key('widget_key_label'))).dy,
          lessThan(tester.getTopLeft(find.byKey(const Key('widget_key_status_rule'))).dy), reason: 'above the line');

      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(status(), 'Key "Kitchen tablet" is saved on this device and your router.');
      expect(find.byKey(const Key('widget_key_label')), findsNothing);
      expect(find.byKey(const Key('widget_key_note')), findsNothing);
      expect(await store.readLabel(), 'Kitchen tablet');
      expect(r.nv.trim(), endsWith(' cfg-pia-wg-widget Kitchen tablet'));
      expect(c.log.map((e) => e.message).join('\n'), isNot(contains('Kitchen tablet')));
      expect(r.client.commands.where((cmd) => cmd.startsWith('logger ') && cmd.contains('Kitchen tablet')), isEmpty);
    });

    // A key made before its name was kept has none to show, and today's device name might not be what it carries.
    testWidgets('a key with no saved name is not given one', (tester) async {
      await store.save(generateWidgetKeyPair().seed);
      await openDialog(tester);
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data, 'Key saved on this device and your router.');
      expect(find.byKey(const Key('widget_key_label')), findsNothing);
    });

    testWidgets('GENERATE remembers the login it installed under, and starts the periodic refresh', (tester) async {
      await openDialog(tester, ssh: FakeKeysRouter('').client);
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      // Without the login the key cannot be used at all - see WidgetKeyStore's header.
      expect(await store.readLogin(), 'admin');
      expect(scheduled, 1);
      expect(cancelled, 0);
    });

    testWidgets("GENERATE on a phone that has a key replaces that key's line", (tester) async {
      final old = generateWidgetKeyPair();
      await store.save(old.seed);
      final r = FakeKeysRouter(openSshPublicKeyLine(old.publicKeyBytes, restriction: 'command="x"', comment: kWidgetKeyComment));
      await openDialog(tester, ssh: r.client);
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(widgetKeyLineCount(r.nv), 1);
      expect(r.nv, isNot(contains(widgetKeyBlob(old.publicKeyBytes))));
    });

    // ID-407: "Not installed: SSHStateError(SSH connection closed)" told nobody anything.
    testWidgets('a router that drops the connection is said plainly, and nothing is kept on the phone', (tester) async {
      await openDialog(tester, ssh: RecordingSSHClient(throwOn: const ['nvram get sshd_authkeys']));
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(await store.exists(), isFalse);
      expect(await store.readLogin(), isNull);
      expect(scheduled, 0);
      final note = tester.widget<Text>(find.byKey(const Key('widget_key_note'))).data!;
      expect(note, startsWith('Not installed: '));
      expect(note, isNot(contains('SSHStateError')));
      expect(note, contains('nothing was saved on this phone'));
    });

    // Since ID-467 the read script is written first, so a router that keeps nothing fails there.
    testWidgets('a router that did not keep the key or its script is said plainly, and nothing is kept on the phone',
        (tester) async {
      await openDialog(tester, ssh: FakeKeysRouter('', keeps: false).client);
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();

      expect(await store.exists(), isFalse);
      final note = tester.widget<Text>(find.byKey(const Key('widget_key_note'))).data;
      expect(note, contains("The router didn't keep the widget's read script"));
      expect(note, contains('nothing was saved on this phone'));
    });

    testWidgets('an existing key says so on opening', (tester) async {
      await store.save(generateWidgetKeyPair().seed);
      await openDialog(tester);

      expect(tester.widget<Text>(find.byKey(const Key('widget_key_status'))).data, contains('saved on this device'));
    });

    // ID-407: REMOVE takes every widget key, any device's and leftovers alike, after asking.
    testWidgets("REMOVE asks first, then takes every widget key off the router, keeping the user's own", (tester) async {
      final pair = generateWidgetKeyPair();
      await store.save(pair.seed);
      String line(WidgetKeyPair p) => openSshPublicKeyLine(p.publicKeyBytes, restriction: 'command="x"', comment: kWidgetKeyComment);
      const own = 'ssh-ed25519 AAAAOWN andrew@laptop';
      final r = FakeKeysRouter('$own\n${line(pair)}\n${line(generateWidgetKeyPair())}\n${line(generateWidgetKeyPair())}');
      final c = connected();
      showStatus();
      expect('$shown', allOf(contains('Oslo'), contains('TABLET')), reason: 'there is something to delete');
      await openDialog(tester, controller: c, ssh: r.client);
      await tester.tap(find.byKey(const Key('widget_key_remove')));
      await tester.pumpAndSettle();
      expect(find.text('Remove every widget key?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('widget_key_remove_confirm')));
      await tester.pumpAndSettle();

      expect(r.nv, own);
      expect(r.live, own);
      expect(await store.exists(), isFalse);
      expect(await store.readLogin(), isNull, reason: 'the login goes with the key, not without it');
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_note'))).data,
          "Every widget key removed from your router, and this phone's key deleted.");
      // ID-616: the removal is in the app log, once, and in the router's.
      expect(c.log.where((e) => e.message.endsWith('Widget key: removed 3 widget keys from the router')), hasLength(1));
      expect(r.client.commands.where((cmd) => cmd.startsWith('logger -t ') && cmd.contains('removed 3 widget keys from the router')), hasLength(1));
      expect(cancelled, 1, reason: 'a job that can no longer log in should not keep waking the phone');
      // ID-1270: the last status went with it, and the widget was redrawn to say so.
      expect(shown.keys.toSet(), {'badge', 'compact_badge_text', 'refresh_label'});
      expect(shown['compact_badge_text'], 'Not checked');
      expect(redraws, 2, reason: 'both widgets');
    });

    testWidgets('REMOVE works on a phone with no key of its own, which is when leftovers block GENERATE', (tester) async {
      String line() => openSshPublicKeyLine(generateWidgetKeyPair().publicKeyBytes, restriction: 'command="x"', comment: kWidgetKeyComment);
      final r = FakeKeysRouter([line(), line(), line(), line(), line()].join('\n'));
      await openDialog(tester, ssh: r.client);
      await tester.tap(find.byKey(const Key('widget_key_remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget_key_remove_confirm')));
      await tester.pumpAndSettle();

      expect(widgetKeyLineCount(r.nv), 0);
      await tester.tap(find.byKey(const Key('widget_key_generate')));
      await tester.pumpAndSettle();
      expect(widgetKeyLineCount(r.nv), 1);
      expect(await store.exists(), isTrue);
    });

    testWidgets('CANCEL at the question removes nothing', (tester) async {
      await store.save(generateWidgetKeyPair().seed);
      final r = FakeKeysRouter('ssh-ed25519 AAAA cfg-pia-wg-widget');
      await openDialog(tester, ssh: r.client);
      await tester.tap(find.byKey(const Key('widget_key_remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget_key_remove_cancel')));
      await tester.pumpAndSettle();

      expect(r.client.commands, isEmpty);
      expect(await store.exists(), isTrue);
    });

    testWidgets('REMOVE leaves the phone untouched if the router side fails', (tester) async {
      await store.save(generateWidgetKeyPair().seed);
      showStatus();
      await openDialog(tester, ssh: RecordingSSHClient(throwOn: const ['nvram get sshd_authkeys']));
      await tester.tap(find.byKey(const Key('widget_key_remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget_key_remove_confirm')));
      await tester.pumpAndSettle();

      expect(await store.exists(), isTrue);
      expect(tester.widget<Text>(find.byKey(const Key('widget_key_note'))).data, contains('Not removed'));
      expect('$shown', contains('Oslo'), reason: 'the widget still works, so it keeps its reading');
    });

    testWidgets('CLOSE dismisses without changing anything', (tester) async {
      await openDialog(tester);
      await tester.tap(find.byKey(const Key('widget_key_close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('widget_key_status')), findsNothing);
      expect(await store.exists(), isFalse);
    });
  });

  // ID-325: the last server list that passed PIA's signature check, on the router and on this phone.
  group('REMOVE CACHED PIA SERVERS', () {
    Future<void> pump(WidgetTester tester, RecordingSSHClient ssh, ServerListStore store, {SessionController? c}) async {
      final controller =
          c ??
          (SessionController(tickInterval: const Duration(hours: 1))
            ..routerIp = '192.168.1.1'
            ..sshUsername = 'admin'
            ..sshPassword = 'pw'
            ..routerConnected = true);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SessionScope(
            controller: controller,
            child: Scaffold(
              body: SettingsScreen(testClientFactory: (_, _, _) async => ssh, testServerListStore: store),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings_del_pia_servers')));
      await tester.tap(find.byKey(const Key('settings_del_pia_servers')));
      await tester.pumpAndSettle();
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('settings_del_servers_confirm')));
      await tester.tap(find.byKey(const Key('settings_del_servers_confirm')));
      await tester.pumpAndSettle();
    }

    testWidgets('the row says what it removes', (tester) async {
      await _pumpSettings(tester);
      expect(find.text('REMOVE CACHED PIA SERVERS'), findsOneWidget);
      expect(find.textContaining("PIA's last verified server list from your router and this device."), findsOneWidget);
    });

    testWidgets('CANCEL leaves both copies alone', (tester) async {
      final ssh = RecordingSSHClient();
      final store = _MemoryServerListStore(held: true);
      await pump(tester, ssh, store);
      expect(find.textContaining("Until a new list passes PIA's check, there's no earlier one to fall back on."), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings_del_servers_cancel')));
      await tester.pumpAndSettle();
      expect(ssh.commands, isEmpty);
      expect(store.held, isTrue);
    });

    testWidgets('DELETE removes the router copy and the phone copy, and says so', (tester) async {
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains(kPiaServerListPath) ? 'DELETED' : '');
      final store = _MemoryServerListStore(held: true);
      final c = SessionController(tickInterval: const Duration(hours: 1))
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
      await pump(tester, ssh, store, c: c);
      await confirm(tester);

      expect(ssh.ran(kPiaServerListPath), isTrue);
      expect(ssh.ran(kPiaServerListDatePath), isTrue, reason: 'its date goes with it');
      expect(store.held, isFalse);
      expect(find.text("Cached PIA server list deleted from the router. This phone's copy deleted."), findsOneWidget);
      expect(c.log.any((e) => e.message.contains('Deleted the cached PIA server list')), isTrue);
      expect(c.log.any((e) => e.message.contains("Deleted this phone's cached PIA server list")), isTrue);
    });

    testWidgets('says so when there was nothing on either', (tester) async {
      await pump(tester, RecordingSSHClient(responder: (_) => 'ABSENT'), _MemoryServerListStore());
      await confirm(tester);
      expect(find.text('None on the router. None on this phone.'), findsOneWidget);
    });

    testWidgets('a router copy still there after the delete is an error, not a success', (tester) async {
      await pump(tester, RecordingSSHClient(responder: (_) => 'STILL'), _MemoryServerListStore(held: true));
      await confirm(tester);
      expect(find.textContaining('Could not delete the cached server list on the router'), findsOneWidget);
      expect(find.textContaining("This phone's copy deleted."), findsOneWidget);
    });

    testWidgets("a phone copy that can't be deleted is an error, not a success", (tester) async {
      await pump(tester, RecordingSSHClient(responder: (_) => 'DELETED'), _MemoryServerListStore(fails: true));
      await confirm(tester);
      expect(find.text('Error'), findsOneWidget);
      expect(find.textContaining("This phone's copy could not be deleted."), findsOneWidget);
    });
  });
}

/// This phone's password store refusing, as an unsigned build's did on 2026-12-23 (ID-1087).
class _RefusingStore extends WidgetKeyStore {
  _RefusingStore({this.reading = false, this.saving = false, this.removing = false});
  final bool reading, saving, removing;

  Never _refuse() => throw PlatformException(code: '-34018', message: 'A required entitlement is not present.');

  @override
  Future<bool> exists() async => reading ? _refuse() : await super.exists();

  @override
  Future<void> save(Uint8List seed) async => saving ? _refuse() : await super.save(seed);

  @override
  Future<void> remove() async => removing ? _refuse() : await super.remove();
}
