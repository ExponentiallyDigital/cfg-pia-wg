// test/screens/network_screen_test.dart - NETWORK (ID-458): looked up as it opens and on REFRESH, the
// device's row with or without a router, a row for each tunnel that is up against a fake router, and the
// footer that names the source and opens its page.
import 'dart:async';
import 'dart:convert';

import 'package:cfg_pia_wg/default_connection.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/network_lookup.dart';
import 'package:cfg_pia_wg/router_facts.dart';
import 'package:cfg_pia_wg/router_slot_service.dart' show kUpInterfacesCommand;
import 'package:cfg_pia_wg/screens/network_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/tunnel_status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

/// A fake router whose speed test does not answer until [release] is completed, and whose progress file says
/// [progress] meanwhile, as the real one is written while the test runs (ID-745). Everything else is [inner]'s.
class _HeldSpeedClient extends RecordingSSHClient {
  _HeldSpeedClient(this.inner) : super(responder: (_) => '');
  final RecordingSSHClient inner;
  final Completer<void> release = Completer<void>();
  String progress = '';

  @override
  Future<Uint8List> run(String command, {Map<String, String>? environment, bool runInPty = false, bool stderr = true, bool stdout = true}) async {
    if (command == 'cat $kSpeedProgressFile 2>/dev/null') return Uint8List.fromList(utf8.encode(progress));
    if (command.contains(kSpeedMarker) || command.contains(kSpeedWanMarker)) await release.future;
    return inner.run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
  }
}

const _phone = NetworkFacts(ip: '198.51.100.7', country: 'Australia', city: 'Sydney', provider: 'Home ISP');
const _reply = '{"ip":"203.0.113.9","cn":"Australia","cty":"Melbourne","isp":"PIA Exit"}';

/// A router with wgc5 up as "Melbourne, Australia", answering the lookup through it with [tunnel].
RecordingSSHClient _router({String region = 'Melbourne, Australia', 
  String firmwareTag = 'merlin',
  String tunnel = _reply,
  String up = 'wgc5',
  String status = _status,
  String speed = _speedReply,
  String facts = _facts,
  bool factsFail = false,
  String defaultConnection = '',
}) =>
    RecordingSSHClient(responder: (cmd) {
      if (cmd == kDefaultConnectionCommand) return defaultConnection;
      if (cmd == 'nvram get 3rd-party') return firmwareTag;
      if (cmd == 'nvram get wgc5_desc') return region;
      if (cmd == kUpInterfacesCommand) return up;
      if (cmd.contains(kTunnelLookupMarker)) return '\n${kTunnelLookupMarker}5\n$tunnel\n';
      if (cmd.contains(kTunnelStatusMarker)) return status;
      if (cmd.contains(kSpeedMarker) || cmd.contains(kSpeedWanMarker)) return speed;
      if (cmd == kRouterFactsCommand) {
        if (factsFail) throw Exception('read failed');
        return facts;
      }
      return '';
    });

// Invented addresses; the router's own are never written into a tracked file.
const _facts = 'WAN=203.0.113.9\nDDNSON=1\nDDNS=myhome.example.net\nHOST=router\nDOMAIN=home.example.net\nLAN=192.168.1.1\n'
    'RECOK=11\nRECFAIL=12\nRECSINCE=2026-11-13\n';
const _status = '\n${kTunnelStatusMarker}5\nnow 1000000\nhs 999958\nxfer 1200000000 310000000\nep 203.0.113.50:1337\nrb 2\n';
const _speedReply = '@@SPEED wgc5\nL 0.19\nL 0.060\nL 0.070\nL 0.062\nL 0.066\nL 0.072\nD 90000000 9.0\nD 90000000 9.5\nD 90000000 9.2\nD 90000000 9.8\n'
    'U 20000000 4.0\nU 20000000 4.5\nU 20000000 4.2\nU 20000000 4.4\n';

