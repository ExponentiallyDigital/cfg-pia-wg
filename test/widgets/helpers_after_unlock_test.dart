// test/widgets/helpers_after_unlock_test.dart - The helper programs are offered after an unlock too (ID-1290).
//
// Connecting looks for jq and mailsend-go, and leaves that out while the app is locked. It was never made up for: someone who
// bought from a button in MANAGE or WATCHDOG carried on without them. These open the slot list as it is after a locked
// connect, against a stock router whose helpers each test sets.
import 'package:cfg_pia_wg/binary_installer.dart';
import 'package:cfg_pia_wg/firmware.dart' show kStockJqPath, kStockMailsendPath;
import 'package:cfg_pia_wg/pia_service.dart';
import 'package:cfg_pia_wg/router_slot_service.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/watchdog_dialog.dart';
import 'package:cfg_pia_wg/widgets/paywall.dart';
import 'package:cfg_pia_wg/widgets/slot_modal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../watchdog_test_utils.dart';

class _Pia extends PiaService {
  int fetched = 0;

  @override
  Future<List<Region>> fetchRegions({void Function(String)? onProgress}) async {
    fetched++;
    return const [Region(id: 'aus_melbourne', wgServers: [WgServer(ip: '192.0.2.1', cn: 'aus')])];
  }
}

/// A stock router with the helpers in [have]; one also in [old] answers with an earlier version. A download works unless
/// [downloads] is false.
class _Router {
  _Router({Set<String> have = const {}, Set<String> old = const {}, this.downloads = true, this.unreachable = false})
      : have = {...have},
        old = {...old};
  final Set<String> have, old;
  final bool downloads, unreachable;
  String _url = '';
  late final ssh = RecordingSSHClient(responder: _answer, throwOn: [if (unreachable) kStockJqPath]);

  String _answer(String cmd) {
    for (final path in [kStockJqPath, kStockMailsendPath]) {
      if (cmd == "[ -x '$path' ] && echo 1 || echo 0") return have.contains(path) ? '1' : '0';
      if (cmd.startsWith("'$path'") && cmd.contains('grep -c')) return have.contains(path) && !old.contains(path) ? '1' : '0';
      if (cmd.startsWith("[ -x '$path' ]") && cmd.contains('head -1')) return old.contains(path) ? 'jq-1.6' : '';
      if (cmd.startsWith('mv ') && cmd.contains("'$path'")) {
        have.add(path);
        old.remove(path);
        return 'OK';
      }
      if (cmd.startsWith("[ -x '$path' ]")) return 'OK';
    }
    if (cmd.startsWith('uname')) return 'aarch64';
    if (cmd.startsWith('wget')) {
      _url = RegExp(r"https://[^']+").firstMatch(cmd)!.group(0)!;
      return downloads ? 'OK' : 'FAIL';
    }
    if (cmd.contains('dgst')) {
      final all = [for (final b in kHelperBinaries.values) ...b.assets.values];
      return 'SHA256(x)= ${all.firstWhere((a) => a.url == _url).sha256}';
    }
    return '';
  }

  /// The commands that aren't about the helpers: what a button's own action sends.
  List<String> get others => [for (final c in ssh.commands) if (!c.contains(kStockJqPath) && !c.contains(kStockMailsendPath)) c];
}

const _both = {kStockJqPath, kStockMailsendPath};
final _offer = find.byKey(const Key('install_binaries'));
final _notice = find.byKey(const Key('firmware_notice'));
final _paywall = find.byKey(const Key('paywall_buy'));

/// The five paid buttons: the screen each is on, its key, and the one that is lit for the slot chosen.
const _buttons = [
  (SlotModalMode.manage, 'slot_create'),
  (SlotModalMode.manage, 'slot_enable'),
  (SlotModalMode.manage, 'slot_edit'),
  (SlotModalMode.watchdog, 'slot_edit'),
  (SlotModalMode.watchdog, 'slot_wd_enable'),
];

