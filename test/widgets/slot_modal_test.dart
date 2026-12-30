// test/widgets/slot_modal_test.dart - the parameterised slot modal (manage + watchdog modes).
import 'package:dartssh2/dartssh2.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/log_download.dart';
import 'package:cfg_pia_wg/widgets/help_button.dart';
import 'package:cfg_pia_wg/widgets/applying_panel.dart';
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/default_connection.dart' show kDefaultConnectionCommand;
import 'package:cfg_pia_wg/device_assignment.dart' show kDeviceSourcesCommand, kSourceSeparator;
import 'package:cfg_pia_wg/entitlement.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/pia_service.dart';
import 'package:cfg_pia_wg/screens/main_menu_screen.dart';
import 'package:cfg_pia_wg/router_slot_service.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_scaffold.dart';
import 'package:cfg_pia_wg/widgets/region_picker_sheet.dart';
import 'package:cfg_pia_wg/widgets/common_fields.dart';
import 'package:cfg_pia_wg/widgets/slot_modal.dart';

import '../watchdog_test_utils.dart';

class _FakePia extends PiaService {
  @override
  Future<List<Region>> fetchRegions({void Function(String)? onProgress}) async => const [
        Region(
          id: 'aus_melbourne',
          wgServers: [WgServer(ip: '1.2.3.4', cn: 'aus')],
        ),
      ];

  @override
  Future<String> generateConfig({
    required String region,
    required String username,
    required String password,
    required String dns,
    Region? selected,
    void Function(String)? onProgress,
  }) async =>
      '[Interface]\nPrivateKey = p\nAddress = 10.0.0.2/32\nDNS = 1.1.1.1\nMTU = 1420\n\n'
      '[Peer]\nPublicKey = q\nEndpoint = 1.2.3.4:1337\nAllowedIPs = 0.0.0.0/0\n';
}

/// Today's list failed PIA's signature check and the last one that passed, from 2026-10-01, is in
/// use (ID-325).
class _FallbackPia extends _FakePia {
  @override
  Future<List<Region>> fetchRegions({void Function(String)? onProgress}) async {
    fallbackListDate = DateTime(2026, 10, 1, 12);
    return super.fetchRegions(onProgress: onProgress);
  }
}

/// Fails the generate the way PIA did on hardware, after the picker had already offered the region.
class _FailingPia extends _FakePia {
  @override
  Future<String> generateConfig({
    required String region,
    required String username,
    required String password,
    required String dns,
    Region? selected,
    void Function(String)? onProgress,
  }) async =>
      throw Exception('Region "\$region" not found.');
}

SessionController _controller() => SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

SlotInfo _slot(
  int i, {
  String desc = '',
  bool killSwitch = false,
  bool enabled = false,
  bool watchdog = false,
  // Settings on the router. A scheduled watchdog always has them; DISABLE leaves them behind
  // without the schedule, which is the state ENABLE acts on.
  bool? watchdogConfigured,
  bool emailAlerting = false,
  String dns = '',
}) =>
    SlotInfo(
      index: i,
      desc: desc,
      killSwitch: killSwitch,
      enabled: enabled,
      watchdogActive: watchdog,
      watchdogConfigured: watchdogConfigured ?? watchdog,
      emailAlerting: emailAlerting,
      dns: dns,
    );

// [active] names every slot whose interface is up — more than one may be.
/// [answering] defaults to [active]: a tunnel that is up is normally being answered, and the tests
/// that predate ID-123 are all about that case. Pass it explicitly for the one that is not.
RouterSlots _slots(Map<int, SlotInfo> override,
    {Set<int> active = const {},
    Set<int>? answering,
    Set<String> routerDot = const {},
    bool merlin = true,
    int? maxActive}) {
  final m = {for (var i = 1; i <= 5; i++) i: _slot(i)};
  override.forEach((k, v) => m[k] = v);
  return RouterSlots(
      slots: m,
      activeSlots: active,
      answeringSlots: answering ?? active,
      routerDotServers: routerDot,
      isMerlin: merlin,
      maxActiveSlots: maxActive);
}

