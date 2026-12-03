// test/unit/device_reservation_removal_test.dart - removing a device's reservation as it leaves a tunnel (ID-811).
//
// Andrew's design of 2026-12-03: one popup for every device an APPLY moves off a tunnel to the default connection or
// Internet that holds a reservation, a tick box each, pre-ticked when the reservation is in the app's own form
// (`<MAC>IP>>`, ARCHITECTURE 6.8.9); OK removes the ticked ones, CANCEL cancels the APPLY. MACs are invented - see
// test/unit/no_lan_identifiers_test.dart.
import 'package:cfg_pia_wg/device_assignment.dart';
import 'package:cfg_pia_wg/device_assignment_service.dart';
import 'package:cfg_pia_wg/widgets/device_assignment_screen.dart' show ReservationChoice, ReservationRemovalDialog;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../watchdog_test_utils.dart';

const _app = '<11:22:33:44:55:66>192.168.1.20>>';
const _named = '<22:33:44:55:66:77>192.168.1.50>>Printer';
const _dns = '<33:44:55:66:77:88>192.168.1.60>192.168.1.1>';

void main() {
  group('the pure parts', () {
    test("a reservation in the app's own form is told from one made in the web page", () {
      expect(appShapedReservationMacs('$_app$_named$_dns'), {'11:22:33:44:55:66'});
      expect(appShapedReservationMacs(''), isEmpty);
    });

    test('removing keeps every other record byte for byte, whatever the case of the MAC', () {
      expect(withoutReservations('$_app$_named$_dns', {'11:22:33:44:55:66'}), '$_named$_dns');
      expect(withoutReservations('$_app$_named', {'22:33:44:55:66:77'.toLowerCase()}), _app);
      expect(withoutReservations('$_app$_named', {}), '$_app$_named');
    });

    test('leaving a tunnel is a move from a tunnel to the default connection or Internet, and only that', () {
      expect(leavesATunnel(5, null), isTrue);
      expect(leavesATunnel(9, 0), isTrue);
      expect(leavesATunnel(9, 5), isFalse, reason: 'tunnel to tunnel: the new pin needs the reservation');
      expect(leavesATunnel(null, 5), isFalse);
      expect(leavesATunnel(0, null), isFalse);
    });

    test('the device list carries whether its reservation is in the app form', () {
      final d = buildDeviceList(
          nmpClJson: '', nmpCache: '', customClientlist: '', dhcpStaticlist: '$_app$_named', cfgDeviceList: '');
      expect(d.firstWhere((x) => x.mac == '11:22:33:44:55:66').reservationAppShaped, isTrue);
      expect(d.firstWhere((x) => x.mac == '22:33:44:55:66:77').reservationAppShaped, isFalse);
    });
  });

  group('the service', () {
    late String staticlist;
    late RecordingSSHClient c;

    setUp(() {
      staticlist = '$_app$_named';
      c = RecordingSSHClient(responder: (cmd) {
        if (cmd == 'nvram get dhcp_staticlist') return staticlist;
        if (cmd.startsWith('nvram set dhcp_staticlist=')) {
          final v = cmd.substring('nvram set dhcp_staticlist='.length);
          staticlist = v.startsWith("'") && v.endsWith("'") ? v.substring(1, v.length - 1) : v;
        }
        if (cmd == 'nvram get vpnc_dev_policy_list') return '1>192.168.1.20>>9>';
        if (cmd == 'nvram get vpnc_clientlist') return 'pia>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg';
        return '';
      });
    });

    const base = AssignmentState(
      devices: [],
      policies: [],
      profiles: [],
      defaultIndex: 9,
      rawPolicyList: '1>192.168.1.20>>9>',
      rawClientlist: 'pia>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg',
    );

    test('removes the ticked reservation, keeps the rest, and says so in both logs', () async {
      final logs = <String>[];
      await DeviceAssignmentService(c, pollInterval: Duration.zero, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logs.add(m))
          .apply(
              base: base,
              request: const ApplyRequest(
                  changes: {'192.168.1.20': null},
                  reservationsToCreate: {},
                  reservationsToRemove: {'11:22:33:44:55:66': 'Box (192.168.1.20)'}));
      expect(staticlist, _named);
      expect(c.commands, contains('nvram commit'));
      expect(logs, contains('Removed 1 DHCP reservation: Box (192.168.1.20)'));
      expect(c.commands.any((x) => x.contains('logger') && x.contains('Removed 1 DHCP reservation: Box (192.168.1.20)')), isTrue);
      expect(c.commands.indexWhere((x) => x.startsWith('nvram set dhcp_staticlist=')),
          lessThan(c.commands.indexOf('service restart_dnsmasq')), reason: 'the device move\'s dnsmasq restart applies it');
    });

    test('nothing ticked touches nothing', () async {
      await DeviceAssignmentService(c, pollInterval: Duration.zero)
          .apply(base: base, request: const ApplyRequest(changes: {'192.168.1.20': null}, reservationsToCreate: {}));
      expect(c.commands.where((x) => x.startsWith('nvram set dhcp_staticlist=')), isEmpty);
      expect(staticlist, '$_app$_named');
    });
  });

  group('the popup', () {
    Future<(Set<String>?, bool)> open(WidgetTester tester, Future<void> Function() act) async {
      Set<String>? result;
      var closed = false;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<Set<String>>(
                context: context,
                builder: (_) => const ReservationRemovalDialog(choices: [
                  ReservationChoice(mac: '11:22:33:44:55:66', name: 'Box', ip: '192.168.1.20', appShaped: true),
                  ReservationChoice(mac: '22:33:44:55:66:77', name: 'Printer', ip: '192.168.1.50', appShaped: false),
                ]),
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await act();
      await tester.pumpAndSettle();
      return (result, closed);
    }

    testWidgets("the app's own reservation is pre-ticked, the user's isn't, and OK returns the ticked ones", (tester) async {
      final (r, closed) = await open(tester, () async {
        expect(find.text('Box'), findsOneWidget);
        expect(find.text('192.168.1.50, made on your router'), findsOneWidget);
        expect(tester.widget<Checkbox>(find.byKey(const Key('release_reservation_11:22:33:44:55:66'))).value, isTrue);
        expect(tester.widget<Checkbox>(find.byKey(const Key('release_reservation_22:33:44:55:66:77'))).value, isFalse);
        expect(find.text('HELP'), findsOneWidget);
        await tester.tap(find.byKey(const Key('release_reservations_ok')));
      });
      expect(closed, isTrue);
      expect(r, {'11:22:33:44:55:66'});
    });

    testWidgets('a tick changes what OK returns', (tester) async {
      final (r, _) = await open(tester, () async {
        await tester.tap(find.byKey(const Key('release_reservation_11:22:33:44:55:66')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('release_reservation_22:33:44:55:66:77')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('release_reservations_ok')));
      });
      expect(r, {'22:33:44:55:66:77'});
    });

    testWidgets('CANCEL returns nothing, which cancels the APPLY', (tester) async {
      final (r, closed) = await open(tester, () => tester.tap(find.byKey(const Key('release_reservations_cancel'))));
      expect(closed, isTrue);
      expect(r, isNull);
    });
  });
}
