// test/widgets/device_assignment_screen_test.dart - the assignment screen over a fake router.
//
// The checks that matter are the ones a hardware run would only catch late: nothing is written
// until APPLY, a device with no address cannot be picked at all, and a device belonging to a VPN
// this app does not manage is named rather than shown as unassigned.
//
// MACs are invented - see test/unit/no_lan_identifiers_test.dart.
import 'dart:async';
import 'dart:typed_data';

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/device_assignment_service.dart';
import 'package:cfg_pia_wg/entitlement.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_session.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_scaffold.dart';
import 'package:cfg_pia_wg/widgets/applying_panel.dart';
import 'package:cfg_pia_wg/widgets/device_assignment_screen.dart';
import 'package:cfg_pia_wg/widgets/help_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

const _clientlist = 'pia-aus_melbourne>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg'
    '<pia-aus_perth>WireGuard>5>>password>1>5>>>0>0>cfg-pia-wg'
    '<office>OpenVPN>1>>password>1>3>>>0>0>';

const _policyList = '1>192.168.1.50>>3>';
const _staticlist = '<11:22:33:44:55:66>192.168.1.20>>Box';
const _cfgDeviceList = '<RT-ABCD>192.168.1.1>AA:BB:CC:DD:EE:FF>1';

// Box is reserved and online. Laptop is unreserved and on the OpenVPN profile. Ghost is offline,
// has no cached address at all so it cannot be assigned, and carries a locally-administered MAC -
// one device per exceptional state, so each tag is tested in isolation.
const _clJson = '{'
    '"11:22:33:44:55:66":{"name":"box","online":1},'
    '"44:55:66:77:88:99":{"name":"laptop","online":1},'
    '"22:33:44:55:66:77":{"name":"ghost","online":0}}';

const _cache = '{'
    '"maclist":["11:22:33:44:55:66"],'
    '"ClientAPILevel":"5",'
    '"11:22:33:44:55:66":{"nickName":"Box","ip":"192.168.1.20","isOnline":"1"},'
    '"44:55:66:77:88:99":{"nickName":"Laptop","ip":"192.168.1.50","isOnline":"1"}}';

const _sep = '@@CFGPIAWG@@';

String _blob({String policy = _policyList, String defaultKey = '9', String? rules, String? ipv6}) => [
      '', _clientlist, policy, defaultKey, _staticlist, '', _cfgDeviceList, _clJson, _cache, '',
      // `ip rule show` since ID-319 and `ipv6_service` since ID-317, after the parental controls.
      if (rules != null || ipv6 != null) ...[rules ?? '', ipv6 ?? '', ''],
    ].join('\n$_sep\n');

/// The tunnel check's one round trip: the up interfaces, the router clock (10000), then each slot the
/// command asks about, in its order.
String _health(String cmd, Map<int, int> handshakes) => [
      '',
      '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>',
      '10000',
      for (final m in RegExp(r'wg show wgc(\d) latest-handshakes').allMatches(cmd))
        handshakes.containsKey(int.parse(m.group(1)!)) ? 'peerkey=\t${handshakes[int.parse(m.group(1)!)]}' : '',
      '',
    ].join('\n$_sep\n');

RecordingSSHClient _router({
  String policy = _policyList,
  String defaultKey = '9',
  // wgc1's server answered 50 seconds ago on the router clock.
  Map<int, int> handshakes = const {1: 9950},
  String? rules,
  String? ipv6,
}) =>
    RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('cfg_device_list')) return _blob(policy: policy, defaultKey: defaultKey, rules: rules, ipv6: ipv6);
      // Before the plain interface check below: the tunnel check's round trip contains that command.
      if (cmd.contains('latest-handshakes')) return _health(cmd, handshakes);
      if (cmd == 'nvram get vpnc_dev_policy_list') return policy;
      if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
      if (cmd == 'nvram get dhcp_staticlist') return _staticlist;
      // wgc1 up, wgc5 down - so the picker has one of each to tag. `ip -o link show up` is the
      // only correct liveness check: a WireGuard device reads state UNKNOWN while it is up.
      if (cmd.contains('ip -o link show up')) return '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>';
      return '';
    });

Widget _wrap(RecordingSSHClient ssh, {DeviceAssignmentService Function(SSHClient)? serviceFactory}) => SessionScope(
      controller: SessionController(),
      child: MaterialApp(
        home: Scaffold(
          body: DeviceAssignmentScreen(testClientFactory: (_, _, _) async => ssh, serviceFactory: serviceFactory),
        ),
      ),
    );

Future<RecordingSSHClient> _pumpConnected(WidgetTester tester,
    {RecordingSSHClient? router, DeviceAssignmentService Function(SSHClient)? serviceFactory}) async {
  final ssh = router ?? _router();
  await tester.pumpWidget(_wrap(ssh, serviceFactory: serviceFactory));
  await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
  await tester.enterText(find.byType(TextFormField).at(1), 'admin');
  await tester.enterText(find.byType(TextFormField).at(2), 'pw');
  await tester.pump();
  await tester.tap(find.byKey(const Key('device_connect')));
  await tester.pumpAndSettle();
  return ssh;
}

/// A router whose next read of the device list fails once [failNextRead] is set: the re-read APPLY
/// does afterwards.
class _FailingReRead extends RecordingSSHClient {
  _FailingReRead(String Function(String cmd) responder) : super(responder: responder);
  bool failNextRead = false;

  @override
  Future<Uint8List> run(String command,
      {Map<String, String>? environment, bool runInPty = false, bool stderr = true, bool stdout = true}) async {
    if (failNextRead && command.contains('cfg_device_list')) {
      failNextRead = false;
      throw Exception('fake-fail:re-read');
    }
    return super.run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
  }
}

/// A router that holds one command until [release] is called, to look at the screen mid-APPLY.
class _HeldRouter extends RecordingSSHClient {
  _HeldRouter({required super.responder, required this.holdOn});
  final String holdOn;
  final _gate = Completer<void>();
  void release() => _gate.complete();

  @override
  Future<Uint8List> run(String command,
      {Map<String, String>? environment, bool runInPty = false, bool stderr = true, bool stdout = true}) async {
    if (command.contains(holdOn)) await _gate.future;
    return super.run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
  }
}