void main() {
  late SessionController c;
  late _Pia pia;

  setUp(() {
    useStock();
    c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {})..setUnlocked(false);
    pia = _Pia();
    Paywall.offer = PaywallOffer(price: r'$1', purchase: () async => true, restore: () async => true);
  });
  tearDown(() {
    Paywall.offer = null;
    c.dispose();
  });

  Future<void> open(WidgetTester tester, _Router router, SlotModalMode mode, {bool helpersChecked = false, int row = 1}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // wgc1 is stopped, with a paused watchdog, so all of its paid buttons are lit. wgc2 is empty, so CREATE asks nothing first.
    final slots = RouterSlots(
      slots: {
        for (var i = 1; i <= 5; i++)
          i: SlotInfo(index: i, desc: i == 1 ? 'aus_melbourne' : '', killSwitch: false, enabled: false, watchdogActive: false, watchdogConfigured: i == 1),
      },
      activeSlots: const {},
      answeringSlots: const {},
      routerDotServers: const {},
      isMerlin: false,
    );
    await tester.pumpWidget(SessionScope(
      controller: c,
      child: MaterialApp(
        home: SlotModal(
          mode: mode,
          controller: c,
          connect: () async => router.ssh,
          initialSlots: slots,
          helpersChecked: helpersChecked,
          piaService: pia,
          quietRefreshInterval: null,
          slotServiceFactory: (cl) => RouterSlotService(cl, onLog: c.onLog, verifyPollInterval: Duration.zero, verifyMaxAttempts: 1),
        ),
      ),
    ));
    await tester.tap(find.byKey(Key('slot_row_$row')));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> buyFrom(WidgetTester tester, String button) async {
    await tap(tester, button);
    expect(_paywall, findsOneWidget);
    await tap(tester, 'paywall_buy');
    expect(c.isUnlocked, isTrue);
  }

  for (final (mode, button) in _buttons) {
    testWidgets('${mode.name} $button: bought with the helpers missing, the offer comes before the action', (tester) async {
      final router = _Router();
      await open(tester, router, mode, row: button == 'slot_create' ? 2 : 1);
      await buyFrom(tester, button);
      expect(_offer, findsOneWidget);
      expect(find.byType(WatchdogDialog), findsNothing);
      expect(router.others, isEmpty, reason: 'the action has not started');
      expect(pia.fetched, 0);
    });

    testWidgets('${mode.name} $button: bought with the helpers there, the action runs after one check', (tester) async {
      final router = _Router(have: _both);
      await open(tester, router, mode, row: button == 'slot_create' ? 2 : 1);
      await buyFrom(tester, button);
      expect(_offer, findsNothing);
      expect(router.others.isNotEmpty || pia.fetched == 1, isTrue);
      // The watchdog form looks for jq itself, so there the one check is told by mailsend-go.
      final asked = mode == SlotModalMode.watchdog ? kStockMailsendPath : kStockJqPath;
      expect(router.ssh.commands.where((x) => x == "[ -x '$asked' ] && echo 1 || echo 0"), hasLength(1));
    });
  }

  testWidgets('mailsend-go alone missing: WATCHDOG offers it, and MANAGE, which sends no email, does not', (tester) async {
    await open(tester, _Router(have: {kStockJqPath}), SlotModalMode.watchdog);
    await buyFrom(tester, 'slot_edit');
    expect(find.descendant(of: _offer, matching: find.textContaining(kMailsendBinary.version)), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    c.setUnlocked(false);
    await open(tester, _Router(have: {kStockJqPath}), SlotModalMode.manage, row: 2);
    await buyFrom(tester, 'slot_create');
    expect(_offer, findsNothing);
    expect(pia.fetched, 1);
  });

  testWidgets('an older jq is offered as an update', (tester) async {
    await open(tester, _Router(have: _both, old: {kStockJqPath}), SlotModalMode.watchdog);
    await buyFrom(tester, 'slot_edit');
    expect(find.descendant(of: _offer, matching: find.textContaining('1.6 → ${kJqBinary.version}')), findsOneWidget);
  });

  testWidgets('INSTALL works: the router is asked again and the action runs, once', (tester) async {
    // jq is a plain file; mailsend-go comes in an archive, which this stand-in doesn't unpack.
    final router = _Router(have: {kStockMailsendPath});
    await open(tester, router, SlotModalMode.watchdog);
    await buyFrom(tester, 'slot_edit');
    await tap(tester, 'install_binaries_confirm');
    expect(router.have, _both);
    expect(find.byType(WatchdogDialog), findsOneWidget);
    expect(c.log.where((e) => e.isSuccess && e.message.contains(kStockJqPath)), isNotEmpty);
  });

  testWidgets('INSTALL fails: one error, the action does not run, and the next tap offers it again', (tester) async {
    await open(tester, _Router(have: {kStockMailsendPath}, downloads: false), SlotModalMode.watchdog);
    await buyFrom(tester, 'slot_edit');
    await tap(tester, 'install_binaries_confirm');
    expect(find.textContaining('Could not install'), findsOneWidget);
    expect(_notice, findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(SlotModal))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();
    expect(find.byType(WatchdogDialog), findsNothing);
    await tap(tester, 'slot_edit');
    expect(_paywall, findsNothing);
    expect(_offer, findsOneWidget);
  });

  testWidgets('NOT NOW keeps the slot list with nothing opened, and the next tap shows the notice, whose INSTALL offers again',
      (tester) async {
    final router = _Router();
    await open(tester, router, SlotModalMode.watchdog);
    await buyFrom(tester, 'slot_edit');
    await tap(tester, 'install_binaries_decline');
    expect(find.byKey(const Key('slot_row_1')).hitTestable(), findsOneWidget);
    expect(find.byType(WatchdogDialog), findsNothing);
    expect(router.others, isEmpty);

    await tap(tester, 'slot_edit');
    expect(_offer, findsNothing);
    expect(_notice, findsOneWidget);
    await tap(tester, 'firmware_notice_install');
    expect(_offer, findsOneWidget);
  });

  testWidgets('a router that cannot be read gives an error, and the action does not run', (tester) async {
    final router = _Router(have: _both, unreachable: true);
    await open(tester, router, SlotModalMode.watchdog);
    await buyFrom(tester, 'slot_edit');
    expect(find.textContaining('fake-fail'), findsOneWidget);
    expect(find.byType(WatchdogDialog), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('an unlock from outside the screen: no purchase screen, and the offer still comes', (tester) async {
    await open(tester, _Router(), SlotModalMode.watchdog);
    c.setUnlocked(true);
    await tap(tester, 'slot_edit');
    expect(_paywall, findsNothing);
    expect(_offer, findsOneWidget);
  });

  testWidgets('a refund while the screen is open: the purchase screen comes back', (tester) async {
    c.setUnlocked(true);
    await open(tester, _Router(have: _both), SlotModalMode.watchdog, helpersChecked: true);
    c.setUnlocked(false);
    await tap(tester, 'slot_edit');
    expect(_paywall, findsOneWidget);
  });

  testWidgets('checked on connecting: no question, and no extra command to the router', (tester) async {
    c.setUnlocked(true);
    final router = _Router();
    await open(tester, router, SlotModalMode.manage, helpersChecked: true, row: 2);
    await tap(tester, 'slot_create');
    expect(pia.fetched, 1);
    expect(_offer, findsNothing);
    expect(router.ssh.commands, isEmpty);
  });

  testWidgets('still locked: leaving the purchase screen asks nothing and checks nothing', (tester) async {
    final router = _Router();
    await open(tester, router, SlotModalMode.watchdog);
    await tap(tester, 'slot_edit');
    await tap(tester, 'paywall_close');
    expect(_offer, findsNothing);
    expect(router.ssh.commands, isEmpty);
  });
}