Widget _host(RecordingSSHClient ssh, SlotModalMode mode, RouterSlots initial, SessionController c,
    {int verifyMaxAttempts = 1, PiaService? pia, Future<SSHClient> Function()? connect, Duration? quietRefresh}) {
  return SessionScope(
    controller: c,
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            // Pushed as a page, matching production since 418 - the slot list is a destination,
            // not a dialog over the connect form it has finished with.
            onPressed: () => Navigator.of(ctx).push<void>(MaterialPageRoute(
              builder: (_) => SlotModal(
                mode: mode,
                controller: c,
                connect: connect ?? () async => ssh,
                initialSlots: initial,
                helpersChecked: true,
                piaService: pia ?? _FakePia(),
                quietRefreshInterval: quietRefresh,
                slotServiceFactory: (cl) => RouterSlotService(cl,
                    onLog: c.onLog, verifyPollInterval: Duration.zero, verifyMaxAttempts: verifyMaxAttempts),
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

OutlinedButton _btn(WidgetTester tester, String key) => tester.widget<OutlinedButton>(find.byKey(Key(key)));

// A button inside the open dialog. Every button is bordered now, so a dialog's DELETE, ENABLE or DISABLE
// has the same widget type and label as the slot button behind it; scoping to the dialog tells them apart.
Finder _inDialog(String label) =>
    find.descendant(of: find.byType(Dialog), matching: find.widgetWithText(OutlinedButton, label));

void main() {
  // ID-122: the list was read on entry and after each action, so a tunnel that dropped while the
  // screen stayed open kept its ACTIVE badge until the next action or visit.
  group('the badges keep themselves current', () {
    Future<(SessionController, RecordingSSHClient, void Function())> openWithTunnelUp(WidgetTester tester) async {
      final c = _controller();
      var up = true;
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('ip -o link show up')) return up ? '5: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP> mtu 1420' : '';
        if (cmd.contains('nvram get wgc1_desc')) return 'aus_melbourne';
        if (cmd.contains('nvram get wgc1_enable')) return '1';
        return '';
      });
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage,
          _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}, active: {1}), c,
          quietRefresh: const Duration(seconds: 30)));
      await _open(tester);
      return (c, ssh, () => up = false);
    }

    testWidgets('a tunnel that drops while the screen is open loses its badge, without a word in the app log',
        (tester) async {
      final (c, ssh, drop) = await openWithTunnelUp(tester);
      expect(find.text('● ACTIVE'), findsOneWidget);
      final logged = c.log.length;

      drop();
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(find.text('● ACTIVE'), findsNothing);
      expect(c.log.length, logged, reason: 'a quiet read writes nothing to the app log');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('nothing is read while another screen is on top', (tester) async {
      final (c, ssh, _) = await openWithTunnelUp(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      // The HELP button above HOME (ID-739) takes room from the 600-high test screen: scroll DISABLE into view.
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pump();
      expect(find.byType(Dialog), findsOneWidget, reason: "DISABLE's confirmation is on top");
      final reads = ssh.commands.length;
      await tester.pump(const Duration(seconds: 61));
      expect(ssh.commands.length, reads, reason: 'no quiet read under a dialog');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  group('manage mode', () {
    testWidgets('button enablement follows slot selection and description', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      // Nothing selected -> everything disabled.
      expect(_btn(tester, 'slot_create').onPressed, isNull);
      expect(_btn(tester, 'slot_enable').onPressed, isNull);

      // Empty slot selected -> only CREATE.
      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      expect(_btn(tester, 'slot_create').onPressed, isNotNull);
      expect(_btn(tester, 'slot_enable').onPressed, isNull);

      // Configured but stopped -> everything except DISABLE, which has nothing to stop.
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      expect(_btn(tester, 'slot_create').onPressed, isNotNull);
      expect(_btn(tester, 'slot_enable').onPressed, isNotNull);
      expect(_btn(tester, 'slot_edit').onPressed, isNotNull);
      expect(_btn(tester, 'slot_disable').onPressed, isNull);
      expect(_btn(tester, 'slot_delete').onPressed, isNotNull);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-246: a bare spinner, where DEVICE ASSIGNMENT says "do not leave this screen" and blocks back.
    testWidgets('an action that changes the router says "do not leave this screen", and blocks back', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      final held = Completer<SSHClient>();
      addTearDown(() => held.complete(ssh));
      var hold = false;
      await tester.pumpWidget(_host(
          ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}), c,
          connect: () => hold ? held.future : Future.value(ssh)));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();
      hold = true;
      await tester.tap(_inDialog('DISABLE'));
      await tester.pump();
      await tester.pump();

      final panel = find.text(ApplyingPanel.message);
      expect(panel, findsOneWidget);
      expect(tester.widget<PopScope>(find.ancestor(of: panel, matching: find.byType(PopScope)).first).canPop, isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('DISABLE runs disableSlot', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();
      // It asks first, and nothing reaches the router until it is answered.
      expect(find.textContaining('Disable VPN wgc1'), findsOneWidget);
      expect(ssh.ran('nvram set wgc1_enable=0'), isFalse);
      await tester.tap(_inDialog('DISABLE'));
      await tester.pumpAndSettle();

      expect(ssh.ran('nvram set wgc1_enable=0'), isTrue);
      expect(ssh.ran('service "stop_wgc 1"'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('DISABLE asks first, says a running watchdog pauses too, and CANCEL sends nothing', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
          ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true, watchdog: true)}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();

      // ID-095: pauses, and says so - the settings and the script stay for ENABLE to resume.
      expect(find.text('Stops this VPN and pauses its watchdog. Settings are kept, and ENABLE starts both again.'), findsOneWidget);
      await tester.tap(_inDialog('CANCEL'));
      await tester.pumpAndSettle();
      expect(ssh.ran('nvram set wgc1_enable=0'), isFalse);
      expect(ssh.ran('cru d watchdog_wgc1'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-094: an enable that fails because PIA no longer answers this configuration is offered a
    // rebuild, because rebuilding it is the fix. Every other failure keeps the plain OK dialog.
    testWidgets('a stale configuration is offered a RECREATE', (tester) async {
      final c = _controller();
      // Nothing answers through the tunnel: the connectivity check fails and the slot is reverted.
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
        if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
        return '';
      });
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Connectivity check failed'), findsOneWidget);
      expect(find.byKey(const Key('error_action')), findsOneWidget);
      expect(find.text('RECREATE'), findsOneWidget);

      // NOT NOW leaves the slot alone: the offer is an offer.
      await tester.tap(find.byKey(const Key('error_ok')));
      await tester.pumpAndSettle();
      expect(find.text('Overwrite wgc1:aus_melbourne?'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('RECREATE from that dialog starts the CREATE flow for the same slot', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
        if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
        return '';
      });
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('error_action')));
      await tester.pumpAndSettle();

      // The CREATE flow starts by asking which region to build, exactly as the button does.
      expect(find.byType(RegionPickerSheet), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-095: DISABLE pauses the watchdog rather than tearing it down, and ENABLE puts it back.
    // It used to call stopWatchdog, which removes the script and the settings - and on the last
    // watchdog on the router takes the PIA credentials with it, so there was nothing to resume.
    testWidgets('DISABLE pauses the watchdog, keeping its settings', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
          ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true, watchdog: true)}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();
      await tester.tap(_inDialog('DISABLE'));
      await tester.pumpAndSettle();

      expect(ssh.ran('cru d watchdog_wgc1'), isTrue, reason: 'the schedule goes');
      expect(ssh.commands.any((x) => x.contains('nvram unset wgc1_wd_check_interval')), isFalse,
          reason: 'the settings stay, or there is nothing to resume');
      expect(ssh.commands.any((x) => x.contains('rm -f') && x.contains('watchdog_wgc1.sh')), isFalse,
          reason: 'the script stays too');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('ENABLE puts a paused watchdog back with the tunnel', (tester) async {
      final c = _controller();
      // Stored ping targets so ENABLE does not stop to ask, an interface that comes up, and the
      // stored check interval enableWatchdog reads to rebuild the schedule.
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('wd_check_interval')) return '5';
        if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
        if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
        if (cmd.contains('ip -o link show up')) return 'wgc1';
        if (cmd.contains('ping')) return 'OK';
        return '';
      });
      await tester.pumpWidget(_host(
          ssh,
          SlotModalMode.manage,
          _slots({1: _slot(1, desc: 'aus_melbourne', watchdogConfigured: true)}),
          c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(ssh.commands.any((x) => x.contains('cru a watchdog_wgc1')), isTrue,
          reason: 'the paused schedule is restored');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('DELETE asks for confirmation then clears the slot', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_delete')));
      await tester.tap(find.byKey(const Key('slot_delete')));
      await tester.pumpAndSettle();

      // Confirm dialog.
      await tester.tap(_inDialog('DELETE'));
      await tester.pumpAndSettle();

      expect(ssh.ran('nvram unset wgc1_desc'), isTrue);
      expect(ssh.ran('nvram commit'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('CREATE on an empty slot picks region, takes creds and writes a disabled config', (tester) async {
      final c = _controller()
        ..piaUsername = 'p1234567'
        ..piaPassword = 'secret';
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();

      // Region picker -> choose region.
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();

      // PIA credentials dialog (pre-filled) -> continue.
      await tester.tap(_inDialog('CONTINUE'));
      await tester.pumpAndSettle();

      expect(ssh.ran('nvram set wgc2_enable=0'), isTrue);
      expect(ssh.ran('nvram set wgc2_desc=\'pia-aus_melbourne\''), isTrue); // stored with the app prefix
      // Created but not started.
      expect(ssh.ran('start_wgc'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // iOS offers to save a login only when its fields leave the screen, and Flutter's iOS engine puts a
    // still-focused field's view straight back after the save request (ID-441).
    testWidgets('a typed PIA login lets go of the keyboard before it is offered for saving', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'PIA username'), 'p1234567');
      await tester.enterText(find.widgetWithText(TextFormField, 'PIA password'), 'secret');
      await tester.pump();
      tester.testTextInput.log.clear();
      await tester.tap(_inDialog('CONTINUE'));
      await tester.pumpAndSettle();

      final methods = tester.testTextInput.log.map((m) => m.method).toList();
      final save = methods.indexOf('TextInput.finishAutofillContext');
      expect(save, isNonNegative, reason: 'PIA accepted it, so offer to save');
      final before = methods.sublist(0, save);
      expect(before.lastIndexOf('TextInput.clearClient'), greaterThan(before.lastIndexOf('TextInput.setClient')),
          reason: 'no field may hold the keyboard when the save is asked for');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a failed ENABLE explains itself in the dialog, and not in the log', (tester) async {
      // The hint belongs where the user is looking when it happens. In the log it is noise on every
      // scroll, and the log already carries the error itself.
      final c = _controller();
      // Targets are stored, so no prompt; the interface never appears, so the enable fails the way
      // a stale config fails on hardware.
      final ssh = RecordingSSHClient(
        responder: (cmd) {
          if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
          if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
          return '';
        },
      );
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(find.textContaining('left unused can expire'), findsOneWidget, reason: 'the dialog explains');
      expect(c.log.where((e) => e.message.contains('left unused can expire')), isEmpty, reason: 'the log does not');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a CREATE that fails does NOT announce that the slot was created', (tester) async {
      // Reported from hardware 2026-09-11: the generate failed with "Region not found", the error
      // was shown, and then "wgc2 has been created. Remember to ENABLE it" appeared over the top of
      // it. The slot runner reported the error and returned nothing, so CREATE announced success
      // without ever asking whether there had been any.
      final c = _controller()
        ..piaUsername = 'p1234567'
        ..piaPassword = 'secret';
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({}), c, pia: _FailingPia()));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();
      await tester.tap(_inDialog('CONTINUE'));
      await tester.pumpAndSettle();

      // Reported in the credentials dialog, which stays open to correct them (ID-286).
      expect(tester.widget<Text>(find.byKey(const Key('pia_creds_error'))).data, contains('not found'),
          reason: 'the failure must be reported');
      expect(tester.testTextInput.log.where((m) => m.method == 'TextInput.finishAutofillContext' && m.arguments == true),
          isEmpty, reason: 'a login that did not work is not offered to the password manager');
      await tester.tap(_inDialog('CANCEL').last);
      await tester.pumpAndSettle();
      expect(find.text('Slot created'), findsNothing);
      expect(ssh.ran('nvram set wgc2_desc'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('CREATE on an occupied slot prompts to overwrite (cancel aborts)', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();

      // ID-113: the title names the slot AND its region, so the body need not repeat it.
      expect(find.text('Overwrite wgc1:aus_melbourne?'), findsOneWidget);
      expect(find.textContaining('currently holds'), findsNothing);
      await tester.tap(_inDialog('CANCEL'));
      await tester.pumpAndSettle();
      expect(find.text('wgc1:aus_melbourne'), findsOneWidget); // still on the modal, no region picker

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-101: display order only - the highest slot first, as the router's own web interface
    // creates them and as the DNS advice assumes (the lowest routing table wins, which is wgc5).
    testWidgets('the slots list from wgc5 down to wgc1', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({}), c));
      await _open(tester);

      final tops = [for (var i = 5; i >= 1; i--) tester.getTopLeft(find.byKey(Key('slot_row_$i'))).dy];
      for (var i = 1; i < tops.length; i++) {
        expect(tops[i], greaterThan(tops[i - 1]), reason: 'wgc${5 - i} sits below wgc${6 - i}');
      }

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-035: a slot reads as one name, the way every log line and dialog already names it.
    testWidgets('a slot row reads wgcN:region on one line, and an empty slot says so', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'pia-aus_melbourne')}), c));
      await _open(tester);

      Finder inRow(int slot, String text) =>
          find.descendant(of: find.byKey(Key('slot_row_$slot')), matching: find.text(text));
      expect(inRow(1, 'wgc1:pia-aus_melbourne'), findsOneWidget);
      expect(inRow(1, 'wgc1'), findsNothing, reason: 'no separate slot line any more');
      expect(inRow(1, 'pia-aus_melbourne'), findsNothing, reason: 'no separate region line any more');
      expect(inRow(2, 'wgc2 <empty slot>'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // Measured on hardware 2026-09-14: CREATE over a running slot left the old tunnel running under
    // the new region's name, and then told the user to ENABLE a slot that was already up.
    testWidgets('CREATE over a running slot warns, stops it before writing, and says it was stopped', (tester) async {
      useMerlin();
      final c = _controller()
        ..piaUsername = 'p1234567'
        ..piaPassword = 'secret';
      var stopped = false;
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('stop_wgc')) stopped = true;
        if (cmd.contains('ip -o link show up')) return stopped ? '' : 'wgc1';
        return '';
      });
      await tester.pumpWidget(
          _host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'us_alabama', enabled: true)}, active: {1}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();

      expect(find.textContaining('it will be stopped first'), findsOneWidget);
      await tester.tap(_inDialog('CONFIRM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();
      await tester.tap(_inDialog('CONTINUE'));
      await tester.pumpAndSettle();

      expect(find.text('Slot created'), findsOneWidget);
      expect(find.textContaining('Its old tunnel was stopped'), findsOneWidget);
      // ID-286: PIA accepted the login, so it is offered to the password manager, as STANDALONE does.
      expect(tester.testTextInput.log.where((m) => m.method == 'TextInput.finishAutofillContext' && m.arguments == true),
          hasLength(1));
      final stop = ssh.commands.indexWhere((cmd) => cmd.contains('stop_wgc 1'));
      final write = ssh.commands.indexWhere((cmd) => cmd.startsWith('nvram set wgc1_desc'));
      expect(stop, isNot(-1));
      expect(write, isNot(-1));
      expect(stop, lessThan(write));

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('CREATE over a configured slot that is not running does not mention stopping it', (tester) async {
      useMerlin();
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'us_alabama')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();

      expect(find.text('Overwrite wgc1:us_alabama?'), findsOneWidget);
      expect(find.textContaining('stopped first'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // The servers typed at CREATE become the slot's, and stock sends an assigned device to the first only.
    Future<void> openCreds(WidgetTester tester, RecordingSSHClient ssh, SessionController c, {required bool merlin}) async {
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({}, merlin: merlin), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();
    }

    testWidgets('CREATE on stock notes that assigned devices use only the first DNS server', (tester) async {
      useStock();
      addTearDown(resetRouterFirmware);
      final c = _controller();
      await openCreds(tester, RecordingSSHClient(responder: (_) => ''), c, merlin: false);

      expect(find.byKey(const Key('dns_first_server_note')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('CREATE on Merlin does not', (tester) async {
      useMerlin();
      addTearDown(resetRouterFirmware);
      final c = _controller();
      await openCreds(tester, RecordingSSHClient(responder: (_) => ''), c, merlin: true);

      expect(find.byType(DnsField), findsOneWidget, reason: 'the credentials dialog is open');
      expect(find.byKey(const Key('dns_first_server_note')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('ENABLE with stored ping targets enables the slot', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(
        responder: (cmd) {
          if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
          if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
          if (cmd.contains('ip -o link show up')) return 'wgc1';
          if (cmd.contains('ping')) return 'OK';
          return '';
        },
      );
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(ssh.ran('nvram set wgc1_enable=1'), isTrue);
      expect(ssh.ran('ping -I wgc1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('ENABLE prompts for ping targets when none are stored', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(
        responder: (cmd) {
          if (cmd.contains('ip -o link show up')) return 'wgc1';
          if (cmd.contains('ping')) return 'OK';
          return ''; // wd_*_ip empty -> prompt
        },
      );
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('enable_primary_ip')), findsOneWidget); // prompt with defaults
      await tester.tap(_inDialog('ENABLE'));
      await tester.pumpAndSettle();

      expect(ssh.ran("nvram set wgc1_wd_primary_ip='8.8.8.8'"), isTrue);
      expect(ssh.ran('nvram set wgc1_enable=1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('EDIT opens the params editor and saves changes', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_edit')));
      await tester.tap(find.byKey(const Key('slot_edit')));
      await tester.pumpAndSettle();

      expect(find.text('EDIT wgc1:aus_melbourne'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('slot_addr')), '10.0.0.2/32');
      await tester.enterText(find.byKey(const Key('slot_desc')), 'aus_melbourne');
      await tester.enterText(find.byKey(const Key('slot_ep_addr')), '203.0.113.5');
      await tester.enterText(find.byKey(const Key('slot_ppub')), 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBQ=');
      await tester.enterText(find.byKey(const Key('slot_priv')), 'CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCg=');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_params_save')));
      await tester.tap(find.byKey(const Key('slot_params_save')));
      await tester.pumpAndSettle();

      expect(ssh.ran("nvram set wgc1_addr='10.0.0.2/32'"), isTrue);
      expect(find.textContaining('Saving restarts'), findsNothing, reason: 'a stopped slot has nothing to restart');
      expect(ssh.ran('service "stop_wgc 1"'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-203: MAN-11 on 2026-09-19 changed an endpoint on a running slot and nothing happened until
    // DISABLE and ENABLE. SAVE now restarts it, and says so first.
    Future<void> saveEditOnRunningSlot(WidgetTester tester, RecordingSSHClient ssh, SessionController c) async {
      await tester.pumpWidget(_host(
          ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}, active: {1}), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_edit')));
      await tester.tap(find.byKey(const Key('slot_edit')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('slot_addr')), '10.0.0.2/32');
      await tester.enterText(find.byKey(const Key('slot_desc')), 'aus_melbourne');
      await tester.enterText(find.byKey(const Key('slot_ep_addr')), '203.0.113.5');
      await tester.enterText(find.byKey(const Key('slot_ppub')), 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBQ=');
      await tester.enterText(find.byKey(const Key('slot_priv')), 'CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCg=');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_params_save')));
      await tester.tap(find.byKey(const Key('slot_params_save')));
      // Not pumpAndSettle: SAVE's spinner turns for as long as the restart question is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('SAVE on a running slot says it restarts it, then does', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('ip -o link show up') ? 'wgc1' : '');
      await saveEditOnRunningSlot(tester, ssh, c);

      expect(find.text('Saving restarts wgc1. Anything using it drops for a few seconds.'), findsOneWidget);
      expect(ssh.ran("nvram set wgc1_addr='10.0.0.2/32'"), isFalse, reason: 'nothing is written before SAVE is confirmed');
      await tester.tap(_inDialog('SAVE').last); // the question's, on top of the editor's, whose label stays (ID-611)
      await tester.pumpAndSettle();

      expect(ssh.ran("nvram set wgc1_addr='10.0.0.2/32'"), isTrue);
      expect(ssh.ran('service "stop_wgc 1"'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('CANCEL at the restart question saves nothing and keeps the edits open', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('ip -o link show up') ? 'wgc1' : '');
      await saveEditOnRunningSlot(tester, ssh, c);

      await tester.tap(_inDialog('CANCEL').last); // the question's, on top of the editor's
      await tester.pumpAndSettle();
      expect(ssh.ran("nvram set wgc1_addr='10.0.0.2/32'"), isFalse);
      expect(find.text('EDIT wgc1:aus_melbourne'), findsOneWidget, reason: 'the edits are still there to save');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  group('watchdog mode', () {
    testWidgets('button enablement follows watchdog-active state', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(
          ssh,
          SlotModalMode.watchdog,
          _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true), 2: _slot(2, desc: 'us_east')}),
          c,
        ),
      );
      await _open(tester);

      // Watchdog active slot -> CREATE/EDIT + VIEW LOG.
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      expect(_btn(tester, 'slot_edit').onPressed, isNotNull);
      expect(_btn(tester, 'slot_view_log').onPressed, isNotNull);

      // Watchdog inactive slot -> CREATE/EDIT stays live, VIEW LOG is greyed.
      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      expect(_btn(tester, 'slot_edit').onPressed, isNotNull);
      expect(_btn(tester, 'slot_view_log').onPressed, isNull);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('EMAIL ALERTING badge shows next to WATCHDOG ACTIVE when email alerts are enabled', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true, emailAlerting: true)}), c),
      );
      await _open(tester);

      expect(find.text('◆ WATCHDOG ACTIVE'), findsOneWidget);
      expect(find.text('✉ EMAIL ALERTING'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('EMAIL ALERTING badge is hidden when email alerts are disabled', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      expect(find.text('◆ WATCHDOG ACTIVE'), findsOneWidget);
      expect(find.text('✉ EMAIL ALERTING'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // A watchdog that has been DISABLEd keeps its settings on the router, so the row has to say
    // so - otherwise a paused watchdog is indistinguishable from one that was never configured.
    testWidgets('WATCHDOG PAUSED badge marks a configured watchdog with no schedule', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
          ssh,
          SlotModalMode.watchdog,
          _slots({
            1: _slot(1, desc: 'aus_melbourne', watchdog: true),
            2: _slot(2, desc: 'aus_perth', watchdog: false, watchdogConfigured: true),
            3: _slot(3, desc: 'aus_sydney'),
          }),
          c));
      await _open(tester);

      expect(find.text('◆ WATCHDOG ACTIVE'), findsOneWidget, reason: 'wgc1 only');
      expect(find.text('⏸ WATCHDOG PAUSED'), findsOneWidget, reason: 'wgc2 only');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // /tmp/watchdog_wgcN.log outlives the schedule, and the run that prompted a DISABLE is
    // exactly the one you want to read afterwards.
    testWidgets('VIEW LOG stays available for a paused watchdog', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
          ssh,
          SlotModalMode.watchdog,
          _slots({
            2: _slot(2, desc: 'aus_perth', watchdog: false, watchdogConfigured: true),
            3: _slot(3, desc: 'aus_sydney'),
          }),
          c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      expect(_btn(tester, 'slot_view_log').onPressed, isNotNull);

      // A slot that never had a watchdog has no log to show.
      await tester.tap(find.byKey(const Key('slot_row_3')));
      await tester.pump();
      expect(_btn(tester, 'slot_view_log').onPressed, isNull);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('the two watchdog badges are mutually exclusive', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      // A scheduled watchdog is configured too; it must not carry both badges.
      expect(find.text('◆ WATCHDOG ACTIVE'), findsOneWidget);
      expect(find.text('⏸ WATCHDOG PAUSED'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('an empty slot carries no watchdog badge', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, watchdogConfigured: true)}), c),
      );
      await _open(tester);

      expect(find.text('⏸ WATCHDOG PAUSED'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('VIEW ROUTER WATCHDOG LOG fetches and displays the log', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('watchdog_wgc1.log') ? 'LOG-DATA-XYZ' : '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_view_log')));
      await tester.tap(find.byKey(const Key('slot_view_log')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('watchdog_log_text')), findsOneWidget);
      expect(find.textContaining('LOG-DATA-XYZ'), findsOneWidget);
      // The heading names the region as well as the slot.
      expect(find.text('WATCHDOG LOG'), findsOneWidget);
      expect(find.text('wgc1:aus_melbourne'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // Reported from a tablet: the log sat in a narrow centred strip with a wide seam either side.
    Future<SessionController> openLog(WidgetTester tester, String log) async {
      final c = _controller();
      addTearDown(c.dispose);
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('watchdog_wgc1.log') ? log : '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus', watchdog: true)}), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('slot_view_log')));
      await tester.tap(find.byKey(const Key('slot_view_log')));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('an empty watchdog log has its icons and COPY dead, so nothing is cleared or saved', (tester) async {
      await openLog(tester, '');
      for (final key in ['log_search', 'log_top', 'log_download']) {
        expect(tester.widget<IconButton>(find.byKey(Key(key))).onPressed, isNull, reason: key);
      }
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('watchdog_log_copy'))).onPressed, isNull);
    });

    testWidgets('a watchdog log download is the log as it reads, named for its VPN, and errors carry a mark', (tester) async {
      final was = logSaver;
      addTearDown(() => logSaver = was);
      final saved = <String, String>{};
      logSaver = (name, bytes) async {
        saved[name] = String.fromCharCodes(bytes);
        return Uri.parse('file:///document/primary:Download/$name');
      };
      const log = 'Dec 28 03:40:00 Checking wgc1\nDec 28 03:40:12 rebuild failed';
      final c = await openLog(tester, log);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      await tester.tap(find.byKey(const Key('log_download')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('log_download_ok')));
      await tester.pumpAndSettle();
      expect(saved.keys.single, startsWith('watchdog-log_wgc1-aus_'));
      expect(saved.values.single, log);
      expect(c.log.last.message, contains('wgc1:aus Watchdog log downloaded to: Downloads'));
    });

    testWidgets('the watchdog log spans the width, padded like the app and router logs', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('watchdog_wgc1.log') ? 'short line' : '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_view_log')));
      await tester.tap(find.byKey(const Key('slot_view_log')));
      await tester.pumpAndSettle();

      final box = tester.getRect(find.byKey(const Key('watchdog_log_text')));
      expect(box.left, 16, reason: 'the same side padding as the other two logs');
      expect(box.right, 1600 - 16, reason: 'stretched to the width, not centred on a short line');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // COPY left, CLEAR centred, CLOSE right.
    testWidgets('the log viewer offers CLEAR between COPY and CLOSE', (tester) async {
      final c = _controller();
      addTearDown(c.dispose);
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('watchdog_wgc1.log') ? 'a line' : '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus', watchdog: true)}), c),
      );
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('slot_view_log')));
      await tester.tap(find.byKey(const Key('slot_view_log')));
      await tester.pumpAndSettle();

      final copy = tester.getCenter(find.byKey(const Key('watchdog_log_copy'))).dx;
      final refresh = tester.getCenter(find.byKey(const Key('watchdog_log_refresh'))).dx;
      final clear = tester.getCenter(find.byKey(const Key('watchdog_log_clear'))).dx;
      final close = tester.getCenter(find.byKey(const Key('watchdog_log_close'))).dx;
      expect(copy, lessThan(refresh));
      expect(refresh, lessThan(clear));
      expect(clear, lessThan(close));
      // Bordered, the same row the router log carries - they were bare TextButtons and read as three
      // unrelated links rather than as a set of controls. Each has the same margin round its word (ID-1062).
      final margins = <double>[];
      for (final key in ['watchdog_log_copy', 'watchdog_log_refresh', 'watchdog_log_clear', 'watchdog_log_close']) {
        final button = find.byKey(Key(key));
        expect(tester.widget<OutlinedButton>(button).style?.side, isNotNull, reason: key);
        margins.add(tester.getSize(button).width - tester.getSize(find.descendant(of: button, matching: find.byType(Text))).width);
      }
      for (final m in margins) {
        expect(m, closeTo(margins.first, 1), reason: '$margins');
      }
      // A page, not a card. Selecting the whole log put Android's own Copy/Share toolbar over the
      // action row of the dialog, and a tap meant for Copy landed on CLEAR.
      expect(find.byType(AlertDialog), findsNothing);

      // Destructive and irreversible, so it asks first - and truncates rather than deleting, or
      // the script would lose every line until the next reboot.
      await tester.tap(find.byKey(const Key('watchdog_log_clear')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Empties /tmp/watchdog_wgc1.log'), findsOneWidget);

      await tester.tap(find.byKey(const Key('watchdog_log_clear_confirm')));
      await tester.pumpAndSettle();
      expect(ssh.commands.any((x) => x.contains('> /tmp/watchdog_wgc1.log')), isTrue);
      expect(ssh.commands.any((x) => RegExp(r'rm [^;]*watchdog_wgc1\.log($|[\s;])').hasMatch(x)), isFalse,
          reason: 'the live log is truncated, never removed');
      expect(ssh.ran('rm -f /tmp/watchdog_wgc1.log.old'), isTrue, reason: 'the rotated copy the viewer shows goes too');

      await tester.pumpWidget(const SizedBox());
    });

    // ID-211: the log was read once, on entry; seeing a new check meant leaving and coming back.
    testWidgets('REFRESH reads the watchdog log again, and the row fits a phone', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3; // 360 x 780, a small phone
      addTearDown(tester.view.reset);
      String? copied;
      final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (text) async => copied = text);
      addTearDown(c.dispose);
      var reads = 0;
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (!cmd.contains('watchdog_wgc1.log')) return '';
        reads++;
        return reads == 1 ? 'FIRST-READ' : 'FIRST-READ\nSECOND-READ';
      });
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus', watchdog: true)}), c),
      );
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('slot_view_log')));
      await tester.tap(find.byKey(const Key('slot_view_log')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SECOND-READ', findRichText: true), findsNothing);

      await tester.tap(find.byKey(const Key('watchdog_log_refresh')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SECOND-READ', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'four buttons, no overflow at 360 wide');

      // COPY takes what is on the screen now, not what was read on entry.
      await tester.tap(find.byKey(const Key('watchdog_log_copy')));
      await tester.pumpAndSettle();
      expect(copied, contains('SECOND-READ'));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('COPY button copies the watchdog log text without arming the auto-clear', (tester) async {
      String? copiedText;
      final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (text) async => copiedText = text);
      // Pretend a config was copied first: the countdown it armed must be stood down, not left
      // running over the log the user has just put on the clipboard.
      await c.copyToClipboard('[Interface] secret');
      expect(c.clipboardSeconds, greaterThan(0));
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('watchdog_wgc1.log') ? 'LOG-DATA-XYZ' : '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_view_log')));
      await tester.tap(find.byKey(const Key('slot_view_log')));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionArea), findsOneWidget);
      await tester.tap(find.byKey(const Key('watchdog_log_copy')));
      await tester.pumpAndSettle();

      expect(copiedText, 'LOG-DATA-XYZ');
      // A watchdog log is not a secret: no countdown, so the conf screen shows none and nothing
      // wipes the clipboard 60 seconds later.
      expect(c.clipboardSeconds, 0);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // CREATE/EDIT is the only way to bring a watchdog up; ENABLE / DISABLE no longer exist here.

    // The watchdog's ENABLE / DISABLE act on the cron SCHEDULE, not on the tunnel.
    group('schedule enable / disable', () {
      testWidgets('DISABLE is live only for a scheduled watchdog, ENABLE only for a stopped one', (tester) async {
        final c = _controller();
        final ssh = RecordingSSHClient();
        await tester.pumpWidget(_host(
            ssh,
            SlotModalMode.watchdog,
            _slots({
              1: _slot(1, desc: 'aus_melbourne', watchdog: true), // scheduled
              2: _slot(2, desc: 'aus_perth', watchdog: false, watchdogConfigured: true), // disabled
              3: _slot(3, desc: 'aus_sydney'), // never configured
            }),
            c));
        await _open(tester);

        await tester.tap(find.byKey(const Key('slot_row_1')));
        await tester.pump();
        expect(_btn(tester, 'slot_wd_disable').onPressed, isNotNull);
        expect(_btn(tester, 'slot_wd_enable').onPressed, isNull, reason: 'already scheduled');

        await tester.tap(find.byKey(const Key('slot_row_2')));
        await tester.pump();
        expect(_btn(tester, 'slot_wd_enable').onPressed, isNotNull, reason: 'settings kept, schedule gone');
        expect(_btn(tester, 'slot_wd_disable').onPressed, isNull);

        await tester.tap(find.byKey(const Key('slot_row_3')));
        await tester.pump();
        expect(_btn(tester, 'slot_wd_enable').onPressed, isNull, reason: 'nothing configured to re-enable');
        expect(_btn(tester, 'slot_wd_disable').onPressed, isNull);

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });

      testWidgets('DISABLE removes the cron entries and keeps the settings, script and tunnel', (tester) async {
        final c = _controller();
        final ssh = RecordingSSHClient();
        await tester
            .pumpWidget(_host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c));
        await _open(tester);

        await tester.tap(find.byKey(const Key('slot_row_1')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('slot_wd_disable')));
        await tester.tap(find.byKey(const Key('slot_wd_disable')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('DISABLE').last); // confirm
        await tester.pumpAndSettle();

        expect(ssh.ran('cru d watchdog_wgc1'), isTrue);
        expect(ssh.ran('cru d watchdog_log_rotate_wgc1'), isTrue);
        expect(ssh.ran('rm -f /jffs/cfg-pia-wg/watchdog_wgc1.sh'), isFalse, reason: 'DELETE does that, not DISABLE');
        expect(ssh.commands.any((cmd) => cmd.contains('nvram unset wgc1_wd_')), isFalse);
        expect(ssh.ran('nvram set wgc1_enable=0'), isFalse, reason: 'the VPN keeps running, unsupervised');

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });

      testWidgets('cancelling DISABLE touches nothing', (tester) async {
        final c = _controller();
        final ssh = RecordingSSHClient();
        await tester
            .pumpWidget(_host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c));
        await _open(tester);

        await tester.tap(find.byKey(const Key('slot_row_1')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('slot_wd_disable')));
        await tester.tap(find.byKey(const Key('slot_wd_disable')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();

        expect(ssh.ran('cru d watchdog_wgc1'), isFalse);

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });

      testWidgets('ENABLE puts the schedule back at the stored interval', (tester) async {
        final c = _controller();
        final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('wgc2_wd_check_interval') ? '20' : '');
        await tester.pumpWidget(
            _host(ssh, SlotModalMode.watchdog, _slots({2: _slot(2, desc: 'aus_perth', watchdogConfigured: true)}), c));
        await _open(tester);

        await tester.tap(find.byKey(const Key('slot_row_2')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('slot_wd_enable')));
        await tester.tap(find.byKey(const Key('slot_wd_enable')));
        await tester.pumpAndSettle();

        expect(ssh.commands.any((cmd) => cmd.contains('cru a watchdog_wgc2') && cmd.contains('*/20')), isTrue);
        expect(ssh.ran('cru a watchdog_log_rotate_wgc2'), isTrue);

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });
    });

    // Watchdogs are no longer mutually exclusive, but deploying one brings a tunnel up, so the
    // stock cap applies to CREATE/EDIT exactly as it does to MANAGE's ENABLE.
    testWidgets('CREATE/EDIT refuses to exceed the stock VPN limit', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient();
      await tester.pumpWidget(_host(
          ssh,
          SlotModalMode.watchdog,
          _slots({
            1: _slot(1, desc: 'aus_melbourne', enabled: true),
            2: _slot(2, desc: 'aus_perth', enabled: true),
            3: _slot(3, desc: 'aus_sydney'),
          }, active: {
            1,
            2
          }, merlin: false, maxActive: 2),
          c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_3')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_edit')));
      await tester.tap(find.byKey(const Key('slot_edit')));
      await tester.pumpAndSettle();

      expect(find.text('VPN limit reached'), findsOneWidget);
      expect(find.text('WATCHDOG - wgc3'), findsNothing, reason: 'the dialog is not worth filling in');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a second watchdog is allowed while one is already running', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('which jq') ? '/opt/bin/jq' : '');
      await tester.pumpWidget(_host(
          ssh,
          SlotModalMode.watchdog,
          _slots({
            1: _slot(1, desc: 'aus_melbourne', enabled: true, watchdog: true),
            2: _slot(2, desc: 'aus_perth'),
          }, active: {
            1
          }, merlin: false, maxActive: 2),
          c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_edit')));
      await tester.tap(find.byKey(const Key('slot_edit')));
      await tester.pumpAndSettle();

      expect(find.text('VPN limit reached'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('CREATE/EDIT opens the watchdog dialog', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) => cmd.contains('which jq') ? '/opt/bin/jq' : '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      expect(find.text('CREATE/EDIT'), findsOneWidget);
      expect(find.text('EDIT'), findsNothing);
      // The MANAGE enable/disable buttons are not here; the watchdog has its own pair, which act
      // on the schedule rather than the tunnel.
      expect(find.byKey(const Key('slot_enable')), findsNothing);
      expect(find.byKey(const Key('slot_disable')), findsNothing);
      expect(find.byKey(const Key('slot_wd_enable')), findsOneWidget);
      expect(find.byKey(const Key('slot_wd_disable')), findsOneWidget);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_edit')));
      await tester.tap(find.byKey(const Key('slot_edit')));
      await tester.pumpAndSettle();

      expect(find.text('WATCHDOG · wgc1:aus_melbourne'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-1187: the confirmation was titled from whatever row was selected once the router had answered.
    testWidgets('DELETE names the tunnel it was tapped for, though another row is tapped while the router answers', (tester) async {
      final c = _controller();
      final answer = Completer<SSHClient>();
      await tester.pumpWidget(_host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.watchdog,
          _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true), 2: _slot(2, desc: 'aus_perth', watchdog: true)}), c,
          connect: () => answer.future));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_delete')));
      await tester.tap(find.byKey(const Key('slot_delete')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      answer.complete(RecordingSSHClient(responder: (_) => ''));
      await tester.pumpAndSettle();

      expect(find.textContaining('wgc1:aus_melbourne'), findsWidgets);
      expect(find.textContaining('wgc1:aus_perth'), findsNothing);
      await tester.tap(_inDialog('CANCEL'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('DELETE confirms then removes the watchdog and clears the slot', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_delete')));
      await tester.tap(find.byKey(const Key('slot_delete')));
      await tester.pumpAndSettle();

      await tester.tap(_inDialog('DELETE'));
      await tester.pumpAndSettle();

      expect(ssh.ran('cru d watchdog_wgc1'), isTrue);
      expect(ssh.ran('nvram unset wgc1_desc'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  // Regression: the badge came from RegExp.firstMatch over `wg show interfaces`, so only one slot
  // could ever be marked ACTIVE however many tunnels were actually up.
  group('ACTIVE badge', () {
    testWidgets('every slot whose interface is up is badged', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(
          ssh,
          SlotModalMode.manage,
          _slots(
            {1: _slot(1, desc: 'aus_melbourne', enabled: true), 3: _slot(3, desc: 'aus_perth', enabled: true)},
            active: {1, 3},
          ),
          c,
        ),
      );
      await _open(tester);

      expect(find.text('● ACTIVE'), findsNWidgets(2));

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // Slots run side by side now: enabling one must not disturb another.
    // ID-005: sharing an address with the router's own encrypted DNS is a real choice with a real
    // cost, and the app's only job is to say so. It says it on the address that caused it, as the
    // field is typed into, and says nothing when there is no overlap.
    testWidgets('CREATE says when the DNS entered is the router\'s own', (tester) async {
      useStock();
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
        ssh,
        SlotModalMode.manage,
        _slots({1: _slot(1)}, routerDot: const {'9.9.9.9', '149.112.112.112'}),
        c,
      ));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();
      // Past the region picker, into the credentials dialog where the DNS is entered.
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();

      // The session default is Quad9, which is what this router uses for itself.
      expect(find.byKey(const Key('dns_matches_router_note')), findsOneWidget);
      expect(find.textContaining('9.9.9.9 and 149.112.112.112'), findsOneWidget);
      expect(find.textContaining('those of every device you have not assigned to a VPN'), findsOneWidget,
          reason: "stock's note is as it was");

      await tester.enterText(find.byType(DnsField), '1.1.1.1, 1.0.0.1');
      await tester.pump();
      expect(find.byKey(const Key('dns_matches_router_note')), findsNothing,
          reason: 'different addresses share nothing');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-640: devices that aren't pinned use the router's resolver on Merlin only while the default connection is
    // the internet (measured 2026-11-20), so the note no longer says every device you have not pinned.
    testWidgets("on Merlin CREATE's note says whose lookups depend on the router's resolver", (tester) async {
      useMerlin();
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
        ssh,
        SlotModalMode.manage,
        _slots({1: _slot(1)}, routerDot: const {'9.9.9.9', '149.112.112.112'}),
        c,
      ));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_create')));
      await tester.tap(find.byKey(const Key('slot_create')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dns_matches_router_note')), findsOneWidget);
      expect(find.textContaining("If your default connection is the Internet, this also applies to devices that you haven't assigned."), findsOneWidget);
      expect(find.textContaining("While it's off or being rebuilt, the router refuses them"), findsOneWidget);
      expect(find.textContaining('every device you have not assigned to a VPN'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-123: an expired PIA registration leaves an interface that exists, sends and is never
    // answered. Badging that ACTIVE was the old lie; it now says what it is, in amber.
    testWidgets('a tunnel that is up but unanswered is not badged ACTIVE', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
        ssh,
        SlotModalMode.manage,
        _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}, active: {1}, answering: const {}),
        c,
      ));
      await _open(tester);

      expect(find.text('● UP, NO ANSWER'), findsOneWidget);
      expect(find.text('● ACTIVE'), findsNothing);
      final badge = tester.widget<SlotBadge>(find.byType(SlotBadge).first);
      expect(badge.text, kWarn, reason: 'amber: neither healthy nor stopped');

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a tunnel answered inside the window keeps ACTIVE', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
        ssh,
        SlotModalMode.manage,
        _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}, active: {1}, answering: {1}),
        c,
      ));
      await _open(tester);

      expect(find.text('● ACTIVE'), findsOneWidget);
      expect(find.text('● UP, NO ANSWER'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-124: the app already waited for the interface to go and wrote a line in the app log when
    // it did not. The screen behind that still badges the slot as up, so it has to say so too.
    testWidgets('a disable that leaves the interface up says so on screen', (tester) async {
      final c = _controller();
      // The interface never leaves `ip -o link show up`, which is the case being tested.
      final ssh = RecordingSSHClient(responder: (cmd) => cmd == 'ip -o link show up' ? 'wgc1' : '');
      await tester.pumpWidget(_host(
        ssh,
        SlotModalMode.manage,
        _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}, active: {1}),
        c,
      ));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();
      await tester.tap(_inDialog('DISABLE'));
      await tester.pumpAndSettle();

      expect(find.textContaining('still up on the router'), findsOneWidget);
      expect(c.log.any((e) => e.message.contains('is still up after the stop')), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('ENABLE leaves a slot whose interface is up alone', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(
        responder: (cmd) {
          if (cmd.contains('ip -o link show up')) return 'wgc2';
          if (cmd.contains('ping')) return 'OK';
          if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
          if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
          return '';
        },
      );
      await tester.pumpWidget(
        _host(
          ssh,
          SlotModalMode.manage,
          // wgc5 reports enabled:false yet its interface is up.
          _slots(
            {5: _slot(5, desc: 'aus_perth'), 2: _slot(2, desc: 'us_east')},
            active: {5},
          ),
          c,
        ),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(ssh.ran('nvram set wgc2_enable=1'), isTrue); // target enabled
      expect(ssh.ran('nvram set wgc5_enable=0'), isFalse); // the other tunnel keeps running

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // Reported: after DISABLE the ACTIVE badge stayed until the modal was reopened, because the
    // refresh read `wg show interfaces` before the router had finished stopping the tunnel.
    testWidgets('the badge clears after DISABLE without reopening the modal', (tester) async {
      final c = _controller();
      var stopped = false;
      var pollsSinceStop = 0;
      final ssh = RecordingSSHClient(
        responder: (cmd) {
          // notify_rc returns immediately; the interface lingers for a moment after that, which is
          // exactly the window the old code refreshed in.
          if (cmd.contains('service') && cmd.contains('stop')) stopped = true;
          if (cmd.contains('ip -o link show up')) {
            if (!stopped) return 'wgc1';
            return pollsSinceStop++ < 2 ? 'wgc1' : '';
          }
          if (cmd.contains('wgc1_desc')) return 'pia-aus_melbourne';
          return '';
        },
      );
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'pia-aus_melbourne', enabled: true)}, active: {1}), c,
            verifyMaxAttempts: 5),
      );
      await _open(tester);
      expect(find.text('● ACTIVE'), findsOneWidget);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();
      await tester.tap(_inDialog('DISABLE'));
      await tester.pumpAndSettle();

      // Still the same open modal - no reopen.
      expect(find.text('MANAGE CONFIGURATION'), findsOneWidget);
      expect(find.text('● ACTIVE'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('no badge when nothing is up, even for a configured slot', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.manage, _slots({5: _slot(5, desc: 'aus_perth')}), c),
      );
      await _open(tester);

      expect(find.text('● ACTIVE'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  // Since 418 the slot screen is a page, so HOME is AppScaffold's own pinned full-width button
  // rather than a small right-aligned TextButton inside a card. That IS the fix for the button
  // being inconsistent between here and the device assignment screen.
  // Since 418 the slot list is a destination, not a card over the connect form it has finished
  // with. A modal says "this is a detour, you will come back"; MANAGE and WATCHDOG are where the
  // user was going, and the form behind them was spent.
  group('full screen, not a dialog', () {
    testWidgets('the slot list is a page with the shared chrome', (tester) async {
      final c = _controller();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({1: _slot(1, desc: 'pia-aus')}), c),
      );
      await _open(tester);

      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(AppScaffold), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    // Reported from a tablet: with the card gone the slot rows sat alone at the far left of a very
    // wide line. The cap is the width the card had, so a phone - narrower than 480 - is unchanged.
    testWidgets('content is capped and centred on a wide screen', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = _controller();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({1: _slot(1, desc: 'pia-aus')}), c),
      );
      await _open(tester);

      final row = tester.getRect(find.byKey(const Key('slot_row_1')));
      expect(row.width, lessThanOrEqualTo(kFormMaxWidth));
      // Centred: the margins either side match, rather than everything being pushed left.
      expect(row.left, closeTo(1200 - row.right, 1.0));

      await tester.pumpWidget(const SizedBox());
    });

    // HOUSE STYLE: HOME is the same control on every screen, so it is the same SIZE on every
    // screen. The body is capped on a tablet; the chrome is not. Reported from a tablet in 425,
    // where HOME was full width on ABOUT and DEVICE ASSIGNMENT and 480-wide here.
    testWidgets('HOME is full width even though the body is capped', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = _controller();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({1: _slot(1, desc: 'pia-aus')}), c),
      );
      await _open(tester);

      final home = tester.getRect(find.byKey(const Key('screen_close')));
      final row = tester.getRect(find.byKey(const Key('slot_row_1')));
      expect(row.width, lessThanOrEqualTo(kFormMaxWidth), reason: 'the body is still capped');
      expect(home.width, greaterThan(kFormMaxWidth), reason: 'the chrome is not');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('it does not stack a modal depth, because it is a screen', (tester) async {
      final c = _controller();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({1: _slot(1, desc: 'pia-aus')}), c),
      );
      await _open(tester);

      // modalDepth exists so the error presenter knows something is stacked OVER a screen.
      expect(c.modalDepth, 0);

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('HOME button', () {
    for (final mode in SlotModalMode.values) {
      testWidgets('is the shared AppScaffold button, teal and pinned, in ${mode.name} mode', (tester) async {
        final c = _controller();
        addTearDown(c.dispose);
        await tester.pumpWidget(
          _host(RecordingSSHClient(responder: (_) => ''), mode, _slots({1: _slot(1, desc: 'pia-aus')}), c),
        );
        await _open(tester);

        final home = tester.widget<OutlinedButton>(find.byKey(const Key('screen_close')));
        expect(home.style?.foregroundColor?.resolve({}), kHighlight);
        expect(home.style?.foregroundColor?.resolve({}), isNot(kMuted));
        // Outside the scroll view, so it cannot be scrolled away from or clip the buttons above it.
        expect(
          find.ancestor(of: find.byKey(const Key('screen_close')), matching: find.byType(SingleChildScrollView)),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('DISABLE gating', () {
    Future<OutlinedButton> disableBtn(WidgetTester tester, SlotInfo slot, {Set<int> active = const {}}) async {
      final c = _controller();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({1: slot}, active: active), c),
      );
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      return _btn(tester, 'slot_disable');
    }

    testWidgets('live for an enabled slot', (tester) async {
      final b = await disableBtn(tester, _slot(1, desc: 'pia-aus', enabled: true), active: {1});
      expect(b.onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('greyed once the slot is down', (tester) async {
      final b = await disableBtn(tester, _slot(1, desc: 'pia-aus'));
      expect(b.onPressed, isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('greyed for an empty slot', (tester) async {
      final b = await disableBtn(tester, _slot(1));
      expect(b.onPressed, isNull);
      await tester.pumpWidget(const SizedBox());
    });

    // The flag and the interface can disagree. Gating on the flag alone would strand a user with a
    // running tunnel and no way to stop it.
    testWidgets('live when the interface is up even though the flag reads 0', (tester) async {
      final b = await disableBtn(tester, _slot(1, desc: 'pia-aus'), active: {1});
      expect(b.onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  // Slots run concurrently now. Stock caps how many via vpnc_max_conn; Merlin has no cap.
  group('concurrency gate', () {
    /// [maxConn] is what the router says NOW, which is what the gate reads (ID-147).
    RecordingSSHClient enableReady({String maxConn = ''}) => RecordingSSHClient(
          responder: (cmd) {
            if (cmd == 'nvram get vpnc_max_conn') return maxConn;
            if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
            if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
            if (cmd.contains('ip -o link show up')) return 'wgc3';
            if (cmd.contains('ping')) return 'OK';
            return '';
          },
        );

    Future<void> tapEnable(WidgetTester tester, int row) async {
      await tester.tap(find.byKey(Key('slot_row_$row')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();
    }

    testWidgets('a second slot is allowed under the stock cap of 2', (tester) async {
      final c = _controller();
      final ssh = enableReady();
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.manage,
            _slots({1: _slot(1, desc: 'a', enabled: true), 3: _slot(3, desc: 'b')}, active: {1}, maxActive: 2), c),
      );
      await _open(tester);
      await tapEnable(tester, 3);

      expect(find.text('VPN limit reached'), findsNothing);
      expect(ssh.ran('nvram set wgc3_enable=1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a third slot is refused with the ASUS-limit dialog and no router write', (tester) async {
      final c = _controller();
      final ssh = enableReady();
      await tester.pumpWidget(
        _host(
            ssh,
            SlotModalMode.manage,
            _slots({1: _slot(1, desc: 'a', enabled: true), 2: _slot(2, desc: 'b', enabled: true), 3: _slot(3, desc: 'c')},
                active: {1, 2}, maxActive: 2),
            c),
      );
      await _open(tester);
      await tapEnable(tester, 3);

      expect(find.text('VPN limit reached'), findsOneWidget);
      expect(find.textContaining('at most 2 WireGuard VPNs'), findsOneWidget);
      expect(find.textContaining('Disable another slot'), findsOneWidget);
      expect(ssh.ran('nvram set wgc3_enable=1'), isFalse); // nothing was written
      expect(ssh.ran('nvram set wgc1_enable=0'), isFalse); // and nothing was torn down
      // Reported: the refusal used to arrive AFTER the ping-target prompt. The gate needs no
      // router round trip, so it comes first - and nothing is read from the router either.
      expect(find.text('Connectivity check targets'), findsNothing);
      expect(ssh.ran('nvram get wgc3_wd_primary_ip'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('the cap follows the router, not a hardcoded 2', (tester) async {
      final c = _controller();
      final ssh = enableReady(maxConn: '1');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.manage,
            _slots({1: _slot(1, desc: 'a', enabled: true), 3: _slot(3, desc: 'b')}, active: {1}, maxActive: 1), c),
      );
      await _open(tester);
      await tapEnable(tester, 3);

      expect(find.textContaining('at most 1 WireGuard VPNs'), findsOneWidget);
      expect(ssh.ran('nvram set wgc3_enable=1'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // ID-147: raised in SETTINGS, the limit here stayed at its old value until the screen was
    // left and entered again.
    testWidgets('the cap is read when it is checked, not when the list was loaded', (tester) async {
      final c = _controller();
      final ssh = enableReady(maxConn: '3');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.manage,
            _slots({1: _slot(1, desc: 'a', enabled: true), 3: _slot(3, desc: 'b')}, active: {1}, maxActive: 1), c),
      );
      await _open(tester);
      await tapEnable(tester, 3);

      expect(find.text('VPN limit reached'), findsNothing);
      expect(ssh.ran('nvram set wgc3_enable=1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // Re-enabling a slot that is already up must not count itself against the cap.
    testWidgets('the target slot is excluded from the count', (tester) async {
      final c = _controller();
      final ssh = enableReady();
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.manage, _slots({3: _slot(3, desc: 'b')}, active: {3}, maxActive: 1), c),
      );
      await _open(tester);
      await tapEnable(tester, 3);

      expect(find.text('VPN limit reached'), findsNothing);
      expect(ssh.ran('nvram set wgc3_enable=1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('Merlin has no cap, so any number may be enabled', (tester) async {
      final c = _controller();
      final ssh = enableReady();
      await tester.pumpWidget(
        _host(
            ssh,
            SlotModalMode.manage,
            // maxActive omitted => null => unlimited, which is what fetchSlots reports on Merlin.
            _slots({1: _slot(1, desc: 'a', enabled: true), 2: _slot(2, desc: 'b', enabled: true), 3: _slot(3, desc: 'c')},
                active: {1, 2}),
            c),
      );
      await _open(tester);
      await tapEnable(tester, 3);

      expect(find.text('VPN limit reached'), findsNothing);
      expect(ssh.ran('nvram set wgc3_enable=1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  group('round-2 behaviours', () {
    testWidgets('manage ENABLE is greyed when the slot is already enabled', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      expect(_btn(tester, 'slot_enable').onPressed, isNull); // already active
      expect(_btn(tester, 'slot_disable').onPressed, isNotNull);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('manage ENABLE leaves the previously-active interface (and its watchdog) running', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(
        responder: (cmd) {
          if (cmd.contains('wd_primary_ip')) return '8.8.8.8';
          if (cmd.contains('wd_secondary_ip')) return '1.1.1.1';
          if (cmd.contains('ip -o link show up')) return 'wgc2';
          if (cmd.contains('ping')) return 'OK';
          return '';
        },
      );
      await tester.pumpWidget(
        _host(
          ssh,
          SlotModalMode.manage,
          _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true, watchdog: true), 2: _slot(2, desc: 'us_east')}, active: {1}),
          c,
        ),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_enable')));
      await tester.tap(find.byKey(const Key('slot_enable')));
      await tester.pumpAndSettle();

      expect(ssh.ran('nvram set wgc2_enable=1'), isTrue); // target enabled
      // Slots now run side by side, so nothing else is torn down.
      expect(ssh.ran('cru d watchdog_wgc1'), isFalse);
      expect(ssh.ran('nvram set wgc1_enable=0'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('manage DELETE confirm names the VPN being deleted', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_delete')));
      await tester.tap(find.byKey(const Key('slot_delete')));
      await tester.pumpAndSettle();

      // One line, naming the slot and its region - no explanatory body repeating it.
      expect(find.text('Delete VPN wgc1:aus_melbourne?'), findsOneWidget);
      expect(find.textContaining('configuration on the router'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // Since 418 HOME goes to the main menu rather than merely closing a card, because the slot
    // list is a page. navigateToDestination no-ops when the controller already names the target,
    // so the destination has to be what DestinationObserver would have set - manage_router.
    testWidgets('HOME leaves the slot list for the main menu', (tester) async {
      final c = _controller()..currentDestination = AppDestination.manageRouter;
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne')}), c));
      await _open(tester);
      expect(find.text('MANAGE CONFIGURATION'), findsOneWidget);

      await tester.tap(find.byKey(const Key('screen_close')));
      await tester.pumpAndSettle();

      expect(find.text('MANAGE CONFIGURATION'), findsNothing);
      expect(find.byType(MainMenuScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    // CREATE/EDIT must stay live on an empty slot — that is the CREATE half of the action.
    testWidgets('watchdog DELETE is greyed for an empty slot but CREATE/EDIT is not', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.watchdog, _slots({}), c)); // all empty
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      expect(_btn(tester, 'slot_delete').onPressed, isNull);
      expect(_btn(tester, 'slot_edit').onPressed, isNotNull);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('watchdog DELETE confirm says the VPN goes too', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
        _host(ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c),
      );
      await _open(tester);

      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_delete')));
      await tester.tap(find.byKey(const Key('slot_delete')));
      await tester.pumpAndSettle();

      // The old wording buried the consequence in a second line; the question carries it now.
      expect(find.text('Delete watchdog and VPN wgc1:aus_melbourne?'), findsOneWidget);
      expect(find.textContaining('underlying region'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  // ID-993: every popup of the shared screen opened MANAGE's README section, WATCHDOG's included.
  group('a popup\'s HELP opens its own screen\'s section', () {
    for (final (mode, button, anchor) in [
      (SlotModalMode.watchdog, 'slot_delete', 'help-watchdog'),
      (SlotModalMode.watchdog, 'slot_wd_disable', 'help-watchdog'),
      (SlotModalMode.manage, 'slot_delete', 'help-manage'),
      (SlotModalMode.manage, 'slot_disable', 'help-manage'),
    ]) {
      testWidgets('${mode.name} $button', (tester) async {
        final c = _controller();
        final ssh = RecordingSSHClient(responder: (_) => '');
        final slot = _slot(1, desc: 'aus_melbourne', watchdog: mode == SlotModalMode.watchdog, enabled: true);
        await tester.pumpWidget(_host(ssh, mode, _slots({1: slot}, active: {1}), c));
        await _open(tester);
        await tester.tap(find.byKey(const Key('slot_row_1')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(Key(button)));
        await tester.tap(find.byKey(Key(button)));
        await tester.pumpAndSettle();

        final help = find.descendant(of: find.byType(AlertDialog), matching: find.byType(HelpButton));
        expect(tester.widget<HelpButton>(help).anchor, anchor);

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });
    }
  });

  // GATED is create or change; FREE is remove. A locked user can always undo, never build.
  // Each case below is a one-line change away from being wrong, and a wrong one either traps
  // someone's router behind a purchase or gives the product away.
  group('what a locked user can do', () {
    setUp(() => Entitlement.debugSetUnlocked(false));
    tearDown(() => Entitlement.debugSetUnlocked(null));

    testWidgets('manage: CREATE, ENABLE and EDIT open the paywall; DISABLE and DELETE just work', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(
          _host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}, active: {1}), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();

      for (final key in ['slot_create', 'slot_enable', 'slot_edit']) {
        // ENABLE is greyed on an active slot for its own reasons, so only assert the live ones.
        final b = _btn(tester, key);
        if (b.onPressed == null) continue;
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('paywall_buy')), findsOneWidget, reason: key);
        await tester.ensureVisible(find.byKey(const Key('paywall_close')));
        await tester.tap(find.byKey(const Key('paywall_close')));
        await tester.pumpAndSettle();
      }

      // Nothing reached the router: the paywall stands in FRONT of the work, not after it.
      expect(ssh.ran('nvram set wgc1_enable=1'), isFalse);

      // DISABLE is free. Never trap a running tunnel behind a purchase.
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paywall_buy')), findsNothing);
      await tester.tap(_inDialog('DISABLE'));
      await tester.pumpAndSettle();
      expect(ssh.ran('nvram set wgc1_enable=0'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('watchdog: CREATE/EDIT opens the paywall, DELETE and the log do not', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(
          ssh, SlotModalMode.watchdog, _slots({1: _slot(1, desc: 'aus_melbourne', watchdog: true)}), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('slot_edit')));
      await tester.tap(find.byKey(const Key('slot_edit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
      // The watchdog pitch has to do the selling: a locked WATCHDOG screen shows nothing to look at.
      expect(find.textContaining('it gets a new one, rebuilds the tunnel and emails you'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('paywall_close')));
      await tester.tap(find.byKey(const Key('paywall_close')));
      await tester.pumpAndSettle();

      // Stopping and removing stay free: never trap a script on someone's router.
      await tester.ensureVisible(find.byKey(const Key('slot_wd_disable')));
      await tester.tap(find.byKey(const Key('slot_wd_disable')));
      await tester.pumpAndSettle();
      // Its own confirmation, not a paywall.
      expect(find.byKey(const Key('paywall_buy')), findsNothing);
      expect(find.text('Disable watchdog wgc1?'), findsOneWidget);
      await tester.tap(_inDialog('DISABLE'));
      await tester.pumpAndSettle();
      expect(ssh.ran('cru d watchdog_wgc1'), isTrue);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a button greyed for its OWN reasons stays greyed, it does not become a sales pitch', (tester) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (_) => '');
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({}), c));
      await _open(tester);

      // No slot selected: every action is meaningless, so none may offer to sell anything.
      for (final key in ['slot_create', 'slot_enable', 'slot_edit', 'slot_disable', 'slot_delete']) {
        expect(_btn(tester, key).onPressed, isNull, reason: key);
      }

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  // ID-213: a DISABLE leaves the devices pinned to the slot with no internet, and says so first.
  group('DISABLE names the devices it will cut off', () {
    test('one device, several, none, and a list that could not be read', () {
      expect(pinnedDeviceWarning(['Study PC']),
          'Study PC will have no internet until you ENABLE this VPN or move it in DEVICES.');
      expect(pinnedDeviceWarning(['Study PC', 'TV-Lounge']),
          'Study PC and TV-Lounge will have no internet until you ENABLE this VPN or move them in DEVICES.');
      expect(pinnedDeviceWarning(const []), isNull);
      expect(pinnedDeviceWarning(null),
          'Any device assigned to this VPN will have no internet until you ENABLE it or move the device in DEVICES.');
    });

    testWidgets('on stock the confirmation names them, before anything is sent', (tester) async {
      useStock();
      addTearDown(useMerlin);
      final c = _controller();
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd == kDeviceSourcesCommand) {
          return [
            '',
            '<AA:BB:CC:DD:EE:01>192.168.1.30>>',
            '<Study PC>AA:BB:CC:DD:EE:01>0>0>>',
            '',
            '{"AA:BB:CC:DD:EE:01":{"name":"","online":1}}',
            '',
            '',
          ].join('\n$kSourceSeparator\n');
        }
        if (cmd == 'nvram get vpnc_clientlist') return 'pia-aus_melbourne>WireGuard>1>>pw>1>9>>>0>0>cfg-pia-wg';
        if (cmd == 'nvram get vpnc_dev_policy_list') return '1>192.168.1.30>>9>';
        return '';
      });
      await tester.pumpWidget(_host(ssh, SlotModalMode.manage, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slot_disable')));
      await tester.tap(find.byKey(const Key('slot_disable')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('confirm_warning'))).textSpan!.toPlainText(),
          startsWith('Study PC will have no internet until you ENABLE this VPN'));
      expect(ssh.ran('nvram set wgc1_enable=0'), isFalse);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  // ID-636: on Merlin a slot that lists an address the router also uses for its own lookups is the one that carries
  // them; stopped, the hold refuses them, so DISABLE says so, and DELETE says they then leave by the internet.
  group("DISABLE and DELETE name the router's own lookups when the slot shares the router's DNS (ID-636)", () {
    const router = {'9.9.9.9', '149.112.112.112'};

    test('DISABLE: the router refuses them while the VPN is down, and what fails', () {
      useMerlin();
      expect(routerDnsWarning(slotDns: '9.9.9.9, 149.112.112.112', routerDns: router, deleting: false),
          "The router also uses this VPN's DNS servers, 149.112.112.112 and 9.9.9.9. While the VPN is off, the router and "
          "devices that use its DNS can't look up names.");
      expect(routerDnsWarning(slotDns: '9.9.9.9, 8.8.8.8', routerDns: router, deleting: false),
          startsWith("The router also uses this VPN's DNS server, 9.9.9.9. While the VPN is off"));
    });

    test('DELETE: nothing carries them afterwards, so they leave by the internet from the home address', () {
      useMerlin();
      expect(routerDnsWarning(slotDns: '9.9.9.9', routerDns: router, deleting: true),
          "The router also uses this VPN's DNS server, 9.9.9.9. After this, its lookups go over your internet connection, "
          'without a VPN.');
    });

    test('nothing shared, nothing to say; and stock has no hold, so it says nothing', () {
      useMerlin();
      expect(routerDnsWarning(slotDns: '1.1.1.1, 1.0.0.1', routerDns: router, deleting: false), isNull);
      expect(routerDnsWarning(slotDns: '', routerDns: router, deleting: false), isNull);
      expect(routerDnsWarning(slotDns: '9.9.9.9', routerDns: const {}, deleting: true), isNull);
      useStock();
      addTearDown(useMerlin);
      expect(routerDnsWarning(slotDns: '9.9.9.9', routerDns: router, deleting: false), isNull);
    });

    test('the warnings that are there are joined, and none is null', () {
      expect(joinWarnings([null, null]), isNull);
      expect(joinWarnings(['a', null, 'b']), 'a\n\nb');
    });

    for (final deleting in [false, true]) {
      testWidgets('on Merlin the ${deleting ? 'DELETE' : 'DISABLE'} confirmation says it, before anything is sent', (tester) async {
        useMerlin();
        final c = _controller();
        final ssh = RecordingSSHClient(responder: (_) => '');
        await tester.pumpWidget(_host(
          ssh,
          SlotModalMode.manage,
          _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true, dns: '9.9.9.9, 149.112.112.112')}, routerDot: router),
          c,
        ));
        await _open(tester);
        await tester.tap(find.byKey(const Key('slot_row_1')));
        await tester.pump();
        final button = Key(deleting ? 'slot_delete' : 'slot_disable');
        await tester.ensureVisible(find.byKey(button));
        await tester.tap(find.byKey(button));
        await tester.pumpAndSettle();

        final text = tester.widget<Text>(find.byKey(const Key('confirm_warning'))).textSpan!.toPlainText();
        expect(text, contains("The router also uses this VPN's DNS servers"));
        expect(text, deleting ? contains('its lookups go over your internet connection') : contains("can't look up names"));
        expect(ssh.ran('nvram set wgc1_enable=0'), isFalse, reason: 'asked first');

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });
    }
  });

  // ID-289: DELETE moved the pinned devices to the Internet and listed them only in APP LOG, after.
  group('DELETE names the devices it will move to the Internet', () {
    test('one device, several, none, and a list that could not be read', () {
      expect(movedDeviceWarning(['Study PC']),
          'Study PC will be moved to the Internet, with no VPN. Pick another VPN for it in DEVICES.');
      expect(movedDeviceWarning(['Study PC', 'TV-Lounge']),
          'Study PC and TV-Lounge will be moved to the Internet, with no VPN. Pick another VPN for them in DEVICES.');
      expect(movedDeviceWarning(const []), isNull);
      expect(movedDeviceWarning(null), 'Any device assigned to this VPN will be moved to the Internet, with no VPN.');
    });

    for (final mode in SlotModalMode.values) {
      testWidgets('on stock the ${mode.name} confirmation names them, before anything is sent', (tester) async {
        useStock();
        addTearDown(useMerlin);
        final c = _controller();
        final ssh = RecordingSSHClient(responder: (cmd) {
          if (cmd == kDeviceSourcesCommand) {
            return [
              '',
              '<AA:BB:CC:DD:EE:01>192.168.1.30>>',
              '<Study PC>AA:BB:CC:DD:EE:01>0>0>>',
              '',
              '{"AA:BB:CC:DD:EE:01":{"name":"","online":1}}',
              '',
              '',
            ].join('\n$kSourceSeparator\n');
          }
          if (cmd == 'nvram get vpnc_clientlist') return 'pia-aus_melbourne>WireGuard>1>>pw>1>9>>>0>0>cfg-pia-wg';
          if (cmd == 'nvram get vpnc_dev_policy_list') return '1>192.168.1.30>>9>';
          return '';
        });
        await tester.pumpWidget(_host(ssh, mode, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}), c));
        await _open(tester);
        await tester.tap(find.byKey(const Key('slot_row_1')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('slot_delete')));
        await tester.tap(find.byKey(const Key('slot_delete')));
        await tester.pumpAndSettle();

        expect(tester.widget<Text>(find.byKey(const Key('confirm_warning'))).textSpan!.toPlainText(),
            startsWith('Study PC will be moved to the Internet, with no VPN.'));
        // R4: the move itself in red, the rest in amber.
        final spans = <TextSpan>[];
        tester.widget<Text>(find.byKey(const Key('confirm_warning'))).textSpan!.visitChildren((s) {
          if (s is TextSpan && s.text != null) spans.add(s);
          return true;
        });
        expect(spans.firstWhere((s) => s.text == kMovedPhrase).style?.color, kError);
        expect(ssh.commands.any((x) => x.contains('nvram unset') || x.contains('stop_vpnc')), isFalse);

        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });
    }
  });

  // ID-1302: with the default connection off, a device that isn't pinned uses the internet with no VPN (measured on stock
  // on 2026-12-28), and neither confirmation said so.
  group("DISABLE and DELETE say what happens to devices that aren't pinned", () {
    const disabling = "This is your default connection. While it's off, devices you haven't assigned will use the Internet "
        'without a VPN.';
    const deletingIt = "Your default connection will change to Internet, so devices you haven't assigned will have no VPN.";

    test('the default, another VPN, and a router that could not be read', () {
      expect(defaultConnectionWarning(true, deleting: false), disabling);
      expect(defaultConnectionWarning(true, deleting: true), deletingIt);
      expect(defaultConnectionWarning(false, deleting: false), isNull);
      expect(defaultConnectionWarning(false, deleting: true), isNull);
      expect(defaultConnectionWarning(null, deleting: false),
          "If this is your default connection, devices you haven't assigned will use the Internet without a VPN while it's off.");
      expect(defaultConnectionWarning(null, deleting: true),
          "If this is your default connection, it will change to Internet, and devices you haven't assigned will have no VPN.");
    });

    /// What the router answers: wgc1 and wgc5 are there, and [defaultSlot] is the default connection.
    String answer(String cmd, {required bool stock, required int defaultSlot}) {
      const clientlist = 'pia-aus_melbourne>WireGuard>1>>pw>1>9>>>0>0>cfg-pia-wg<pia-nz>WireGuard>5>>pw>1>5>>>0>0>cfg-pia-wg';
      if (cmd == 'nvram get vpnc_clientlist') return clientlist;
      if (cmd != kDefaultConnectionCommand) return '';
      const m = '@@CFGPIAWG-DEFAULT@@';
      return [
        stock ? '' : 'merlin',
        stock ? '${10 - defaultSlot}' : '',
        stock ? clientlist : '',
        stock ? '' : '<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC$defaultSlot',
        '192.168.1.1',
        '255.255.255.0',
        '',
        '',
        '',
      ].map((p) => '$m\n$p\n').join() + m;
    }

    /// The warning the [button]'s confirmation shows for wgc1, or null when it shows none.
    Future<String?> warningFor(WidgetTester tester, SlotModalMode mode, String button, String Function(String) router) async {
      final c = _controller();
      final ssh = RecordingSSHClient(responder: router);
      await tester.pumpWidget(_host(ssh, mode, _slots({1: _slot(1, desc: 'aus_melbourne', enabled: true)}), c));
      await _open(tester);
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(Key(button)));
      await tester.tap(find.byKey(Key(button)));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget, reason: 'the confirmation itself');
      expect(ssh.commands.any((x) => x.contains('nvram set') || x.contains('nvram unset') || x.contains('service ')), isFalse,
          reason: 'asked first');
      final warning = find.byKey(const Key('confirm_warning'));
      final text = warning.evaluate().isEmpty ? null : tester.widget<Text>(warning).textSpan!.toPlainText();
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      return text;
    }

    for (final stock in [true, false]) {
      for (final (mode, button, said) in [
        (SlotModalMode.manage, 'slot_disable', disabling),
        (SlotModalMode.manage, 'slot_delete', deletingIt),
        (SlotModalMode.watchdog, 'slot_delete', deletingIt),
      ]) {
        testWidgets('${stock ? 'stock' : 'Merlin'}, ${mode.name} $button: said for the default connection only', (tester) async {
          stock ? useStock() : useMerlin();
          addTearDown(useMerlin);
          String router(int slot, String cmd) => answer(cmd, stock: stock, defaultSlot: slot);
          expect(await warningFor(tester, mode, button, (cmd) => router(1, cmd)), said);
          expect(await warningFor(tester, mode, button, (cmd) => router(5, cmd)), isNull);
        });
      }
    }

    testWidgets("a router whose answer is cut short gets the 'if'", (tester) async {
      useStock();
      addTearDown(useMerlin);
      expect(await warningFor(tester, SlotModalMode.manage, 'slot_disable', (_) => ''),
          startsWith('If this is your default connection'));
    });
  });

  // ID-325: CREATE says so when the regions on offer come from the last list that passed.
  testWidgets('CREATE warns, before the picker, when the server list in use is the last one that passed', (tester) async {
    useMerlin();
    addTearDown(resetRouterFirmware);
    final c = _controller();
    await tester.pumpWidget(_host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({}), c,
        pia: _FallbackPia()));
    await _open(tester);
    await tester.tap(find.byKey(const Key('slot_row_2')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('slot_create')));
    await tester.tap(find.byKey(const Key('slot_create')));
    await tester.pumpAndSettle();

    expect(find.text('Warning'), findsOneWidget);
    expect(find.textContaining('the last list that passed, from 2026-10-01'), findsOneWidget);
    expect(find.textContaining('might have been tampered with'), findsOneWidget);
    expect(c.log.any((e) => e.message.contains('the last list that passed, from 2026-10-01')), isTrue);

    await tester.tap(find.byKey(const Key('error_ok')));
    await tester.pumpAndSettle();
    expect(find.text('aus_melbourne'), findsWidgets, reason: 'the picker follows, on the last list that passed');

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('CREATE says nothing when the server list passed', (tester) async {
    useMerlin();
    addTearDown(resetRouterFirmware);
    final c = _controller();
    await tester.pumpWidget(_host(RecordingSSHClient(responder: (_) => ''), SlotModalMode.manage, _slots({}), c));
    await _open(tester);
    await tester.tap(find.byKey(const Key('slot_row_2')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('slot_create')));
    await tester.tap(find.byKey(const Key('slot_create')));
    await tester.pumpAndSettle();

    expect(find.text('Warning'), findsNothing);
    expect(find.text('aus_melbourne'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