void main() {
  tearDown(resetRouterFirmware);

  Future<({SessionController c, List<int> phoneCalls, List<Uri> opened})> pump(
    WidgetTester tester, {
    RecordingSSHClient? ssh,
    Future<NetworkFacts> Function()? phone,
    String? speedAddress = '104.18.40.93',
    Future<String?> Function(void Function(String) onFail)? address,
  }) async {
    final calls = <int>[];
    final opened = <Uri>[];
    final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
    if (ssh != null) {
      c
        ..routerIp = '192.168.1.1'
        ..sshUsername = 'admin'
        ..sshPassword = 'pw'
        ..routerConnected = true;
    }
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
      home: SessionScope(
        controller: c,
        child: Scaffold(
          body: NetworkScreen(
            testClientFactory: (_, _, _) async => ssh ?? RecordingSSHClient(),
            phoneLookup: () async {
              calls.add(1);
              return phone == null ? _phone : await phone();
            },
            addressLookup: address ?? (_) async => '104.18.40.93',
            speedAddressLookup: () async => speedAddress,
            clock: () => DateTime(2026, 11, 24, 14, 2),
            openUrl: (url) async => opened.add(url),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return (c: c, phoneCalls: calls, opened: opened);
  }

  String textOf(WidgetTester tester, Key key) =>
      tester.widgetList<Text>(find.descendant(of: find.byKey(key), matching: find.byType(Text))).map((t) => t.data ?? t.textSpan!.toPlainText()).join('\n');

  // Andrew, 2026-10-25: no text above the results, a lookup as the screen opens, REFRESH and HOME below.
  testWidgets('looks up as it opens, with nothing above the results but the heading', (tester) async {
    final ssh = _router();
    final r = await pump(tester, ssh: ssh);
    expect(r.phoneCalls, [1]);
    expect(ssh.commands.where((c) => c.contains(kTunnelLookupMarker)), hasLength(1));
    final heading = tester.getRect(find.byKey(const Key('network_heading')));
    final router = tester.getRect(find.byKey(const Key('network_router')));
    final device = tester.getRect(find.byKey(const Key('network_phone')));
    expect(device.top - heading.bottom, lessThan(30), reason: '"This device" straight under the heading (ID-744)');
    expect(router.top, greaterThanOrEqualTo(device.bottom), reason: "the router's box below it (ID-706)");
    expect(find.textContaining('LOOK UP'), findsNothing);
    expect(find.byKey(const Key('screen_close')), findsNothing, reason: "REFRESH and HOME, not the scaffold's HOME");
    expect(find.byKey(const Key('network_refresh')), findsOneWidget);
    expect(find.byKey(const Key('network_home')), findsOneWidget);
  });

  // ID-706: a box above "This device" with the router's own details.
  testWidgets('the router\'s box shows its WAN address, DDNS name, name, domain and LAN address', (tester) async {
    await pump(tester, ssh: _router());
    final box = textOf(tester, const Key('network_router'));
    expect(box, contains('Router'));
    expect(box, contains('WAN IP: 203.0.113.9'));
    expect(box, contains('DDNS: myhome.example.net'));
    expect(box, contains('Hostname: router'));
    expect(box, contains('Domain name: home.example.net'));
    expect(box, contains('LAN IP: 192.168.1.1'));
  });

  // ID-720: with the first WAN down and a phone on USB carrying the traffic the box showed 0.0.0.0.
  testWidgets('with a second WAN carrying the traffic the box shows its address and says which WAN it is', (tester) async {
    await pump(tester, ssh: _router(facts: 'UNIT=1\nWAN=10.193.0.21\nWANKIND=usb\nDDNSON=0\nHOST=router\nDOMAIN=\nLAN=192.168.1.1\n'));
    final box = textOf(tester, const Key('network_router'));
    expect(box, contains('WAN IP: 10.193.0.21 (secondary WAN, USB)'));
    expect(box, isNot(contains('0.0.0.0')));
  });

  // ID-740: the watchdogs' reconfigure counts, on the Router card.
  testWidgets('the Router card says how many reconfigures worked and failed, and since when', (tester) async {
    await pump(tester, ssh: _router());
    expect(textOf(tester, const Key('network_router')), contains('Reconfigures: 11 successful, 12 unsuccessful since 2026-11-13'));
  });

  testWidgets('with no counts on the router the Router card has no Reconfigures line', (tester) async {
    await pump(tester, ssh: _router(facts: 'WAN=203.0.113.9\nHOST=router\nLAN=192.168.1.1\nRECOK=\nRECFAIL=\nRECSINCE=\n'));
    expect(textOf(tester, const Key('network_router')), isNot(contains('Reconfigures')));
  });

  testWidgets('with no DDNS or domain name set those two lines are left out', (tester) async {
    // DDNS off keeps the name it had, which is not shown; the domain is empty.
    await pump(tester, ssh: _router(facts: 'WAN=203.0.113.9\nDDNSON=0\nDDNS=old.example.net\nHOST=router\nDOMAIN=\nLAN=192.168.1.1\n'));
    final box = textOf(tester, const Key('network_router'));
    expect(box, contains('WAN IP: 203.0.113.9'));
    expect(box, contains('Hostname: router'));
    expect(box, contains('LAN IP: 192.168.1.1'));
    expect(box, isNot(contains('DDNS')));
    expect(box, isNot(contains('Domain name')));
  });

  testWidgets('a router read that fails leaves the box out, and the tunnels are still looked up', (tester) async {
    final r = await pump(tester, ssh: _router(factsFail: true));
    expect(find.byKey(const Key('network_router')), findsNothing);
    expect(find.byKey(const Key('network_wgc5')), findsOneWidget);
    expect(r.c.log.any((e) => e.message.contains("router's own details could not be read") && e.isWarning), isTrue);
  });

  testWidgets('not logged in, there is no router box', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('network_router')), findsNothing);
  });

  // ID-708: where the speed test's data comes from, at the foot of the screen.
  testWidgets('the foot says speed test data is from Cloudflare, and opens its page', (tester) async {
    final r = await pump(tester, ssh: _router());
    final line = find.byKey(const Key('network_speed_source'));
    await tester.ensureVisible(line);
    expect(find.text('Speed test data from Cloudflare.'), findsOneWidget);
    await tester.tap(line);
    await tester.pump();
    expect(r.opened.last.toString(), 'https://speed.cloudflare.com');
  });

  testWidgets('no speed test data line when no tunnel can be tested', (tester) async {
    await pump(tester, ssh: _router(up: ''));
    expect(find.byKey(const Key('network_speed_source')), findsNothing);
  });

  testWidgets('REFRESH looks up again, the device and the tunnels', (tester) async {
    final ssh = _router();
    final r = await pump(tester, ssh: ssh);
    await tester.tap(find.byKey(const Key('network_refresh')));
    await tester.pumpAndSettle();
    expect(r.phoneCalls, [1, 1]);
    expect(ssh.commands.where((c) => c.contains(kTunnelLookupMarker)), hasLength(2));
  });

  testWidgets('without a router: the device\'s row, and the tunnels offered by a login', (tester) async {
    await pump(tester);
    final row = textOf(tester, const Key('network_phone'));
    expect(row, contains('This device'));
    expect(row, contains('198.51.100.7'));
    expect(row, contains('Sydney, Australia'));
    expect(row, contains('Home ISP'));
    expect(find.textContaining('login to router for tunnel details', findRichText: true), findsOneWidget);
  });

  testWidgets('the whole footer line names PIA and opens its What is my IP page', (tester) async {
    final r = await pump(tester);
    expect(textOf(tester, const Key('network_source')), 'Address data from PIA.');
    await tester.ensureVisible(find.byKey(const Key('network_source')));
    await tester.tap(find.byKey(const Key('network_source')));
    await tester.pumpAndSettle();
    expect(r.opened, [Uri.parse('https://www.privateinternetaccess.com/what-is-my-ip')]);
  });

  testWidgets('with a router: a row for each tunnel up, with PIA\'s region beside the place', (tester) async {
    final ssh = _router();
    await pump(tester, ssh: ssh);
    final row = textOf(tester, const Key('network_wgc5'));
    expect(row, contains('wgc5:Melbourne, Australia'));
    expect(row, contains('203.0.113.9'));
    expect(row, contains('Melbourne, Australia'));
    expect(row, contains('PIA Exit'));
    expect(row, contains('PIA region'));
    expect(find.textContaining(kNetworkLoginPrompt, findRichText: true), findsNothing);
    final asked = ssh.commands.singleWhere((c) => c.contains(kTunnelLookupMarker));
    expect(asked, contains('--interface "wgc\$N"'), reason: 'Merlin binds to the tunnel');
    expect(asked, contains('for N in 5;'));
  });

  testWidgets('on stock the route is read back, and a tunnel with no route says so plainly', (tester) async {
    final ssh = _router(firmwareTag: '', tunnel: '@@NOROUTE');
    await pump(tester, ssh: ssh);
    expect(ssh.commands.singleWhere((c) => c.contains(kTunnelLookupMarker)), contains('ip route get'));
    expect(textOf(tester, const Key('network_wgc5')), contains(kNetworkNoRoute));
    // ID-844: it says what the router read, not a guess at why.
    expect(textOf(tester, const Key('network_wgc5')), isNot(contains('restarting')));
  });

  // ID-844: what NETWORK said on 2026-12-12, with wgc5, the default connection, up and not answering after PIA rotated its
  // credentials: "No answer from PIA: TimeoutException after 0:00:10.000000: Future not completed" on the device's card,
  // and "Exception: couldn't find an address for PIA that a tunnel carries" in the log, with no tunnel rows at all.
  group('the default connection up and not answering (ID-844)', () {
    // Merlin, so the default is the whole-network rule; wgc5's last handshake 1000 s before the router's clock.
    final dead = ['merlin', '', '', '<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5', '192.168.1.1', '255.255.255.0',
      '5>Melbourne, Australia>1', '13: wgc5: <UP>', 'wgc5\tk=\t999000\n---\n1000000'].map((p) => '@@CFGPIAWG-DEFAULT@@\n$p\n').join();
    const deadStatus = '\n${kTunnelStatusMarker}5\nnow 1000000\nhs 999000\nxfer 1200000000 310000000\nep 203.0.113.50:1337\nrb 0\n';

    testWidgets('the device card says in words what failed, and names the default connection', (tester) async {
      await pump(tester,
          ssh: _router(defaultConnection: dead, status: deadStatus),
          phone: () => Completer<NetworkFacts>().future.timeout(const Duration(seconds: 10)));
      final card = textOf(tester, const Key('network_phone'));
      expect(card,
          contains("PIA didn't answer within 10 seconds, so this device's public address isn't known. This device may have no "
              "internet connection right now. wgc5:Melbourne, Australia, the router's default connection, isn't answering."));
      expect(card, isNot(contains('TimeoutException')));
      expect(card, isNot(contains('Future not completed')));
    });

    testWidgets("with no DNS, every tunnel still has its row and state, and the log says why in words", (tester) async {
      final r = await pump(tester,
          ssh: _router(defaultConnection: dead, status: deadStatus),
          phone: () async => throw "ClientException with SocketException: Failed host lookup: 'www.privateinternetaccess.com' "
              '(OS Error: No address associated with hostname, errno = 7), uri=https://www.privateinternetaccess.com/x',
          address: (onFail) async {
            onFail(noDnsAnswer('www.privateinternetaccess.com'));
            return null;
          });
      expect(textOf(tester, const Key('network_phone')),
          contains("This device couldn't look up www.privateinternetaccess.com, as DNS didn't answer, so its public address isn't known."));
      final row = textOf(tester, const Key('network_wgc5'));
      expect(row, contains("Public address: not checked, as this device couldn't look up www.privateinternetaccess.com, as DNS didn't answer."));
      expect(row, contains('State: up, not answering'));
      expect(row, contains('Handshake'));
      expect(find.byKey(const Key('network_tunnels_error')), findsNothing);
      final log = r.c.log.map((e) => e.message).join('\n');
      expect(log,
          contains("NETWORK: the tunnels' public addresses weren't checked: this device couldn't look up www.privateinternetaccess.com, "
              "as DNS didn't answer. wgc5:Melbourne, Australia, the router's default connection, isn't answering."));
      expect(log, isNot(contains('Exception')));
    });

    testWidgets("a default connection that is answering isn't blamed", (tester) async {
      final alive = dead.replaceFirst('999000', '999990');
      await pump(tester, ssh: _router(defaultConnection: alive), phone: () => Completer<NetworkFacts>().future.timeout(const Duration(seconds: 10)));
      expect(textOf(tester, const Key('network_phone')), isNot(contains('default connection')));
    });
  });

  testWidgets('no tunnel up: says so, and asks the router nothing more', (tester) async {
    final ssh = _router(up: '');
    await pump(tester, ssh: ssh);
    expect(find.byKey(const Key('network_no_tunnels')), findsOneWidget);
    expect(ssh.commands.where((c) => c.contains(kTunnelLookupMarker)), isEmpty);
  });

  testWidgets('a device lookup that fails says so, and the tunnels are still shown', (tester) async {
    await pump(tester, ssh: _router(), phone: () async => throw Exception('no network'));
    expect(textOf(tester, const Key('network_phone')), contains('No answer from PIA'));
    expect(find.byKey(const Key('network_wgc5')), findsOneWidget);
  });

  // ID-600: wg show's handshake, server and data, and the watchdog's restarts, on each tunnel's card.
  testWidgets('a tunnel card shows the handshake, the server, the data and the watchdog restarts', (tester) async {
    await pump(tester, ssh: _router());
    final row = textOf(tester, const Key('network_wgc5'));
    expect(row, contains('Handshake: 42 s ago'));
    expect(row, contains('Server: 203.0.113.50:1337'));
    expect(row, contains('Transferred: 1.2 GB in, 310 MB out'));
    expect(row, contains('Watchdog restarts: 2 since 12am'));
  });

  testWidgets('a status the router could not give leaves its lines out, and the lookup still shows', (tester) async {
    await pump(tester, ssh: _router(status: ''));
    final row = textOf(tester, const Key('network_wgc5'));
    expect(row, isNot(contains('Handshake')));
    expect(row, isNot(contains('Watchdog restarts')));
    expect(row, contains('203.0.113.9'));
  });

  testWidgets('a status read that fails is logged and leaves the lookup alone', (tester) async {
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd == 'nvram get 3rd-party') return 'merlin';
      if (cmd == 'nvram get wgc5_desc') return 'Melbourne, Australia';
      if (cmd == kUpInterfacesCommand) return 'wgc5';
      if (cmd.contains(kTunnelLookupMarker)) return '\n${kTunnelLookupMarker}5\n$_reply\n';
      if (cmd.contains(kTunnelStatusMarker)) throw Exception('wg is not here');
      return '';
    });
    final r = await pump(tester, ssh: ssh);
    expect(textOf(tester, const Key('network_wgc5')), contains('203.0.113.9'));
    expect(r.c.log.any((e) => e.message.contains('status could not be read')), isTrue);
  });

  // ID-604: TEST SPEED confirms first, tests one tunnel, and keeps the figures with the time.
  testWidgets('TEST SPEED asks first, says how much and to whom, and sends nothing when cancelled', (tester) async {
    final ssh = _router();
    await pump(tester, ssh: ssh);
    await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
    await tester.tap(find.byKey(const Key('network_speed_wgc5')));
    await tester.pumpAndSettle();
    // ID-1323: these three lines and no more. README 5.5, which HELP opens, has the rest.
    expect(
        find.text("Takes up to 60 seconds. At 100 Mbps, uses about 250 MB each way.\n\nCloudflare sees only this tunnel's PIA address, never your home IP address."
            '\n\nMeasures the router, not your Wi-Fi.'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('network_speed_cancel')));
    await tester.pumpAndSettle();
    expect(ssh.commands.where((c) => c.contains(kSpeedMarker)), isEmpty);
    expect(textOf(tester, const Key('network_wgc5')), isNot(contains('Speed')));
  });

  // ID-744: "This device" is the first card, then the router's, then each tunnel's.
  testWidgets('the cards run This device, Router, then the tunnels, top to bottom', (tester) async {
    await pump(tester, ssh: _router());
    final phone = tester.getTopLeft(find.byKey(const Key('network_phone'))).dy;
    final router = tester.getTopLeft(find.byKey(const Key('network_router'))).dy;
    final tunnel = tester.getTopLeft(find.byKey(const Key('network_wgc5'))).dy;
    expect(phone, lessThan(router), reason: 'This device is above the Router card');
    expect(router, lessThan(tunnel), reason: 'the Router card is above the tunnels');
  });

  // ID-736: the Router card's own TEST SPEED, over the internet connection and not a tunnel.
  group('the router\'s own speed test (ID-736)', () {
    Future<RecordingSSHClient> openConfirm(WidgetTester tester, {String? speed}) async {
      final ssh = speed == null ? _router() : _router(speed: speed);
      await pump(tester, ssh: ssh);
      await tester.ensureVisible(find.byKey(const Key('network_speed_wan')));
      await tester.tap(find.byKey(const Key('network_speed_wan')));
      await tester.pumpAndSettle();
      return ssh;
    }

    testWidgets('the Router card has TEST SPEED, and its confirmation says whose address Cloudflare sees and the data', (tester) async {
      await openConfirm(tester);
      expect(find.text('Test the speed of your internet connection?'), findsOneWidget);
      expect(find.textContaining('Cloudflare sees your home IP address.'), findsOneWidget);
      expect(find.textContaining('about 250 MB each way, which counts towards any data limit.'), findsOneWidget);
      expect(find.textContaining('PIA address'), findsNothing, reason: 'that is the tunnel test\'s wording');
    });

    testWidgets('cancelling sends nothing', (tester) async {
      final ssh = await openConfirm(tester);
      await tester.tap(find.byKey(const Key('network_speed_cancel')));
      await tester.pumpAndSettle();
      expect(ssh.commands.where((c) => c.contains(kSpeedWanMarker)), isEmpty);
    });

    testWidgets('confirming runs the internet test, binds no tunnel, and shows the figures on the Router card', (tester) async {
      final ssh = await openConfirm(tester);
      await tester.tap(find.byKey(const Key('network_speed_confirm')));
      await tester.pumpAndSettle();
      final asked = ssh.commands.singleWhere((c) => c.contains(kSpeedWanMarker));
      expect(asked, isNot(contains('--interface')));
      expect(asked, contains('IP=104.18.40.93'));
      final box = textOf(tester, const Key('network_router'));
      expect(box, contains('Speed: 144 Mbps down, 32 Mbps up (14:02)'));
      expect(box, contains('Latency: 66 ms'));
      expect(textOf(tester, const Key('network_wgc5')), isNot(contains('Speed:')), reason: 'a tunnel keeps its own figures');
    });

    testWidgets('a test that gave no figure says so for the internet connection', (tester) async {
      await openConfirm(tester, speed: '@@SPEED wan\nH 200\n');
      await tester.tap(find.byKey(const Key('network_speed_confirm')));
      await tester.pumpAndSettle();
      expect(textOf(tester, const Key('network_router')), contains(kSpeedFailedWan));
    });
  });

  // ID-745: while a test runs the screen says the stage it has reached, read from the router every 2 seconds, and the
  // line is gone when the test ends. A spinner alone for a minute said nothing.
  group('the speed test\'s progress on the screen (ID-745)', () {
    Future<_HeldSpeedClient> startHeld(WidgetTester tester, String buttonKey) async {
      final held = _HeldSpeedClient(_router());
      await pump(tester, ssh: held);
      await tester.ensureVisible(find.byKey(Key(buttonKey)));
      await tester.tap(find.byKey(Key(buttonKey)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('network_speed_confirm')));
      await tester.pump();
      return held;
    }

    Future<void> after2Seconds(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    }

    testWidgets('a tunnel\'s test says Starting, then each stage the router reports, then the line goes', (tester) async {
      final held = await startHeld(tester, 'network_speed_wgc5');
      expect(find.text('Starting...'), findsOneWidget);
      held.progress = 'H 200\nL 0.19\nL 0.03\n';
      await after2Seconds(tester);
      expect(find.text('Measuring latency...'), findsOneWidget);
      // ID-806: samples of the test's own chain, with the router's uptime: 500, then 600 Mbps.
      held.progress = 'H 200\nL 0.19\nC D 100.00 0 0\nC D 101.00 0 62500000\nC D 102.00 0 137500000\n';
      await after2Seconds(tester);
      expect(find.text('Download: 2 of 20 s, 600 Mbps now'), findsOneWidget);
      held.progress += 'C U 103.00 0 0\nC U 104.00 0 6250000\n';
      await after2Seconds(tester);
      expect(find.text('Upload: 1 of 20 s, 50 Mbps now'), findsOneWidget);
      held.release.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('network_speed_progress_5')), findsNothing, reason: 'gone when the test ends');
      expect(textOf(tester, const Key('network_wgc5')), contains('Speed:'));
    });

    testWidgets('the Router card\'s test says it too, under its own button', (tester) async {
      final held = await startHeld(tester, 'network_speed_wan');
      expect(find.byKey(const Key('network_speed_progress_0')), findsOneWidget);
      expect(find.byKey(const Key('network_speed_progress_5')), findsNothing, reason: 'a tunnel that is not being tested says nothing');
      held.progress = 'H 200\n';
      await after2Seconds(tester);
      expect(find.text('Contacting Cloudflare...'), findsOneWidget);
      held.release.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('network_speed_progress_0')), findsNothing);
    });

    testWidgets('a progress read that gives nothing leaves what is shown', (tester) async {
      final held = await startHeld(tester, 'network_speed_wgc5');
      held.progress = 'H 200\nC D 100.00 0 0\nC D 101.00 0 62500000\n';
      await after2Seconds(tester);
      expect(find.text('Download: 1 of 20 s, 500 Mbps now'), findsOneWidget);
      held.progress = '';
      await after2Seconds(tester);
      expect(find.text('Download: 1 of 20 s, 500 Mbps now'), findsOneWidget, reason: 'an empty read does not send it back to "Starting"');
      held.release.complete();
      await tester.pumpAndSettle();
    });
  });

  // ID-735: the test takes up to 60 seconds (2 s for the gate and 20 s each way, with the latency probes and the
  // baseline readings), not 45, so both confirmations say so.
  testWidgets('both TEST SPEED confirmations say the test takes up to 60 seconds', (tester) async {
    await pump(tester, ssh: _router());
    for (final key in ['network_speed_wgc5', 'network_speed_wan']) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Takes up to 60 seconds'), findsOneWidget, reason: key);
      expect(find.textContaining('45 seconds'), findsNothing, reason: key);
      await tester.tap(find.byKey(const Key('network_speed_cancel')));
      await tester.pumpAndSettle();
    }
  });

  // ID-746: a probe that stalled is counted apart, and is not part of the jitter.
  testWidgets('a test whose latency probes stalled says how many, and a clean one says nothing', (tester) async {
    final stalled = _speedReply.replaceFirst('L 0.066', 'L 5.2');
    for (final (reply, expected) in [(stalled, true), (_speedReply, false)]) {
      await pump(tester, ssh: _router(speed: reply));
      await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
      await tester.tap(find.byKey(const Key('network_speed_wgc5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('network_speed_confirm')));
      await tester.pumpAndSettle();
      final card = textOf(tester, const Key('network_wgc5'));
      expect(card.contains('Stalled probes: 1 of 20 took over 3x the median'), expected, reason: card);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('TEST SPEED on Merlin binds to the tunnel and shows Mbps each way with the time', (tester) async {
    final ssh = _router();
    await pump(tester, ssh: ssh);
    await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
    await tester.tap(find.byKey(const Key('network_speed_wgc5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('network_speed_confirm')));
    await tester.pumpAndSettle();
    final asked = ssh.commands.singleWhere((c) => c.contains(kSpeedMarker));
    expect(asked, contains('--interface "wgc5"'));
    expect(asked, contains('IP=104.18.40.93'));
    expect(textOf(tester, const Key('network_wgc5')), contains('Speed: 144 Mbps down, 32 Mbps up (14:02)'));
    // ID-703: after the dropped first, 60 70 62 66 72: the median is 66 ms, and the differences 10 8 4 6 give 7 ms.
    expect(textOf(tester, const Key('network_wgc5')), contains('Latency: 66 ms'));
    expect(textOf(tester, const Key('network_wgc5')), contains('Jitter: 7.0 ms'));
  });

  testWidgets('TEST SPEED on stock reads the route back, and says plainly when there is none', (tester) async {
    final ssh = _router(firmwareTag: '', speed: '@@SPEED wgc5\n@@NOROUTE\n');
    await pump(tester, ssh: ssh);
    await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
    await tester.tap(find.byKey(const Key('network_speed_wgc5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('network_speed_confirm')));
    await tester.pumpAndSettle();
    expect(ssh.commands.singleWhere((c) => c.contains(kSpeedMarker)), contains('ip route get'));
    expect(textOf(tester, const Key('network_wgc5')), contains(kSpeedNoRoute));
    expect(textOf(tester, const Key('network_wgc5')), isNot(contains('Mbps')));
  });

  // ID-705: Cloudflare answered wgc5 with HTTP 429 and Retry-After: 1967, and the card said only "no figure".
  testWidgets('TEST SPEED refused by Cloudflare shows its status and how long to wait, on the card and in the log', (tester) async {
    final ssh = _router(speed: '@@SPEED wgc5\nH 429\nRA 1967\n');
    final r = await pump(tester, ssh: ssh);
    await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
    await tester.tap(find.byKey(const Key('network_speed_wgc5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('network_speed_confirm')));
    await tester.pumpAndSettle();
    const message = '429, test limit exceeded, try again after about 33 minutes';
    expect(textOf(tester, const Key('network_wgc5')), contains(message));
    expect(textOf(tester, const Key('network_wgc5')), isNot(contains(kSpeedFailed)));
    expect(r.c.log.any((e) => e.message.contains('the speed test of wgc5:Melbourne, Australia was refused by Cloudflare: $message') && e.isWarning), isTrue);
  });

  testWidgets('TEST SPEED with no address for the server tests nothing and says so', (tester) async {
    final ssh = _router();
    final r = await pump(tester, ssh: ssh, speedAddress: null);
    await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
    await tester.tap(find.byKey(const Key('network_speed_wgc5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('network_speed_confirm')));
    await tester.pumpAndSettle();
    expect(ssh.commands.where((c) => c.contains(kSpeedMarker)), isEmpty);
    expect(textOf(tester, const Key('network_wgc5')), contains(kSpeedFailed));
    expect(r.c.log.any((e) => e.message.contains("couldn't find an address for Cloudflare")), isTrue);
  });

  // ID-1305: the log said only wgc5, and the slot may hold another region by the time it is read.
  testWidgets('the app log names the region with the slot, and the pop-up and the router\'s own test stay as they were', (tester) async {
    Future<List<String>> logOf(RecordingSSHClient ssh, {String key = 'network_speed_wgc5', String? address = '104.18.40.93'}) async {
      final r = await pump(tester, ssh: ssh, speedAddress: address);
      final from = r.c.log.length;
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(find.textContaining('aus_melbourne').hitTestable(), findsNothing, reason: 'the pop-up is as it was');
      await tester.tap(find.byKey(const Key('network_speed_confirm')));
      await tester.pumpAndSettle();
      final lines = [for (final e in r.c.log.skip(from)) e.message.replaceFirst(RegExp(r'^\[[0-9:]+\] '), '')];
      await tester.pumpWidget(const SizedBox());
      return lines.where((l) => l.contains('wgc5') || l.contains('internet connection')).toList();
    }

    const region = 'pia-aus_melbourne';
    for (final (what, speed, address) in [
      ('a result', _speedReply, '104.18.40.93'),
      ('no route', '@@SPEED wgc5\n@@NOROUTE\n', '104.18.40.93'),
      ('no figure', '@@SPEED wgc5\n', '104.18.40.93'),
      ('refused', '@@SPEED wgc5\nH 429\nRA 1967\n', '104.18.40.93'),
      ('could not be run', _speedReply, null),
    ]) {
      final lines = await logOf(_router(speed: speed, region: region), address: address);
      expect(lines, hasLength(2), reason: '$what: the start and how it ended');
      expect(lines, everyElement(contains('wgc5:$region')), reason: what);
    }
    expect(await logOf(_router(region: '')), everyElement(allOf(contains('wgc5'), isNot(contains('wgc5:')))));
    final wan = await logOf(_router(region: region), key: 'network_speed_wan');
    expect(wan, isNotEmpty);
    expect(wan, everyElement(isNot(contains('wgc5'))));
  });

  testWidgets('a tunnel with no route in the lookup offers no speed test', (tester) async {
    await pump(tester, ssh: _router(tunnel: '@@NOROUTE'));
    expect(find.byKey(const Key('network_speed_wgc5')), findsNothing);
  });

  testWidgets('a firmware it does not know: the tunnels say so, and nothing is sent through them', (tester) async {
    final ssh = _router(firmwareTag: 'koolshare');
    await pump(tester, ssh: ssh);
    expect(textOf(tester, const Key('network_tunnels_error')), contains('this router firmware is not supported'));
    expect(ssh.commands.where((c) => c.contains(kTunnelLookupMarker)), isEmpty);
  });

  // ID-805: text copied by hand from NETWORK kept no line breaks, since SelectionArea joins separate widgets with nothing.
  testWidgets('a selection copies each line on a line of its own', (tester) async {
    await pump(tester, ssh: _router());
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.textContaining('WAN IP').first);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(clipboard, contains('WAN IP: 203.0.113.9\nDDNS: myhome.example.net\n'));
    expect(clipboard, isNot(contains('203.0.113.9DDNS')));
  });
}