void main() {
  setUp(useStock);

  // ID-285, EXT-8: the drawer sits above the navigator, so a screen picked from it mid-APPLY went on
  // top of the "Applying" dialog. The APPLY then ended with a plain pop, which closed THAT screen
  // and left the dialog up for good over a DEVICES that had finished.
  testWidgets('a screen opened over the Applying dialog stays, and the dialog still goes', (tester) async {
    final ssh = _HeldRouter(responder: _router().responder, holdOn: 'nvram set vpnc_dev_policy_list=');
    await _pumpConnected(tester, router: ssh);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_internet')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apply_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ApplyingPanel), findsOneWidget);

    // What the drawer does: push the chosen screen on the app's navigator.
    Navigator.of(tester.element(find.byType(DeviceAssignmentScreen))).push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('APP LOG', key: Key('other_screen'))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    ssh.release();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('other_screen')), findsOneWidget, reason: 'the screen the user chose is not closed');
    expect(find.byType(ApplyingPanel), findsNothing, reason: 'the dialog goes when the APPLY ends');
    expect(ssh.ran('service restart_vpnc_dev_policy'), isTrue, reason: 'and the APPLY completed');
  });

  // Reported from hardware: all three router screens flashed their login form while the session's
  // existing connection was being reused - a form asking for credentials the app already has, on a
  // screen the user is about to be taken off, with fields they might start typing into.
  testWidgets('a reconnect never shows the login form, not even for a frame', (tester) async {
    final ssh = _router();
    final c = SessionController()
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;
    addTearDown(c.dispose);

    await tester.pumpWidget(SessionScope(
      controller: c,
      child: MaterialApp(
        home: Scaffold(body: DeviceAssignmentScreen(testClientFactory: (_, _, _) async => ssh)),
      ),
    ));

    // The FIRST frame, before the post-frame reconnect has run.
    expect(find.byType(ReconnectingBody), findsOneWidget);
    expect(find.byKey(const Key('device_connect')), findsNothing);

    await tester.pumpAndSettle();
    expect(find.byType(ReconnectingBody), findsNothing);
    expect(find.byKey(const Key('device_apply')), findsOneWidget);
  });

  testWidgets('lists the devices, excluding the router', (tester) async {
    await _pumpConnected(tester);
    expect(find.textContaining('Box'), findsWidgets);
    expect(find.textContaining('Laptop'), findsWidgets);
    expect(find.textContaining('AA:BB:CC:DD:EE:FF'), findsNothing, reason: 'the router is not a device');
  });

  // ID-644: a pin on an address no device has was invisible, so one left behind when a device moved
  // kept holding the address with nothing on screen to show it.
  testWidgets('a rule for an address no device has is listed under the devices', (tester) async {
    await _pumpConnected(tester, router: _router(policy: '$_policyList<1>192.168.1.99>>9>'));
    expect(find.byKey(const Key('orphan_rules_note')), findsOneWidget);
    expect(find.textContaining('192.168.1.99'), findsWidgets);
  });

  // ID-784, 2026-11-30: the warning named the rules and offered nothing, so one could be cleared only by editing the
  // router by hand.
  group('each rule for an address no device has can be removed (ID-784)', () {
    const orphan = '192.168.1.99';

    testWidgets('the warning never comes without a REMOVE for every rule it names', (tester) async {
      await _pumpConnected(tester, router: _router(policy: '$_policyList<1>$orphan>>9><1>192.168.1.98>>9>'));
      expect(find.byKey(const Key('orphan_rules_note')), findsOneWidget);
      expect(find.byKey(const Key('orphan_remove_$orphan')), findsOneWidget);
      expect(find.byKey(const Key('orphan_remove_192.168.1.98')), findsOneWidget);
    });

    testWidgets('REMOVE stages it, APPLY lists it and writes it back unassigned, and the rest are kept', (tester) async {
      final ssh = await _pumpConnected(tester, router: _router(policy: '$_policyList<1>$orphan>>9>'));
      await tester.ensureVisible(find.byKey(const Key('orphan_remove_$orphan')));
      await tester.tap(find.byKey(const Key('orphan_remove_$orphan')));
      await tester.pumpAndSettle();
      expect(find.text('$orphan: removed when you APPLY'), findsOneWidget);
      expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      expect(find.textContaining(orphan), findsWidgets, reason: "the confirmation names the rule's address");
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();
      final write = ssh.commands.firstWhere((c) => c.startsWith('nvram set vpnc_dev_policy_list='));
      expect(write, contains('0>$orphan>>0>'), reason: 'unassigned, as an unpin writes it');
      expect(write, isNot(contains('1>$orphan>')));
    });

    testWidgets('KEEP takes the removal back, and nothing is staged', (tester) async {
      await _pumpConnected(tester, router: _router(policy: '$_policyList<1>$orphan>>9>'));
      await tester.ensureVisible(find.byKey(const Key('orphan_remove_$orphan')));
      await tester.tap(find.byKey(const Key('orphan_remove_$orphan')));
      await tester.pumpAndSettle();
      expect(find.text('KEEP'), findsOneWidget);
      await tester.tap(find.byKey(const Key('orphan_remove_$orphan')));
      await tester.pumpAndSettle();
      expect(find.text('REMOVE'), findsOneWidget);
      expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
    });
  });

  testWidgets('no such note when every rule matches a device', (tester) async {
    await _pumpConnected(tester);
    expect(find.byKey(const Key('orphan_rules_note')), findsNothing);
  });

  // ID-032: the name and its exceptions on the first line, the address and MAC on the second.
  testWidgets('tags only the exception, with the address and MAC underneath', (tester) async {
    await _pumpConnected(tester);
    // Box is reserved and online, so its first line is just its name.
    expect(find.text('Box'), findsOneWidget);
    expect(find.text('192.168.1.20 11:22:33:44:55:66'), findsOneWidget);
    // Laptop has no reservation.
    expect(find.text('Laptop - DHCP'), findsOneWidget);
    expect(find.text('192.168.1.50 44:55:66:77:88:99'), findsOneWidget);
    // Ghost is offline, has no address anywhere, and its address is locally administered: the tags share a bar.
    expect(find.text('ghost - offline | random MAC'), findsOneWidget);
    expect(find.text('22:33:44:55:66:77'), findsOneWidget, reason: 'no address is known, so the MAC alone');
  });

  testWidgets('a device with NO ADDRESS cannot be assigned', (tester) async {
    // The policy record is keyed by IP, so there is nothing that could be written for it. Listing
    // it but disabling the picker is honest; hiding it would be a silent hole in the list.
    await _pumpConnected(tester);
    expect(find.text('connect this device once to assign it'), findsOneWidget);
    // ID-283: the address line's colour, not kHint, which was almost unreadable on a dimmed row.
    expect(tester.widget<Text>(find.text('connect this device once to assign it')).style?.color, kMuted);
    expect(find.byKey(const Key('row_22:33:44:55:66:77')), findsNothing);
  });

  testWidgets('a device on a VPN we do not manage is NAMED, not shown as unassigned', (tester) async {
    await _pumpConnected(tester);
    expect(find.text('OpenVPN, not app managed'), findsOneWidget);
  });

  testWidgets('the default connection is shown at the top with its explanation', (tester) async {
    await _pumpConnected(tester);
    expect(find.text('Default connection'), findsOneWidget);
    expect(find.textContaining('never falls back to it'), findsOneWidget);
    expect(find.textContaining('fall back to it if their tunnel drops'), findsNothing, reason: 'false since the guard (ID-340)');
    expect(find.text('wgc1:pia-aus_melbourne'), findsWidgets);
  });

  // ID-317: the app does not support IPv6, and a pinned device's IPv6 leaves outside its tunnel.
  testWidgets('with IPv6 on in the router, DEVICES says what that means for assigned devices', (tester) async {
    await _pumpConnected(tester, router: _router(ipv6: 'dhcp6'));
    expect(find.byKey(const Key('ipv6_warning')), findsOneWidget);
  });

  testWidgets('with IPv6 off, or not read, there is no IPv6 warning', (tester) async {
    await _pumpConnected(tester, router: _router(ipv6: 'disabled'));
    expect(find.byKey(const Key('ipv6_warning')), findsNothing);
  });

  testWidgets('a default connection of INTERNET reads as Internet, not "profile 0"', (tester) async {
    // Index 0 is the WAN and no vpnc_clientlist record carries it, so the lookup fell through to
    // its "unknown profile" branch. Reported from B8 on 2026-09-08.
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('cfg_device_list')) {
        return ['', _clientlist, _policyList, '0', _staticlist, '', _cfgDeviceList, _clJson, _cache, '']
            .join('\n$_sep\n');
      }
      if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
      if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
      return '';
    });
    await tester.pumpWidget(_wrap(ssh));
    await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('device_connect')));
    await tester.pumpAndSettle();

    expect(find.text('Internet'), findsOneWidget);
    expect(find.textContaining('profile 0'), findsNothing);
  });

  // ID-090: the pair is a row at every width. It used to reflow to a stack, and did so exactly in
  // the idle state, because APPLY 0 CHANGES is the widest label the screen ever shows.
  testWidgets('DISCARD and APPLY sit side by side with nothing staged', (tester) async {
    await _pumpConnected(tester);

    final discard = tester.getRect(find.byKey(const Key('device_discard')));
    final apply = tester.getRect(find.byKey(const Key('device_apply')));
    expect(find.text('APPLY 0 CHANGES'), findsOneWidget, reason: 'the idle label, the widest one');
    expect(apply.top, moreOrLessEquals(discard.top, epsilon: 0.5), reason: 'one row, not a stack');
    expect(apply.left, greaterThan(discard.right), reason: 'APPLY sits to the right of DISCARD');
    expect(apply.width, moreOrLessEquals(discard.width, epsilon: 0.5), reason: 'equal halves');
  });

  testWidgets('staged changes can be discarded in one go', (tester) async {
    await _pumpConnected(tester);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('device_discard'))).onPressed, isNull,
        reason: 'shown, but nothing is staged to discard yet');

    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();
    expect(find.text('APPLY 1 CHANGE'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('device_discard')));
    await tester.tap(find.byKey(const Key('device_discard')));
    await tester.pumpAndSettle();
    expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
  });

  testWidgets('APPLY is disabled until something is staged, and counts changes', (tester) async {
    await _pumpConnected(tester);
    final apply = find.byKey(const Key('device_apply'));
    expect(tester.widget<OutlinedButton>(apply).onPressed, isNull);
    expect(find.text('APPLY 0 CHANGES'), findsOneWidget);

    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();

    expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(apply).onPressed, isNotNull);
  });

  testWidgets('STAGING WRITES NOTHING - only APPLY does', (tester) async {
    final ssh = await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();
    expect(ssh.commands.any((c) => c.contains('nvram set')), isFalse);
  });

  testWidgets('picking the value it already had is not a change', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_default')));
    await tester.pumpAndSettle();
    expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
  });

  testWidgets('the picker offers only WireGuard slots', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pick_9')), findsOneWidget); // wgc1
    expect(find.byKey(const Key('pick_5')), findsOneWidget); // wgc5
    expect(find.byKey(const Key('pick_3')), findsNothing, reason: 'the OpenVPN profile is never offered');
  });

  // Seen on build 634: HELP beside ОТМЕНА. The label was stored in the language the first pop-up was opened in (ID-1292).
  testWidgets("a pop-up's CANCEL follows a change of the app's language", (tester) async {
    addTearDown(() => currentL10n = englishL10n);
    await _pumpConnected(tester);
    for (final (language, cancel) in [('ru', 'ОТМЕНА'), ('en', 'CANCEL'), ('de', 'ABBRECHEN')]) {
      currentL10n = lookupAppLocalizations(Locale(language));
      await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AlertDialog, cancel), findsOneWidget, reason: language);
      await tester.tap(find.text(cancel));
      await tester.pumpAndSettle();
    }
  });

  // "default" on its own made the reader hold the default connection in their head while going
  // down a list of a dozen rows.
  testWidgets('a device that follows the default says what the default IS', (tester) async {
    await _pumpConnected(tester);
    expect(find.textContaining('default - wgc1:pia-aus_melbourne'), findsWidgets);
    expect(find.widgetWithText(OutlinedButton, 'default'), findsNothing);
  });

  // The router models two different things with index 0 - `1>IP>>0>` is PINNED to the internet and
  // ignores the default, `0>IP>>0>` follows it - and the app only offered the second. With one
  // tunnel configured the picker read as the same profile listed twice.
  testWidgets('a device can be pinned to the plain internet, separately from following a default', (tester) async {
    final ssh = await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pick_default')), findsOneWidget);
    expect(find.byKey(const Key('pick_internet')), findsOneWidget);

    await tester.tap(find.byKey(const Key('pick_internet')));
    await tester.pumpAndSettle();
    // The exit notes can push APPLY under the pinned HOME button; a user scrolls, and so does this.
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apply_confirm')));
    await tester.pumpAndSettle();

    // Enabled, index 0: pinned. The unassign form would have been `0>...>>0>`.
    final write = ssh.commands.firstWhere((c) => c.startsWith('nvram set vpnc_dev_policy_list='));
    expect(write, contains('1>192.168.1.20>>0>'));
  });

  testWidgets('the picker tags each tunnel Active or Disabled', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();

    // A tunnel that is down accepts an assignment happily and then carries no traffic, which is a
    // slow thing to work out from the outside.
    final active = tester.widget<Text>(find.text('Active').first);
    expect(active.style?.color, kHighlight);
    final disabled = tester.widget<Text>(find.text('Disabled').first);
    expect(disabled.style?.color, kWarn, reason: 'amber, as a paused watchdog and a staged change are');
  });

  // Reported: a glance at the log discarded everything staged, because the screen is rebuilt from
  // scratch on every entry.
  testWidgets('staged changes survive leaving the screen and coming back', (tester) async {
    final ssh = _router();
    final c = SessionController()
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;
    addTearDown(c.dispose);
    Widget screen() => SessionScope(
          controller: c,
          child: MaterialApp(
            home: Scaffold(body: DeviceAssignmentScreen(testClientFactory: (_, _, _) async => ssh)),
          ),
        );

    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();
    expect(find.text('APPLY 1 CHANGE'), findsOneWidget);

    // Away and back: a new State, built from the session rather than from nothing.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
    expect(c.stagedAssignments['192.168.1.20'], 5);
  });

  testWidgets('discarding clears the session too, so it does not come back', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('device_discard')));
    await tester.tap(find.byKey(const Key('device_discard')));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('device_discard'))).onPressed, isNull);
  });

  // The list came back in creation order, so a user who built wgc1 then wgc5 then wgc2 saw wgc4
  // above wgc3 and had to read every line to find one. Slot number is the only order anyone thinks
  // in - within the enabled and disabled groups, which stay.
  testWidgets('the picker lists tunnels in wgcN order within each group', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();

    // wgc1 is up in the fixture and wgc5 is not, so active-first and wgcN-order agree here; the
    // assertion that matters is that both are present and ordered, not jumbled by creation order.
    final one = tester.getCenter(find.byKey(const Key('pick_9'))).dy;
    final five = tester.getCenter(find.byKey(const Key('pick_5'))).dy;
    expect(one, lessThan(five), reason: 'wgc1 is active, wgc5 is not');
  });

  // An active watchdog is the one fact worth spotting while choosing, so it is the one that is not
  // grey.
  testWidgets('an active watchdog is teal in the picker', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();

    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      if (t.data == kWatchdogActiveNote) {
        expect(t.style?.color, kHighlight);
        return;
      }
    }
  });

  testWidgets('APPLY and DISCARD share one centred row, at HOME height', (tester) async {
    await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();

    final discard = tester.getRect(find.byKey(const Key('device_discard')));
    final apply = tester.getRect(find.byKey(const Key('device_apply')));
    expect(discard.center.dy, apply.center.dy, reason: 'one row');
    expect(discard.right, lessThan(apply.left), reason: 'discard on the left');
    expect(discard.height, apply.height, reason: 'and the same height as each other');
    // Capitals, like every other button label in the app.
    expect(find.text('DISCARD CHANGES'), findsOneWidget);
    expect(find.text('Discard changes'), findsNothing);
  });

  // Item 10: the pair follows the pending state rather than appearing and disappearing. Red DISCARD and
  // teal APPLY while something is staged; both grey and disabled otherwise. APPLY lost its fill.
  testWidgets('DISCARD and APPLY are grey with nothing staged, red and teal with something', (tester) async {
    await _pumpConnected(tester);
    Color border(String key) =>
        tester.widget<OutlinedButton>(find.byKey(Key(key))).style!.side!.resolve(<WidgetState>{})!.color;

    expect(border('device_discard'), kHint);
    expect(border('device_apply'), kHint);

    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();

    expect(border('device_discard'), kError);
    expect(border('device_apply'), kHighlight);
  });

  testWidgets('APPLY confirms, then writes', (tester) async {
    final ssh = await _pumpConnected(tester);
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();

    expect(find.text('Apply 1 change'), findsOneWidget);
    // "default" on its own meant holding the default connection in your head while reading the
    // list; the row and the confirmation both resolve it now. vpnc_default_wan is 9 here, wgc1.
    expect(find.textContaining('default - wgc1:pia-aus_melbourne -> wgc5:pia-aus_perth'), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply_confirm')));
    await tester.pumpAndSettle();

    expect(ssh.commands.any((c) => c.startsWith('nvram set vpnc_dev_policy_list=')), isTrue);
    expect(ssh.ran('service restart_dnsmasq'), isTrue);
    expect(ssh.executed.any((x) => x.contains('restart_net_and_phy')), isFalse);
  });

  // ID-041 step 4 split _apply; these three are the paths no test reached before it.
  group('APPLY when the router fails', () {
    Future<void> stageAndApply(WidgetTester tester, {bool confirm = true}) async {
      await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_5')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      if (!confirm) return;
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();
    }

    RecordingSSHClient failing(List<String> throwOn) {
      final healthy = _router();
      return RecordingSSHClient(responder: healthy.responder, throwOn: throwOn);
    }

    testWidgets('a tunnel check that fails says so in the confirmation, and APPLY can still go ahead', (tester) async {
      await _pumpConnected(tester, router: failing(const ['latest-handshakes']));
      await stageAndApply(tester, confirm: false);
      expect(find.textContaining('The tunnels could not be checked before applying, so whether they are running is not known: '),
          findsOneWidget);
      expect(find.byKey(const Key('apply_confirm')), findsOneWidget);
    });

    testWidgets('a write that fails is reported as such, not as a conflict', (tester) async {
      await _pumpConnected(tester, router: failing(const ['nvram set vpnc_dev_policy_list=']));
      await stageAndApply(tester);
      expect(find.textContaining('Could not apply the changes: '), findsOneWidget);
      expect(find.textContaining('changed while you were editing'), findsNothing);
    });

    testWidgets('a re-read that fails after a good apply says the changes were applied', (tester) async {
      final ssh = _FailingReRead(_router().responder!);
      await _pumpConnected(tester, router: ssh);
      ssh.failNextRead = true;
      await stageAndApply(tester);
      expect(ssh.commands.any((c) => c.startsWith('nvram set vpnc_dev_policy_list=')), isTrue);
      expect(find.textContaining('Applied, but could not re-read the router: '), findsOneWidget);
    });
  });

  testWidgets('the confirmation warns about a reservation only when one will be created', (tester) async {
    await _pumpConnected(tester);
    // Box is already reserved - no warning.
    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    expect(find.textContaining('will also get a fixed IP address on your router'), findsNothing);
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();

    // Laptop is not reserved - warning, and it says the reservation persists.
    await tester.tap(find.byKey(const Key('row_44:55:66:77:88:99')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_9')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    expect(find.textContaining('will also get a fixed IP address on your router'), findsOneWidget);
    expect(find.textContaining('The app offers to remove it when you move the device off its tunnel.'), findsOneWidget);
  });

  // ID-356: the ping block moved to SECURE STARTUP in SETTINGS. DEVICES is the most used screen.
  testWidgets('has no ping switch: it is SECURE STARTUP in SETTINGS now', (tester) async {
    await _pumpConnected(tester);
    expect(find.byKey(const Key('ping_block_switch')), findsNothing);
    expect(find.textContaining('Block pings'), findsNothing);
  });

  testWidgets('the confirmation warns when a foreign assignment is being replaced', (tester) async {
    await _pumpConnected(tester);
    await tester.ensureVisible(find.byKey(const Key('row_44:55:66:77:88:99')));
    await tester.tap(find.byKey(const Key('row_44:55:66:77:88:99')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_9')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not manage'), findsOneWidget);
  });

  testWidgets('a conflict is reported and nothing is written', (tester) async {
    // The router changed under us. The apply must refuse rather than overwrite whatever the web
    // interface just did.
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('cfg_device_list')) return _blob();
      if (cmd == 'nvram get vpnc_dev_policy_list') return '1>192.168.1.99>>5>';
      if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
      return '';
    });
    await tester.pumpWidget(_wrap(ssh));
    await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('device_connect')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick_5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apply_confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining('changed while you were editing'), findsOneWidget);
    expect(ssh.commands.any((c) => c.startsWith('nvram set vpnc_dev_policy_list=')), isFalse);

    // And the screen RECOVERS. Without the re-read it kept the base it had loaded before the
    // conflict, so every later APPLY refused too and the only way out was to leave the screen.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('APPLY 0 CHANGES'), findsOneWidget, reason: 'staging cleared');
    expect(find.text('Default connection'), findsOneWidget, reason: 'still usable, not stuck');
  });

  testWidgets('the screen shows the NEW default connection after applying', (tester) async {
    // Reported after B8n on 2026-09-08 as "we need to refresh after setting a new default". The
    // apply does re-read; this pins that the re-read reaches the screen rather than the state
    // being refreshed behind a stale label.
    var key = '9';
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('cfg_device_list')) {
        return ['', _clientlist, _policyList, key, _staticlist, '', _cfgDeviceList, _clJson, _cache, '']
            .join('\n$_sep\n');
      }
      if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
      if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
      if (cmd == 'nvram get vpnc_default_wan') return '0';
      if (cmd == 'ip -o link show up') return 'wgc1 wgc5';
      if (cmd.startsWith('nvram set vpnc_default_wan=')) key = cmd.split('=').last;
      return '';
    });
    await tester.pumpWidget(SessionScope(
      controller: SessionController(),
      child: MaterialApp(
        home: Scaffold(
          body: DeviceAssignmentScreen(
            testClientFactory: (_, _, _) async => ssh,
            // Without this the screen builds a service with the real two-second poll interval and
            // the apply never finishes inside pumpAndSettle.
            serviceFactory: (c) => DeviceAssignmentService(c, pollInterval: Duration.zero),
          ),
        ),
      ),
    ));
    await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('device_connect')));
    await tester.pumpAndSettle();
    expect(find.text('wgc1:pia-aus_melbourne'), findsWidgets);

    await tester.tap(find.byKey(const Key('default_picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('default_pick_5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('device_apply')));
    await tester.tap(find.byKey(const Key('device_apply')));
    await tester.pumpAndSettle();
    // ID-191: the cost is the restart. It used to add that a watchdog "will report the outage",
    // which a restart of seconds almost never gives it the chance to.
    expect(find.textContaining('restarts your VPN tunnels'), findsOneWidget);
    expect(find.textContaining('report the outage'), findsNothing);
    await tester.tap(find.byKey(const Key('apply_confirm')));
    await tester.pumpAndSettle();

    expect(find.text('wgc5:pia-aus_perth'), findsWidgets, reason: 'the picker shows the new default');
    expect(find.text('APPLY 0 CHANGES'), findsOneWidget, reason: 'staging cleared');
  });

  testWidgets('USES THE SHARED SESSION, not a raw client', (tester) async {
    // The B3 failure on 2026-09-08: the screen held the SSHClient it opened, six minutes passed
    // between connect and APPLY, and the write died with `errno 103, software caused connection
    // abort`. A raw client cannot reopen; RouterSession retries. Asserting on the type is blunt
    // but it is exactly the property that was missing.
    final ssh = _router();
    SSHClient? handed;
    await tester.pumpWidget(SessionScope(
      controller: SessionController(),
      child: MaterialApp(
        home: Scaffold(
          body: DeviceAssignmentScreen(
            testClientFactory: (_, _, _) async => ssh,
            serviceFactory: (c) {
              handed = c;
              return DeviceAssignmentService(c);
            },
          ),
        ),
      ),
    ));
    await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('device_connect')));
    await tester.pumpAndSettle();

    expect(handed, isA<RouterSession>());
  });

  testWidgets('the SSH username starts BLANK so autofill is not blocked', (tester) async {
    // A password manager will not overwrite a field that already has text, so defaulting to
    // 'admin' cost a manual clear before every autofill (B3 feedback 2026-09-08).
    await tester.pumpWidget(_wrap(_router()));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'admin'), findsNothing);
  });

  testWidgets('DETECTS the firmware itself rather than trusting a previous screen', (tester) async {
    // Reported from B1 on 2026-09-08: opening this screen first, without passing through MANAGE,
    // reported a stock router as Merlin. `routerFirmware` defaults to Merlin until something
    // probes it, and nothing here had.
    resetRouterFirmware();
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('3rd-party')) return ''; // empty tag means stock
      if (cmd.contains('cfg_device_list')) return _blob();
      if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
      if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
      return '';
    });
    await tester.pumpWidget(_wrap(ssh));
    await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('device_connect')));
    await tester.pumpAndSettle();

    expect(find.textContaining('stock-firmware feature'), findsNothing, reason: 'stock, not Merlin');
    expect(find.text('Default connection'), findsOneWidget, reason: 'the list opened');
  });

  // ID-852: the one refusal left once Merlin's (ID-359) went. A firmware the app doesn't know is
  // refused before anything is read, and the login form stays, as for any failed connection.
  testWidgets('a firmware the app does not know is refused, nothing is read, and the login form stays', (tester) async {
    resetRouterFirmware();
    addTearDown(resetRouterFirmware);
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('3rd-party')) return 'gnuton';
      if (cmd.contains('cfg_device_list')) return _blob();
      return '';
    });
    await tester.pumpWidget(_wrap(ssh));
    await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('device_connect')));
    await tester.pumpAndSettle();

    expect(find.text('This router reports a firmware this app does not support.'), findsOneWidget);
    expect(ssh.commands.where((c) => c.contains('cfg_device_list')), isEmpty, reason: 'refused before the read');
    expect(firmwareDetected, isFalse, reason: 'the next connect asks again');
    expect(find.text('Default connection'), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('device_connect')), findsOneWidget, reason: 'the form stays to try again');
  });

  // ID-557: DEVICES works on Merlin, through VPN Director's rules. Until then it refused Merlin (MRL-1).
  group('on Merlin', () {
    // wgc1 and wgc5, as the app makes them; the laptop pinned to wgc1, the whole LAN to wgc5.
    const slots = '1>pia-aus_melbourne>1\n2>>\n3>>\n4>>\n5>pia-aus_perth>1';
    const rulelist = '<1>Laptop>192.168.1.50>>WGC1<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5';

    RecordingSSHClient merlinRouter({String rules = rulelist, String netmask = '255.255.255.0'}) {
      var file = rules;
      return RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('cfg_device_list')) {
          return [
            '', slots, file, '192.168.1.1', netmask, _staticlist, '', _cfgDeviceList, _clJson, _cache, '',
            '0: from all lookup local', 'disabled', '',
          ].join('\n$_sep\n');
        }
        if (cmd.contains('latest-handshakes')) return _health(cmd, const {1: 9950});
        if (cmd.startsWith('mkdir -p -m 700 /jffs/openvpn')) {
          file = RegExp(r"printf '%s' '([^']*)'").firstMatch(cmd)!.group(1)!;
          return '';
        }
        if (cmd.contains('cat /jffs/openvpn/vpndirector_rulelist') || cmd.contains("cat '/jffs/openvpn/vpndirector_rulelist'")) return file;
        if (cmd.startsWith('echo "1>')) return slots;
        if (cmd.contains('ip -o link show up')) return '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>';
        return '';
      });
    }

    Future<RecordingSSHClient> connect(WidgetTester tester, {String rules = rulelist, String netmask = '255.255.255.0'}) async {
      useMerlin();
      return _pumpConnected(tester, router: merlinRouter(rules: rules, netmask: netmask));
    }

    // ID-965: the live tables were measured on stock only, so Merlin has no REFRESH and its list is read as it was.
    testWidgets('has no REFRESH button, and its quiet check reads no live table', (tester) async {
      final c = await connect(tester);
      expect(find.byKey(const Key('device_refresh')), findsNothing);
      expect(find.byKey(const Key('device_assignment_heading')), findsOneWidget);
      expect(c.commands.any((cmd) => cmd.contains('arping') || cmd.contains('assoclist')), isFalse);
    });

    // ID-971: the record files were read on stock only; ID-973 is Merlin's.
    testWidgets('has no DELETE on any device, offline or not', (tester) async {
      await connect(tester);
      expect(find.byKey(const Key('addr_22:33:44:55:66:77')), findsOneWidget, reason: 'an offline device is listed');
      expect(find.byWidgetPredicate((w) => w.key.toString().startsWith("[<'delete_")), findsNothing);
    });

    Future<void> pin(WidgetTester tester, String pick) async {
      await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(pick)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();
    }

    // ID-596: the rules the app did not make are listed under the devices, with a switch and a delete, and a pinned device's own
    // row says when one of them may override its pin. Names and addresses are the fixtures' invented ones.
    group('the rules the app did not make (ID-596)', () {
      // Laptop (192.168.1.50) is pinned to wgc1; wanpin is a range to the WAN around it, which acts before every tunnel's rules;
      // work-vpn is OpenVPN's; old is a switched-off one.
      const foreign = '<1>Laptop>192.168.1.50>>WGC1<1>wanpin>192.168.1.48/28>>WAN<1>work-vpn>192.168.1.200/29>>OVPN1'
          '<0>old>192.168.1.9/32>>WGC2<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5';

      Future<void> tapKey(WidgetTester tester, String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      Future<void> applyAll(WidgetTester tester) async {
        await tapKey(tester, 'device_apply');
        await tapKey(tester, 'apply_confirm');
      }

      testWidgets('the section lists each rule in words, with OpenVPN\'s read-only, and the default and the pins are not in it', (tester) async {
        await connect(tester, rules: foreign);
        await tester.ensureVisible(find.byKey(const Key('other_rules')));
        expect(find.text('Other VPN Director rules (3)'), findsOneWidget);
        expect(find.textContaining('192.168.1.48/28 -> everything, through the Internet'), findsOneWidget);
        expect(find.textContaining('through OpenVPN 1'), findsOneWidget);
        expect(find.byKey(const Key('rule_switch_2')), findsNothing, reason: 'OpenVPN rules have no switch');
        expect(find.textContaining('Listed only: OpenVPN rules are not changed here.'), findsOneWidget);
        expect(find.byKey(const Key('rule_0')), findsNothing, reason: 'a device rule is DEVICES\' own');
        expect(find.byKey(const Key('rule_4')), findsNothing, reason: 'the default is DEVICES\' own');
      });

      testWidgets('a rule that acts before a pin is flagged on its tile and on the pinned device\'s row', (tester) async {
        await connect(tester, rules: foreign);
        await tester.ensureVisible(find.byKey(const Key('rule_flag_1')));
        expect(find.textContaining('Acts before the assignment of Laptop'), findsOneWidget);
        expect(find.textContaining("A rule you didn't make (wanpin) may override this assignment"), findsOneWidget);
        // ID-1332: the row's first warning ends before the second begins.
        expect(find.textContaining("APPLY puts it back. A rule you didn't make (wanpin)"), findsOneWidget);
        expect(find.byKey(const Key('rule_flag_3')), findsNothing, reason: 'a switched-off rule overrides nothing');
      });

      testWidgets('no foreign rules, no section, and no flag', (tester) async {
        await connect(tester);
        expect(find.byKey(const Key('other_rules')), findsNothing);
        expect(find.textContaining('may override this assignment'), findsNothing);
      });

      testWidgets('switching a rule off is staged, clears the flag, and is written in the same APPLY with the rest of the file as it was', (tester) async {
        final ssh = await connect(tester, rules: foreign);
        await tapKey(tester, 'rule_switch_1');
        expect(find.byKey(const Key('rule_staged_1')), findsOneWidget);
        expect(find.text('Will be switched off'), findsOneWidget);
        expect(find.byKey(const Key('rule_flag_1')), findsNothing, reason: 'it no longer acts');
        expect(find.textContaining('may override this assignment'), findsNothing);
        expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
        await applyAll(tester);

        final write = ssh.commands.firstWhere((c) => c.startsWith('mkdir -p -m 700 /jffs/openvpn'));
        expect(write, contains('<0>wanpin>192.168.1.48/28>>WAN'));
        expect(write, contains('<1>Laptop>192.168.1.50>>WGC1'));
        expect(write, contains('<1>work-vpn>192.168.1.200/29>>OVPN1'), reason: 'OpenVPN\'s rule untouched');
        expect(ssh.commands, contains('service restart_vpnrouting0'));
        expect(ssh.commands.any((c) => c.contains('Switch off wanpin') && c.contains('logger')), isTrue, reason: "the router's log says it");
      });

      testWidgets('a delete takes the rule out of the file, is undone by KEEP, and says in the confirmation that it cannot be undone', (tester) async {
        final ssh = await connect(tester, rules: foreign);
        await tapKey(tester, 'rule_delete_1');
        expect(find.text('Will be deleted'), findsOneWidget);
        expect(find.text('KEEP'), findsOneWidget);
        await tapKey(tester, 'rule_delete_1');
        expect(find.byKey(const Key('rule_staged_1')), findsNothing);
        expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
        await tapKey(tester, 'rule_delete_1');
        await tapKey(tester, 'device_apply');
        expect(find.textContaining('deleted, which cannot be undone'), findsOneWidget);
        await tapKey(tester, 'apply_confirm');

        final write = ssh.commands.firstWhere((c) => c.startsWith('mkdir -p -m 700 /jffs/openvpn'));
        expect(write, isNot(contains('wanpin')));
        expect(write, contains('<1>Laptop>192.168.1.50>>WGC1<1>work-vpn>192.168.1.200/29>>OVPN1<0>old>192.168.1.9/32>>WGC2<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5'));
      });

      testWidgets('Delete switched-off rules stages a delete for each, and DISCARD CHANGES puts them back', (tester) async {
        await connect(tester, rules: foreign);
        expect(find.text('Delete switched-off rules (1)'), findsOneWidget);
        await tapKey(tester, 'rules_delete_switched_off');
        expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
        expect(find.text('Will be deleted'), findsOneWidget);
        await tapKey(tester, 'device_discard');
        expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
        expect(find.byKey(const Key('rule_staged_3')), findsNothing);
      });

      testWidgets('a rule change and a device change are written together, once', (tester) async {
        final ssh = await connect(tester, rules: foreign);
        await tapKey(tester, 'rule_switch_1');
        await tapKey(tester, 'row_11:22:33:44:55:66');
        await tapKey(tester, 'pick_9');
        expect(find.text('APPLY 2 CHANGES'), findsOneWidget);
        await applyAll(tester);
        final writes = ssh.commands.where((c) => c.startsWith('mkdir -p -m 700 /jffs/openvpn')).toList();
        expect(writes, hasLength(1));
        expect(writes.single, contains('<0>wanpin>192.168.1.48/28>>WAN'));
        expect(writes.single, contains('<1>Box>192.168.1.20>>WGC1'));
      });

      testWidgets('on stock there is no section, whatever the file holds', (tester) async {
        useStock();
        await _pumpConnected(tester, router: _router());
        expect(find.byKey(const Key('other_rules')), findsNothing);
      });
    });

    testWidgets('DEVICES opens, with the default from the whole-network rule', (tester) async {
      final ssh = await connect(tester);
      expect(find.textContaining('stock-firmware feature'), findsNothing);
      expect(find.text('Default connection'), findsOneWidget, reason: 'the list opened');
      expect(find.textContaining('wgc5:pia-aus_perth'), findsWidgets, reason: 'the default, from the rule for the LAN');
      expect(ssh.commands.any((c) => c.contains('vpnc_dev_policy_list')), isFalse, reason: "Merlin has no VPN Fusion list");
    });

    testWidgets('a pin is written as a VPN Director rule and applied with restart_vpnrouting0', (tester) async {
      final ssh = await connect(tester);
      await pin(tester, 'pick_9');

      final write = ssh.commands.firstWhere((c) => c.startsWith('mkdir -p -m 700 /jffs/openvpn'));
      expect(write, contains('<1>Box>192.168.1.20>>WGC1'), reason: 'a new rule, named for the device');
      expect(write, contains('<1>Laptop>192.168.1.50>>WGC1<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5'),
          reason: 'every other rule as it was');
      expect(ssh.commands, contains('service restart_vpnrouting0'));
      expect(ssh.commands.any((c) => c.startsWith('nvram set vpnc_dev_policy_list')), isFalse);
    });

    // ID-606: a slot deleted in the web interface leaves its rule behind. The row said "profile 7
    // (deleted)", the app's own number for wgc3, which nobody else calls it.
    testWidgets('a device still sent to a slot that is gone is named by the slot, never by its index', (tester) async {
      await connect(tester, rules: '<1>Box>192.168.1.20>>WGC3<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5');
      expect(find.textContaining('wgc3 (deleted)'), findsWidgets);
      expect(find.textContaining('profile 7'), findsNothing);
    });

    // ID-601: the default is a rule for the LAN's network, worked out from the router's address and
    // netmask. With either unreadable the change was skipped without a word, the log still said
    // "Default connection set", and the read-back passed, since it checked the rules DEVICES meant to
    // write, which had no default in them either.
    testWidgets("a default change is refused when the LAN's network can't be worked out, and nothing is written", (tester) async {
      final ssh = await connect(tester, rules: '<1>Laptop>192.168.1.50>>WGC1', netmask: '');
      await tester.tap(find.byKey(const Key('default_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('default_pick_5')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();

      expect(find.textContaining("couldn't work out your LAN's network"), findsOneWidget);
      expect(ssh.commands.any((c) => c.startsWith('mkdir -p -m 700 /jffs/openvpn')), isFalse);
      expect(ssh.commands, isNot(contains('service restart_vpnrouting0')));
      expect(ssh.commands.any((c) => c.contains('default connection set')), isFalse, reason: "the router's log must not say it was");
    });

    testWidgets('a pin above the default slot is refused, and nothing is written', (tester) async {
      // The default on wgc1, so a pin to wgc5 would be ignored by VPN Director.
      final ssh = await connect(tester, rules: '<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC1');
      await pin(tester, 'pick_5');

      expect(find.textContaining('can be assigned to a tunnel only if its slot is numbered'), findsOneWidget);
      expect(ssh.commands.any((c) => c.startsWith('mkdir -p -m 700 /jffs/openvpn')), isFalse);
      expect(ssh.commands, isNot(contains('service restart_vpnrouting0')));
    });
  });

  // Reported 2026-09-13 while testing on hardware: devices were moved onto a tunnel that looked fine
  // and was not, and the screen gave no hint. APPLY now reads the tunnels first.
  group('APPLY checks the tunnels it moves devices onto', () {
    Future<void> stage(WidgetTester tester, String row, String pick) async {
      await tester.tap(find.byKey(Key(row)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(pick)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
    }

    testWidgets('a tunnel that is not running is named, with the device held off the internet - and still applies',
        (tester) async {
      final ssh = await _pumpConnected(tester);
      await stage(tester, 'row_11:22:33:44:55:66', 'pick_5');

      expect(
          // ID-213: it used to say Box would use the default connection meanwhile - the fall-through
          // the fail-closed guard now prevents.
          find.text('wgc5:pia-aus_perth is not running. Until it is enabled, Box will have no internet.'),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();
      expect(ssh.commands.any((c) => c.startsWith('nvram set vpnc_dev_policy_list=')), isTrue,
          reason: 'a warning, not a block: assigning to a disabled slot is legitimate');
    });

    testWidgets('a server that has not answered for a while is named, with how long', (tester) async {
      await _pumpConnected(tester, router: _router(handshakes: const {1: 9000}));
      await stage(tester, 'row_11:22:33:44:55:66', 'pick_9');

      expect(
          find.text('wgc1:pia-aus_melbourne is up, but its server has not answered for 16 minutes. '
              'Box may have no internet.'),
          findsOneWidget);
    });

    testWidgets('a healthy tunnel adds nothing to the confirmation', (tester) async {
      await _pumpConnected(tester);
      await stage(tester, 'row_11:22:33:44:55:66', 'pick_9');

      expect(find.textContaining('is not running'), findsNothing);
      expect(find.textContaining('has not answered'), findsNothing);
    });

    testWidgets('a new default connection that is not running gets its own warning', (tester) async {
      await _pumpConnected(tester);
      await tester.tap(find.byKey(const Key('default_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('default_pick_5')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();

      expect(
          find.text('wgc5:pia-aus_perth is not running. Until it is, devices on the default connection are not on that VPN.'),
          findsOneWidget);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
    });
  });

  // Measured on hardware 2026-09-13: a device pinned to a disabled slot keeps its pin and falls
  // through to the default connection, while the screen went on naming the slot.
  group('where a device actually exits when its tunnel is not running', () {
    testWidgets('a device pinned to a stopped tunnel is shown as having no internet, not as falling through',
        (tester) async {
      await _pumpConnected(tester, router: _router(policy: '1>192.168.1.20>>5>'));

      expect(
          tester.widget<Text>(find.byKey(const Key('exit_11:22:33:44:55:66'))).data,
          'wgc5:pia-aus_perth is not running - no internet until it is enabled');
      // The picker still names the assignment: the pin is intact, and enabling wgc5 restores it.
      expect(
          find.descendant(of: find.byKey(const Key('row_11:22:33:44:55:66')), matching: find.text('wgc5:pia-aus_perth')),
          findsOneWidget);
    });

    // ID-319: "no internet" was worked out from the tunnel's state alone. It is now said only when the
    // router holds the device's guard rules, and a device without them is called unguarded.
    testWidgets('a pinned device whose guard the router holds is still shown as having no internet', (tester) async {
      await _pumpConnected(tester,
          router: _router(
              policy: '1>192.168.1.20>>5>',
              rules: '0:\tfrom all lookup local\n90:\tfrom 192.168.1.20 lookup 205\n'
                  '91:\tfrom 192.168.1.20 blackhole\n100:\tfrom 192.168.1.20 lookup 5'));
      expect(tester.widget<Text>(find.byKey(const Key('exit_11:22:33:44:55:66'))).data,
          'wgc5:pia-aus_perth is not running - no internet until it is enabled');
    });

    testWidgets('a pinned device missing its guard rules is shown as unguarded, not as having no internet',
        (tester) async {
      await _pumpConnected(tester,
          router: _router(
              policy: '1>192.168.1.20>>5>',
              rules: '0:\tfrom all lookup local\n90:\tfrom 192.168.1.20 lookup 205\n'
                  '100:\tfrom 192.168.1.20 lookup 5'));
      expect(tester.widget<Text>(find.byKey(const Key('exit_11:22:33:44:55:66'))).data,
          startsWith('fail-closed guard missing - while wgc5:pia-aus_perth is down'));
    });

    // Hostile review (ID-346): a profile deleted in the web interface leaves its pins behind.
    testWidgets('a device pinned to a profile that no longer exists says so, from rule 91', (tester) async {
      await _pumpConnected(tester,
          router: _router(
              policy: '1>192.168.1.20>>7>',
              rules: '0:\tfrom all lookup local\n91:\tfrom 192.168.1.20 blackhole\n100:\tfrom 192.168.1.20 lookup 7'));
      expect(tester.widget<Text>(find.byKey(const Key('exit_11:22:33:44:55:66'))).data,
          startsWith('assigned to a VPN profile that no longer exists, so it has no internet'));
      // Stock's index names no slot the user knows, so the row doesn't show it (ID-606).
      expect(find.textContaining('deleted VPN'), findsWidgets);
      expect(find.textContaining('profile 7'), findsNothing);
    });

    testWidgets('and says it is unguarded when the router holds no rule 91 for it', (tester) async {
      await _pumpConnected(tester,
          router: _router(policy: '1>192.168.1.20>>7>', rules: '0:\tfrom all lookup local\n100:\tfrom 192.168.1.20 lookup 7'));
      expect(tester.widget<Text>(find.byKey(const Key('exit_11:22:33:44:55:66'))).data,
          startsWith('assigned to a VPN profile that no longer exists, and not guarded'));
    });

    testWidgets('a default that is not running sends unassigned devices to the internet', (tester) async {
      await _pumpConnected(tester, router: _router(defaultKey: '5'));

      expect(tester.widget<Text>(find.byKey(const Key('default_exit'))).data,
          'wgc5:pia-aus_perth is not running - unassigned devices use Internet, with no VPN');
      expect(tester.widget<Text>(find.byKey(const Key('exit_11:22:33:44:55:66'))).data,
          'wgc5:pia-aus_perth is not running - traffic uses Internet, with no VPN');
    });

    testWidgets('running tunnels, and a VPN this app does not manage, add no note', (tester) async {
      await _pumpConnected(tester);
      expect(find.byKey(const Key('default_exit')), findsNothing);
      expect(find.textContaining('is not running'), findsNothing, reason: 'the OpenVPN profile state is unknown, not down');
    });
  });

  // ID-218: read once at connect, the notes went stale - straight after a reboot every device read
  // "not running" while every tunnel was up, and going to MANAGE and back changed nothing.
  group('keeping which tunnels are running current (ID-218)', () {
    const exitKey = Key('exit_11:22:33:44:55:66');

    /// Box pinned to wgc5. [up] is read on every command, so a test can bring a tunnel up mid-way.
    RecordingSSHClient liveRouter(List<String> up) => RecordingSSHClient(responder: (cmd) {
          final ifaces = up.map((i) => '3: $i: <POINTOPOINT,NOARP,UP,LOWER_UP>').join('\n');
          if (cmd.contains('cfg_device_list')) return _blob(policy: '1>192.168.1.20>>5>');
          if (cmd.contains('latest-handshakes')) {
            return [
              '',
              ifaces,
              '10000',
              for (final _ in RegExp(r'wg show wgc\d latest-handshakes').allMatches(cmd)) 'peerkey=\t9950',
              '',
            ].join('\n$_sep\n');
          }
          if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
          if (cmd.contains('ip -o link show up')) return ifaces;
          return '';
        });

    int checks(RecordingSSHClient c) => c.commands.where((cmd) => cmd.contains('latest-handshakes')).length;

    testWidgets('a tunnel that comes up clears its note within 15 seconds, and nothing is logged', (tester) async {
      final up = ['wgc1'];
      final c = await _pumpConnected(tester, router: liveRouter(up));
      expect(find.byKey(exitKey), findsOneWidget);
      final session = SessionScope.of(tester.element(find.byType(DeviceAssignmentScreen)));
      final logged = session.log.length;
      final before = checks(c);

      up.add('wgc5');
      await tester.pump(const Duration(seconds: 10));
      expect(checks(c), before, reason: 'not before the interval');
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(checks(c), before + 1);
      expect(find.byKey(exitKey), findsNothing);
      expect(session.log.length, logged, reason: 'a quiet check writes nothing to the app log');
    });

    testWidgets('coming back to the screen checks at once, and nothing is checked while away', (tester) async {
      final up = ['wgc1'];
      final c = await _pumpConnected(tester, router: liveRouter(up));
      final before = checks(c);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Text('MANAGE'))));
      await tester.pumpAndSettle();
      up.add('wgc5');
      await tester.pump(const Duration(seconds: 20));
      expect(checks(c), before, reason: 'the screen is covered');

      nav.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(checks(c), before + 1);
      expect(find.byKey(exitKey), findsNothing);
    });

    testWidgets('pull to refresh reads the devices and the tunnels again', (tester) async {
      final up = ['wgc1'];
      final c = await _pumpConnected(tester, router: liveRouter(up));
      final reads = c.commands.where((cmd) => cmd.contains('cfg_device_list')).length;
      up.add('wgc5');
      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(c.commands.where((cmd) => cmd.contains('cfg_device_list')).length, reads + 1);
      expect(find.byKey(exitKey), findsNothing);
    });
  });

  // ID-965: which devices are online now, from the router's live tables, and REFRESH beside the heading. The router's tables
  // are what ARCHITECTURE 6.11 measured on stock on 2026-12-20; the fake repeats their shapes with invented values.
  group('which devices are online now (ID-965)', () {
    const boxKey = Key('name_11:22:33:44:55:66'), laptopKey = Key('name_44:55:66:77:88:99');
    const bothReachable = '192.168.1.20 dev br0 lladdr 11:22:33:44:55:66 REACHABLE\n'
        '192.168.1.50 dev br0 lladdr 44:55:66:77:88:99 REACHABLE';
    var stations = '';
    var scan = const <String>[];
    var scanAt = 0;
    var quietWorks = true;
    var ghostEntry = '';
    var deleteResult = '';
    var meshList = '';

    setUp(() {
      stations = 'assoclist 11:22:33:44:55:66\nassoclist 44:55:66:77:88:99';
      scan = const ['2', '1', '2'];
      scanAt = 0;
      quietWorks = true;
      ghostEntry = '';
      deleteResult = 'RESULT done inv=1 cache=1 stopped=term';
      meshList = '';
    });

    // The cache is 3000 seconds old on the router's clock, so only the live tables count.
    List<String> live() => ['10000\n7000', '', stations, '$bothReachable\n$ghostEntry', '', _cache];

    String answer(String cmd) {
      if (cmd.contains('cfg_device_list')) {
        return ['', _clientlist, _policyList, '9', _staticlist, '', _cfgDeviceList, _clJson, _cache, '', '', '', meshList, '', ...live(), '']
            .join('\n$_sep\n');
      }
      if (cmd.contains('latest-handshakes')) {
        return [
          '',
          '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>',
          '10000',
          for (final _ in RegExp(r'wg show wgc\d latest-handshakes').allMatches(cmd)) 'peerkey=\t9950',
          if (quietWorks) ...live() else ...['', '', '', '', '', ''],
          '',
        ].join('\n$_sep\n');
      }
      if (cmd == 'pidof networkmap' || cmd == 'pidof networkmap || true') return '1';
      if (cmd == 'nvram get networkmap_fullscan') return scan[scanAt < scan.length - 1 ? scanAt++ : scanAt];
      if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
      if (cmd.startsWith('INV=')) return deleteResult;
      if (cmd == 'nvram get dhcp_staticlist') return _staticlist;
      if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
      return '';
    }

    DeviceAssignmentService fast(SSHClient c) => DeviceAssignmentService(c, pollInterval: Duration.zero, scanPollInterval: Duration.zero);

    Future<RecordingSSHClient> connect(WidgetTester tester, {RecordingSSHClient? router}) =>
        _pumpConnected(tester, router: router ?? RecordingSSHClient(responder: answer), serviceFactory: fast);

    int reads(RecordingSSHClient c) => c.commands.where((cmd) => cmd.contains('cfg_device_list')).length;
    bool signalled(RecordingSSHClient c) => c.commands.contains('nvram set refresh_networkmap=1; killall -USR1 networkmap');

    testWidgets('REFRESH sits at the right of the heading, on stock', (tester) async {
      await connect(tester);
      final heading = tester.getRect(find.byKey(const Key('device_assignment_heading')));
      final button = tester.getRect(find.byKey(const Key('device_refresh')));
      expect(button.left, greaterThan(heading.left));
      expect((button.center.dy - heading.center.dy).abs(), lessThan(12), reason: 'on the heading\'s line');
      expect(find.byKey(const Key('device_refresh')), findsOneWidget);
    });

    testWidgets('both devices read online from the station lists although the cache is old', (tester) async {
      await connect(tester);
      expect(find.text('Box'), findsOneWidget);
      expect(find.text('Laptop - DHCP'), findsOneWidget);
    });

    testWidgets('a device that leaves Wi-Fi reads offline within 15 seconds, though its neighbour entry still answers, with nothing logged',
        (tester) async {
      await connect(tester);
      final session = SessionScope.of(tester.element(find.byType(DeviceAssignmentScreen)));
      final logged = session.log.length;
      stations = 'assoclist 11:22:33:44:55:66';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(find.text('Laptop - DHCP | offline'), findsOneWidget);
      expect(find.text('Box'), findsOneWidget);
      expect(session.log.length, logged, reason: 'a quiet read writes nothing to the app log');
    });

    testWidgets('with nothing staged the rows are put in order again: the device that left sinks below the one that stayed', (tester) async {
      await connect(tester);
      expect(tester.getTopLeft(find.byKey(boxKey)).dy, lessThan(tester.getTopLeft(find.byKey(laptopKey)).dy));
      stations = 'assoclist 44:55:66:77:88:99';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(laptopKey)).dy, lessThan(tester.getTopLeft(find.byKey(boxKey)).dy));
    });

    testWidgets('with a change staged the rows stay where they are, and the dot and note still change', (tester) async {
      await connect(tester);
      final session = SessionScope.of(tester.element(find.byType(DeviceAssignmentScreen)));
      session.stagedNames['11:22:33:44:55:66'] = 'Renamed';
      stations = 'assoclist 44:55:66:77:88:99';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(find.text('Renamed - offline'), findsOneWidget, reason: 'the note changed');
      expect(tester.getTopLeft(find.byKey(boxKey)).dy, lessThan(tester.getTopLeft(find.byKey(laptopKey)).dy), reason: 'the order did not');
    });

    testWidgets('a device with no address takes the one the neighbour table has, at the next quiet read, and can then be assigned',
        (tester) async {
      await connect(tester);
      expect(find.text('connect this device once to assign it'), findsOneWidget, reason: 'no source has an address for the ghost');
      expect(find.byKey(const Key('addr_22:33:44:55:66:77')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('addr_22:33:44:55:66:77'))).data, '22:33:44:55:66:77', reason: 'its MAC alone');
      ghostEntry = '192.168.1.77 dev br0 lladdr 22:33:44:55:66:77 REACHABLE';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const Key('addr_22:33:44:55:66:77'))).data, '192.168.1.77 22:33:44:55:66:77');
      expect(find.text('connect this device once to assign it'), findsNothing);
      expect(find.byKey(const Key('row_22:33:44:55:66:77')), findsOneWidget, reason: 'it has a picker now');
    });

    // ID-986: the AiMesh list kept the laptop's old address; the neighbour table and the cache have the one it uses.
    testWidgets('a device whose AiMesh entry is old shows the address it uses, and APPLY writes its rule for that one', (tester) async {
      meshList = '{"AA:BB:CC:DD:EE:FF":{"wired_mac":{"44:55:66:77:88:99":{"ip":"192.168.1.81"}}}}';
      final c = await connect(tester);
      expect(tester.widget<Text>(find.byKey(const Key('addr_44:55:66:77:88:99'))).data, '192.168.1.50 44:55:66:77:88:99');
      await tester.ensureVisible(find.byKey(laptopKey));
      await tester.tap(find.byKey(const Key('row_44:55:66:77:88:99')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_internet')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();
      final write = c.commands.firstWhere((cmd) => cmd.startsWith('nvram set vpnc_dev_policy_list='), orElse: () => '');
      expect(write, contains('192.168.1.50'), reason: '${c.commands}');
      expect(write, isNot(contains('192.168.1.81')));
    });

    testWidgets('a quiet read that fails changes nothing', (tester) async {
      await connect(tester);
      quietWorks = false;
      stations = '';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(find.text('Laptop - DHCP'), findsOneWidget);
      expect(find.text('Box'), findsOneWidget);
    });

    testWidgets('REFRESH asks the scanner, then reads the list again, and says nothing when the router scanned', (tester) async {
      final c = await connect(tester);
      final before = reads(c);
      await tester.tap(find.byKey(const Key('device_refresh')));
      await tester.pumpAndSettle();
      expect(signalled(c), isTrue);
      expect(reads(c), before + 1);
      expect(find.byKey(const Key('refresh_note')), findsNothing);
      expect(c.commands.where((cmd) => cmd.contains('logger') && cmd.contains('DEVICES REFRESH')).length, 1);
    });

    testWidgets('REFRESH says so, under the heading, when the router declines to scan', (tester) async {
      scan = const ['2'];
      final c = await connect(tester);
      await tester.tap(find.byKey(const Key('device_refresh')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('refresh_note')), findsOneWidget);
      expect(find.text('ASUS only allows a refresh every ten minutes. This is the current list:'), findsOneWidget,
          reason: "the limit is ASUS's, not a choice the user made");
      expect(reads(c), 2, reason: 'the list is still read');
    });

    testWidgets('REFRESH is held while it works: its button is a spinner and does nothing more', (tester) async {
      final held = _HeldRouter(responder: answer, holdOn: 'pidof networkmap');
      await connect(tester, router: held);
      await tester.tap(find.byKey(const Key('device_refresh')));
      await tester.pump();
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('device_refresh'))).onPressed, isNull);
      expect(find.descendant(of: find.byKey(const Key('device_refresh')), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      held.release();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('device_refresh'))).onPressed, isNotNull);
    });

    testWidgets('pulling the list down asks the scanner too, as REFRESH does', (tester) async {
      final c = await connect(tester);
      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(signalled(c), isTrue);
    });

    testWidgets('the heading and REFRESH stay put while the list scrolls', (tester) async {
      await connect(tester);
      final top = tester.getTopLeft(find.byKey(const Key('device_refresh')));
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(const Key('device_refresh'))), top);
    });

    // ID-971: an offline device's record can be deleted, as the ASUS app's delete does, on stock only.
    const ghostDelete = Key('delete_22:33:44:55:66:77'), laptopDelete = Key('delete_44:55:66:77:88:99');

    Future<void> leaveWifi(WidgetTester tester) async {
      stations = 'assoclist 11:22:33:44:55:66';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
    }

    Future<void> tapKey(WidgetTester tester, Key key) async {
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
    }

    testWidgets('DELETE is on a device that is offline, and on none that are online', (tester) async {
      await connect(tester);
      expect(find.byKey(ghostDelete), findsOneWidget);
      expect(find.byKey(const Key('delete_11:22:33:44:55:66')), findsNothing, reason: 'online');
      expect(find.byKey(laptopDelete), findsNothing, reason: 'online');
      await leaveWifi(tester);
      expect(find.byKey(laptopDelete), findsOneWidget, reason: 'now offline');
    });

    testWidgets('DELETE sits at the right of the name and address, level with their middle, and above the picker (Andrew, 2026-12-21)',
        (tester) async {
      await connect(tester);
      await leaveWifi(tester);
      final name = tester.getRect(find.byKey(const Key('name_44:55:66:77:88:99')));
      final address = tester.getRect(find.byKey(const Key('addr_44:55:66:77:88:99')));
      final button = tester.getRect(find.byKey(laptopDelete));
      final picker = tester.getRect(find.byKey(const Key('row_44:55:66:77:88:99')));
      expect(button.left, greaterThanOrEqualTo(name.right - 1), reason: 'beside the name, not under it');
      expect(button.right, lessThanOrEqualTo(picker.right + 1));
      expect(button.bottom, lessThanOrEqualTo(picker.top), reason: 'above the picker');
      final middle = (name.top + address.bottom) / 2;
      expect((button.center.dy - middle).abs(), lessThan(4), reason: 'level with the middle of the two lines');
    });

    testWidgets('a device with nothing attached to its record is staged at once, with no popup, and KEEP takes it back', (tester) async {
      await connect(tester);
      await tapKey(tester, ghostDelete);
      expect(find.byKey(const Key('delete_confirm')), findsNothing);
      expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
      expect(find.text('KEEP'), findsOneWidget);
      await tapKey(tester, ghostDelete);
      expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
      expect(find.text('DELETE'), findsOneWidget);
    });

    testWidgets('a pinned device asks first, names the pin, offers HELP, and CANCEL stages nothing', (tester) async {
      await connect(tester);
      await leaveWifi(tester);
      await tapKey(tester, laptopDelete);
      expect(find.byKey(const Key('delete_extra_0')), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(HelpButton)), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete_cancel')));
      await tester.pumpAndSettle();
      expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
      expect(find.text('KEEP'), findsNothing);
    });

    testWidgets('a device with a DHCP reservation names it in the popup', (tester) async {
      await connect(tester);
      stations = 'assoclist 44:55:66:77:88:99';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      await tapKey(tester, const Key('delete_11:22:33:44:55:66'));
      expect(find.textContaining('DHCP reservation'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete_cancel')));
      await tester.pumpAndSettle();
    });

    testWidgets('APPLY lists the delete and says the network map goes blank, then the router is asked once and the list read again', (tester) async {
      final c = await connect(tester);
      await tapKey(tester, ghostDelete);
      await tapKey(tester, const Key('device_apply'));
      expect(find.byKey(const Key('apply_delete_note')), findsOneWidget);
      final before = reads(c);
      await tapKey(tester, const Key('apply_confirm'));
      expect(c.commands.where((cmd) => cmd.startsWith('INV=')).length, 1);
      expect(c.commands.any((cmd) => cmd.contains('logger') && cmd.contains('Deleted the stale device record')), isTrue, reason: 'the router log says so');
      expect(reads(c), greaterThan(before));
    });

    testWidgets('staging a delete replaces a rename staged for the same device', (tester) async {
      await connect(tester);
      final session = SessionScope.of(tester.element(find.byType(DeviceAssignmentScreen)));
      session.stagedNames['22:33:44:55:66:77'] = 'Renamed';
      await tester.pump();
      await tapKey(tester, ghostDelete);
      expect(session.stagedNames.containsKey('22:33:44:55:66:77'), isFalse);
      expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
    });

    testWidgets('a device staged for delete that comes back online is taken off the stage before APPLY', (tester) async {
      await connect(tester);
      await leaveWifi(tester);
      await tapKey(tester, laptopDelete);
      await tapKey(tester, const Key('delete_confirm'));
      expect(find.text('KEEP'), findsOneWidget);
      stations = 'assoclist 11:22:33:44:55:66\nassoclist 44:55:66:77:88:99';
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      await tapKey(tester, const Key('device_apply'));
      expect(find.byKey(const Key('apply_delete_note')), findsNothing);
      expect(find.text('KEEP'), findsNothing);
    });

    testWidgets('a delete the router refuses is reported as nothing deleted', (tester) async {
      deleteResult = 'RESULT refused inventory';
      final c = await connect(tester);
      await tapKey(tester, ghostDelete);
      await tapKey(tester, const Key('device_apply'));
      await tapKey(tester, const Key('apply_confirm'));
      expect(c.commands.where((cmd) => cmd.startsWith('INV=')).length, 1);
      expect(find.textContaining('Nothing was deleted'), findsWidgets);
    });
  });

  // Looking at your own devices is the most persuasive thing this screen can do, so browsing and
  // staging stay free for everyone. APPLY is the moment the router changes, and the only gate.
  group('what a locked user can do', () {
    setUp(() => Entitlement.debugSetUnlocked(false));
    tearDown(() => Entitlement.debugSetUnlocked(null));

    testWidgets('browses and stages freely; APPLY opens the paywall and writes nothing', (tester) async {
      final ssh = await _pumpConnected(tester);
      expect(find.text('Box'), findsOneWidget, reason: 'the list is free to look at');

      await tester.tap(find.byKey(const Key('row_11:22:33:44:55:66')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_5')));
      await tester.pumpAndSettle();
      expect(find.text('APPLY 1 CHANGE'), findsOneWidget, reason: 'staging is free, and shows the tally');

      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paywall_buy')), findsOneWidget);
      expect(ssh.commands.any((c) => c.contains('nvram set')), isFalse,
          reason: 'the paywall stands in FRONT of the write, not after it');

      // Closing it leaves the staged change where it was: nothing is lost by declining.
      await tester.ensureVisible(find.byKey(const Key('paywall_close')));
      await tester.tap(find.byKey(const Key('paywall_close')));
      await tester.pumpAndSettle();
      expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
    });
  });

  // ID-261: rename a device, and disable its internet, from the same screen and the same APPLY.
  group('names and disabling', () {
    const box = '11:22:33:44:55:66';

    Future<void> applyAll(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apply_confirm')));
      await tester.pumpAndSettle();
    }

    testWidgets('tap a name, type, Enter: staged in amber, and written only by APPLY', (tester) async {
      final ssh = await _pumpConnected(tester);
      await tester.tap(find.byKey(const Key('name_$box')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('name_field_$box')), 'Kids tablet');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final name = tester.widget<Text>(find.descendant(of: find.byKey(const Key('name_$box')), matching: find.byType(Text)));
      expect(name.data, startsWith('Kids tablet'));
      expect(name.style?.color, kWarn, reason: 'amber until APPLY, as a staged picker is');
      expect(find.text('APPLY 1 CHANGE'), findsOneWidget);
      expect(ssh.commands.any((c) => c.contains('custom_clientlist=')), isFalse, reason: 'nothing before APPLY');

      await applyAll(tester);
      expect(ssh.ran("nvram set custom_clientlist='<Kids tablet>$box>0>0>>>>'"), isTrue);
    });

    testWidgets('a name the router would refuse is not staged, and says why', (tester) async {
      await _pumpConnected(tester);
      await tester.tap(find.byKey(const Key('name_$box')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('name_field_$box')), 'a<b');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('name_error_$box')), findsOneWidget);
      expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
    });

    testWidgets('tapping away leaves the name as it was', (tester) async {
      await _pumpConnected(tester);
      await tester.tap(find.byKey(const Key('name_$box')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('name_field_$box')), 'Something else');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('name_field_$box')), findsNothing);
      expect(find.text('APPLY 0 CHANGES'), findsOneWidget);
    });

    testWidgets('Disabled is the last choice, in red, and shows on the row; APPLY writes Time Scheduling', (tester) async {
      final ssh = await _pumpConnected(tester);
      await tester.tap(find.byKey(const Key('row_$box')));
      await tester.pumpAndSettle();
      final tile = find.byKey(const Key('pick_disabled'));
      expect(tile, findsOneWidget);
      expect(tester.widget<Text>(find.descendant(of: tile, matching: find.text('Disabled'))).style?.color, kError);
      expect(find.text('no Internet or VPN access'), findsOneWidget);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('row_${box}_disabled')), findsOneWidget);

      await applyAll(tester);
      expect(ssh.ran("nvram set MULTIFILTER_MAC='$box'"), isTrue);
      expect(ssh.ran("nvram set MULTIFILTER_ENABLE='2'"), isTrue);
      expect(ssh.ran('service restart_firewall'), isTrue);
      // The VPN assignment is kept underneath (Andrew's decision): the policy list is not rewritten.
      expect(ssh.commands.any((c) => c.startsWith('nvram set vpnc_dev_policy_list=')), isFalse);
    });

    testWidgets('choosing a connection for a disabled device enables it again, where it was', (tester) async {
      final blocked = RecordingSSHClient(responder: (cmd) {
        const ts = 'MULTIFILTER_ALL=1\nMULTIFILTER_MAC=$box\nMULTIFILTER_DEVICENAME=Box\nMULTIFILTER_ENABLE=2\n'
            'MULTIFILTER_MACFILTER_DAYTIME_V2=W03E21000700<W04122000800';
        if (cmd.contains('cfg_device_list')) {
          return ['', _clientlist, _policyList, '9', _staticlist, '', _cfgDeviceList, _clJson, _cache, ts, '']
              .join('\n$_sep\n');
        }
        if (cmd.startsWith('echo "MULTIFILTER_ALL=')) return ts;
        if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
        if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
        return '';
      });
      final ssh = await _pumpConnected(tester, router: blocked);
      expect(find.byKey(const Key('row_${box}_disabled')), findsOneWidget, reason: "the router's own state");

      await tester.tap(find.byKey(const Key('row_$box')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_default')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('row_${box}_disabled')), findsNothing);

      await applyAll(tester);
      expect(ssh.ran("nvram set MULTIFILTER_MAC=''"), isTrue, reason: 'the entry it would have made is removed');
      expect(ssh.ran("nvram set MULTIFILTER_ALL='0'"), isTrue, reason: 'with nothing left, Time Scheduling goes off');
    });

    testWidgets('APPLY names the schedules that disabling a device would switch on', (tester) async {
      final scheduled = RecordingSSHClient(responder: (cmd) {
        const ts = 'MULTIFILTER_ALL=0\nMULTIFILTER_MAC=44:55:66:77:88:99\nMULTIFILTER_DEVICENAME=Laptop\n'
            'MULTIFILTER_ENABLE=1\nMULTIFILTER_MACFILTER_DAYTIME_V2=W01E08001700';
        if (cmd.contains('cfg_device_list')) {
          return ['', _clientlist, _policyList, '9', _staticlist, '', _cfgDeviceList, _clJson, _cache, ts, '']
              .join('\n$_sep\n');
        }
        if (cmd.startsWith('echo "MULTIFILTER_ALL=')) return ts;
        return '';
      });
      await _pumpConnected(tester, router: scheduled);
      await tester.tap(find.byKey(const Key('row_$box')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_disabled')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('device_apply')));
      await tester.tap(find.byKey(const Key('device_apply')));
      await tester.pumpAndSettle();
      final warning = tester.widget<Text>(find.byKey(const Key('apply_schedule_warning'))).data!;
      expect(warning, contains('Time Scheduling is off'));
      expect(warning, contains('Laptop'));
    });
  });
}
