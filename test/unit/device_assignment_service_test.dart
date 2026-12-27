// test/unit/device_assignment_service_test.dart - the read and the write, over a fake SSH client.
//
// The write tests are the ones that matter. Two of them guard against destroying configuration the
// user set up elsewhere: a policy record naming a VPN this app does not manage must survive an
// apply untouched, and an apply must refuse outright if the router changed under it.
//
// MACs are invented - see test/unit/no_lan_identifiers_test.dart.
import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/device_assignment.dart' show kSavePolicyListTmpCommand;
import 'package:cfg_pia_wg/device_assignment_service.dart';
import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

const _clientlist = 'pia-aus_melbourne>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg'
    '<pia-aus_perth>WireGuard>5>>password>1>5>>>0>0>cfg-pia-wg'
    '<office>OpenVPN>1>>password>1>3>>>0>0>';

const _policyList = '1>192.168.1.20>>9><1>192.168.1.50>>3>';
const _staticlist = '<11:22:33:44:55:66>192.168.1.20>>Box';
const _cfgDeviceList = '<RT-ABCD>192.168.1.1>AA:BB:CC:DD:EE:FF>1<RT-EFGH>192.168.1.90>33:44:55:66:77:88>0';

const _clJson = '{'
    '"11:22:33:44:55:66":{"name":"box","online":1},'
    '"22:33:44:55:66:77":{"name":"laptop","online":0},'
    '"33:44:55:66:77:88":{"name":"meshnode","online":1}}';

const _cache = '{'
    '"maclist":["11:22:33:44:55:66"],'
    '"ClientAPILevel":"5",'
    '"11:22:33:44:55:66":{"nickName":"Box","ip":"192.168.1.20","isOnline":"1"},'
    '"22:33:44:55:66:77":{"nickName":"Laptop","ip":"192.168.1.50","isOnline":"0"},'
    '"33:44:55:66:77:88":{"nickName":"Node","ip":"192.168.1.90","isOnline":"1"}}';

const _sep = '@@CFGPIAWG@@';

/// Builds the marker-delimited blob the batched read expects.
String _blob({String cache = _cache, String policy = _policyList, String clientlist = _clientlist}) => [
      '',
      clientlist,
      policy,
      '9',
      _staticlist,
      '',
      _cfgDeviceList,
      _clJson,
      cache,
      '',
    ].join('\n$_sep\n');

RecordingSSHClient _client(
    {String cache = _cache, String policy = _policyList, String? policyOnReRead, String clientlist = _clientlist}) {
  return RecordingSSHClient(responder: (cmd) {
    if (cmd.contains('cfg_device_list')) return _blob(cache: cache, policy: policy, clientlist: clientlist);
    if (cmd == 'nvram get vpnc_dev_policy_list') return policyOnReRead ?? policy;
    if (cmd == 'nvram get vpnc_clientlist') return clientlist;
    if (cmd == 'nvram get dhcp_staticlist') return _staticlist;
    // The default-connection sequence polls these two. `restart_default_wan` resetting the key to
    // 0 is what the service waits for, and the target interface coming back is the other.
    if (cmd == 'nvram get vpnc_default_wan') return '0';
    if (cmd == 'ip -o link show up') return 'wgc1 wgc5';
    return '';
  });
}

/// No real waiting: `notify_rc` queueing is what the poll interval exists for, and the fake has no
/// queue.
DeviceAssignmentService _svc(RecordingSSHClient c) => DeviceAssignmentService(c, pollInterval: Duration.zero);

Future<AssignmentState> _state(RecordingSSHClient c) => DeviceAssignmentService(c).read();

void main() {
  setUp(useStock);

  group('read', () {
    test('one round trip fetches everything', () async {
      final c = _client();
      await _state(c);
      // Eight sources, one command. A phone on wifi pays for every round trip.
      expect(c.commands.where((cmd) => cmd.contains('nvram get')).length, 1);
    });

    test('the mesh node and the router are absent from the device list', () async {
      final s = await _state(_client());
      expect(s.devices.map((d) => d.mac), isNot(contains('33:44:55:66:77:88')));
      expect(s.devices.length, 2);
    });

    test('online comes through from the cache (ID-165)', () async {
      final s = await _state(_client());
      expect(s.devices.firstWhere((d) => d.mac == '22:33:44:55:66:77').online, isFalse);
    });

    test('reads the default connection and the profiles', () async {
      final s = await _state(_client());
      expect(s.defaultIndex, 9);
      expect(s.profiles.length, 3);
    });

    test('a missing /tmp cache does not break the read', () async {
      // `cat` on an absent file writes to stderr and yields nothing; the join degrades to
      // dhcp_staticlist for the address.
      final s = await _state(_client(cache: ''));
      expect(s.devices.length, 2);
      expect(s.devices.firstWhere((d) => d.mac == '11:22:33:44:55:66').ip, '192.168.1.20');
    });

    test('profileFor names the profile a device is on, WireGuard or not', () async {
      final s = await _state(_client());
      final box = s.devices.firstWhere((d) => d.mac == '11:22:33:44:55:66');
      final laptop = s.devices.firstWhere((d) => d.mac == '22:33:44:55:66:77');
      expect(s.profileFor(box)?.desc, 'pia-aus_melbourne');
      // The laptop is on the OpenVPN profile. It must be reported as such, not as unassigned.
      expect(s.profileFor(laptop)?.protocol, 'OpenVPN');
    });
  });

  group('apply', () {
    test('does nothing at all when nothing was staged', () async {
      final c = _client();
      final s = await _state(c);
      c.commands.clear();
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}));
      expect(c.commands, isEmpty);
    });

    test('REFUSES when the policy list changed under it, and writes nothing', () async {
      final c = _client(policyOnReRead: '1>192.168.1.99>>5>');
      final s = await _state(c);
      c.commands.clear();
      await expectLater(
        _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {})),
        throwsA(isA<AssignmentConflictException>()),
      );
      expect(c.commands.any((cmd) => cmd.contains('nvram set')), isFalse, reason: 'nothing written');
    });

    for (final firmware in ['stock', 'Merlin']) {
      test('a failed APPLY leaves one line in the router log, $firmware (ID-1058)', () async {
        final healthy = _client();
        final s = await _state(healthy);
        final state = firmware == 'stock'
            ? s
            : AssignmentState(
                devices: s.devices,
                policies: s.policies,
                profiles: s.profiles,
                defaultIndex: s.defaultIndex,
                rawPolicyList: s.rawPolicyList,
                rawClientlist: s.rawClientlist,
                merlin: true,
              );
        final c = RecordingSSHClient(responder: healthy.responder, throwOn: ['nvram']);
        await expectLater(
          _svc(c).apply(base: state, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {'AA:BB:CC:DD:EE:FF': '192.168.1.20'})),
          throwsA(anything),
        );
        expect(c.commands.where((x) => x.startsWith('logger ') && x.contains('Could not apply the changes')), hasLength(1));
      });
    }

    test('REFUSES when the profile list changed under it', () async {
      final c = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('cfg_device_list')) return _blob();
        if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
        if (cmd == 'nvram get vpnc_clientlist') return 'something>else>1>>password>1>9>>>0>0>';
        return '';
      });
      final s = await _state(c);
      await expectLater(
        _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {})),
        throwsA(isA<AssignmentConflictException>()),
      );
    });

    test('THE OPENVPN RECORD SURVIVES BYTE FOR BYTE', () async {
      // 192.168.1.50 is pinned to an OpenVPN profile. Moving a different device must not rewrite,
      // reorder or drop it - that would silently destroy an assignment made in the web interface.
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      final write = c.commands.firstWhere((cmd) => cmd.startsWith('nvram set vpnc_dev_policy_list='));
      expect(write, contains('1>192.168.1.50>>3>'));
      expect(write, contains('1>192.168.1.20>>5>'));
    });

    test('_tmp gets the outgoing list, from the router, before the list is written (ID-459)', () async {
      // The firmware adds rules only for records that differ from _tmp. Left stale, a device pinned
      // where _tmp already had it got no rule at 100 (measured 2026-10-20).
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      final saved = c.commands.indexOf(kSavePolicyListTmpCommand);
      expect(saved, isNonNegative);
      expect(saved, lessThan(c.commands.indexWhere((x) => x.startsWith('nvram set vpnc_dev_policy_list='))));
      expect(kSavePolicyListTmpCommand, r'nvram set vpnc_dev_policy_list_tmp="$(nvram get vpnc_dev_policy_list)"');
    });

    test('unassigning disables the record rather than deleting it', () async {
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': null}, reservationsToCreate: {}));
      final write = c.commands.firstWhere((cmd) => cmd.startsWith('nvram set vpnc_dev_policy_list='));
      expect(write, contains('0>192.168.1.20>>0>'));
    });

    test('creates a reservation for an unreserved device, and NEVER restarts the network', () async {
      // The web interface takes restart_net_and_phy for this same job, which bounces every switch
      // port and re-leases the WAN. Measured 2026-09-08: writing the reservation ourselves and
      // calling only the light pair applies it with nothing bouncing.
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(
        base: s,
        request: ApplyRequest(
          changes: {'192.168.1.50': 5},
          reservationsToCreate: {'22:33:44:55:66:77': '192.168.1.50'},
        ),
      );
      expect(c.ran('nvram set dhcp_staticlist'), isTrue);
      expect(c.commands.firstWhere((cmd) => cmd.startsWith('nvram set dhcp_staticlist')),
          contains('<22:33:44:55:66:77>192.168.1.50>>'));
      expect(c.executed.any((x) => x.contains('restart_net_and_phy')), isFalse, reason: 'the whole point of the light pair');
    });

    test('an existing reservation is not duplicated', () async {
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(
        base: s,
        request: ApplyRequest(
          changes: {'192.168.1.20': 5},
          reservationsToCreate: {'11:22:33:44:55:66': '192.168.1.20'},
        ),
      );
      final write = c.commands.firstWhere((cmd) => cmd.startsWith('nvram set dhcp_staticlist'));
      expect(RegExp('11:22:33:44:55:66').allMatches(write).length, 1);
    });

    test('commits, then calls the light pair in order', () async {
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      // Writing guard.sh sends its text, which has its own commit in it (ID-348); a script write is
      // not a call.
      final order = c.commands
          .where((cmd) => !cmd.contains('WATCHDOG_EOF') && (cmd.contains('commit') || cmd.startsWith('service ')))
          .toList();
      expect(order, ['nvram commit', 'service restart_dnsmasq', 'service restart_vpnc_dev_policy']);
    });

    // Without this the whole feature is cosmetic. Measured on hardware 2026-09-10: stock leaves
    // the old rule in place when a device moves, both sit at priority 100, and the kernel takes
    // them in insertion order - so NVRAM, the web interface and this app all said wgc5 while the
    // traffic went out wgc1. See staleRuleTables for the evidence.
    group('stale routing rules', () {
      /// A router that actually applies the deletes, so the sweep terminates the way it does on
      /// hardware rather than looping against a fixed reply.
      RecordingSSHClient ruleClient(List<String> rules) {
        final live = [...rules];
        return RecordingSSHClient(responder: (cmd) {
          if (cmd.contains('cfg_device_list')) return _blob();
          if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
          if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
          if (cmd == 'nvram get dhcp_staticlist') return _staticlist;
          if (cmd == 'ip rule show') return live.join('\n');
          if (cmd.startsWith('ip rule del ')) {
            final m = RegExp(r'from (\S+) lookup ([0-9]+)').firstMatch(cmd)!;
            live.removeWhere((r) => r.contains('from ${m.group(1)} lookup ${m.group(2)}'));
            return '';
          }
          return '';
        });
      }

      test('the rule for the tunnel the device left is deleted', () async {
        final c = ruleClient([
          '100:\tfrom 192.168.1.20 lookup 9',
          '100:\tfrom 192.168.1.20 lookup 5',
          '10000:\tfrom all iif br0 lookup 5',
        ]);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));

        expect(c.commands, contains('ip rule del from 192.168.1.20 lookup 9 priority 100'));
        expect(c.commands.any((x) => x.contains('lookup 5')), isFalse, reason: 'the new rule stays');
        expect(c.executed.any((x) => x.contains('restart_net_and_phy')), isFalse, reason: 'deleting the rule is the light fix');
      });

      test('the sweep runs after the service that installs the new rule', () async {
        final c = ruleClient(['100:\tfrom 192.168.1.20 lookup 9']);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
        expect(c.commands.indexOf('service restart_vpnc_dev_policy'),
            lessThan(c.commands.indexWhere((x) => x.startsWith('ip rule del'))));
      });

      test('unassigning clears every per-device rule and leaves the default connection alone', () async {
        final c = ruleClient([
          '100:\tfrom 192.168.1.20 lookup 9',
          '10000:\tfrom all iif br0 lookup 9',
        ]);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': null}, reservationsToCreate: {}));

        expect(c.commands, contains('ip rule del from 192.168.1.20 lookup 9 priority 100'));
        // A rule command, not any text: installing guard.sh writes a script that holds `from all` rules of its own (ID-815).
        expect(c.commands.any((x) => x.startsWith('ip rule') && x.contains('from all')), isFalse);
      });

      test('nothing is deleted when the rules are already right', () async {
        final c = ruleClient(['100:\tfrom 192.168.1.20 lookup 5']);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
        expect(c.commands.any((x) => x.startsWith('ip rule del')), isFalse);
      });

      test("the guard's own rules for the device survive the sweep", () async {
        // Same address, same table, priority 90: an unqualified sweep took it for a duplicate.
        final c = ruleClient([
          '90:\tfrom 192.168.1.20 lookup 205',
          '91:\tfrom 192.168.1.20 blackhole',
          '100:\tfrom 192.168.1.20 lookup 5',
        ]);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
        expect(c.commands.any((x) => x.startsWith('ip rule del')), isFalse);
      });

      test('every delete names priority 100, so it can never reach the guard at 90', () async {
        final c = ruleClient(['100:\tfrom 192.168.1.20 lookup 9', '100:\tfrom 192.168.1.20 lookup 5']);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
        final deletes = c.commands.where((x) => x.startsWith('ip rule del'));
        expect(deletes, isNotEmpty);
        expect(deletes.every((x) => x.endsWith(' priority 100')), isTrue);
      });

      test('a default-connection change on its own touches no per-device rule', () async {
        final c = ruleClient(['100:\tfrom 192.168.1.20 lookup 9']);
        final s = await _state(c);
        await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}, newDefaultIndex: 5));
        expect(c.commands.any((x) => x.startsWith('ip rule del')), isFalse);
      });
    });

    // The app log is the only record of an assignment once the screen has moved on, and the
    // router log said nothing at all about a default-connection change - which is exactly the
    // change that explains an outage days later.
    group('what gets logged', () {
      test('each device change is named, one line each', () async {
        final c = _client();
        final s = await _state(c);
        final logged = <String>[];
        final svc = DeviceAssignmentService(c,
            pollInterval: Duration.zero,
            onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logged.add(m));

        await svc.apply(
          base: s,
          request: ApplyRequest(
            changes: {'192.168.1.20': 5},
            reservationsToCreate: {},
            changeDescriptions: const ['Box: default - Internet -> wgc5:pia-aus_perth'],
          ),
        );

        expect(logged, contains('Applying 1 device change:'));
        expect(logged, contains('  Box: default - Internet -> wgc5:pia-aus_perth'));
        // The same line in the ROUTER log: the app log dies with the app, and a reassignment that
        // explains a device's traffic weeks later has to survive.
        expect(c.commands.firstWhere((x) => x.contains('logger'), orElse: () => ''), contains('reassigned'));
        expect(logged.any((l) => l == 'Applying...'), isFalse, reason: 'that told the reader nothing');
      });

      test('a default-connection change is named in BOTH logs, from and to', () async {
        final c = _client();
        final s = await _state(c);
        final logged = <String>[];
        final svc = DeviceAssignmentService(c,
            pollInterval: Duration.zero,
            onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logged.add(m));

        await svc.apply(
          base: s,
          request: ApplyRequest(
            changes: const {},
            reservationsToCreate: {},
            newDefaultIndex: 5,
            defaultFrom: 'Internet',
            defaultTo: 'wgc5:pia-aus_perth',
          ),
        );

        expect(logged.join('\n'), contains('from Internet to wgc5:pia-aus_perth'));
        final syslog = c.commands.firstWhere((x) => x.contains('logger'), orElse: () => '');
        expect(syslog, contains('default WAN connection set from Internet to wgc5:pia-aus_perth'));
      });
    });

    test('THE DEFAULT CONNECTION SEQUENCE IS EXACT', () async {
      // Eleven probes on hardware to find this. Every element is load-bearing and the order is
      // the part that is not guessable: restart_default_wan RESETS the key, so it has to run
      // before the values are written, and restart_vpnc is what installs the ip rules - but only
      // for the profile vpnc_unit names, which is why the row is set first.
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}, newDefaultIndex: 5));

      final steps = c.executed
          .where((cmd) =>
              cmd.contains('vpnc_unit') ||
              cmd.contains('stop_vpnc') ||
              cmd.contains('restart_default_wan') ||
              cmd.contains('vpnc_default_wan=') ||
              cmd.contains('wgc_unit') ||
              cmd == 'nvram commit' ||
              cmd.contains('restart_vpnc'))
          .toList();
      expect(steps, [
        'nvram set vpnc_unit=1', // pia-aus_perth is clientlist ROW 1
        'service stop_vpnc',
        'service restart_default_wan',
        'nvram set vpnc_default_wan=5', // index 6
        'nvram set wgc_unit=5', // SLOT number
        'nvram commit',
        'service restart_vpnc',
      ]);
    });

    // ID-172, found on hardware 2026-09-21. `vpnc_unit` is a pointer the firmware keeps between
    // calls, and a switch to Internet used to set it for neither service while running both. A
    // MANAGE DISABLE had left it on wgc1's row, so `restart_vpnc` here started the tunnel the user
    // had just switched off: interface up, routes and DNS rules installed, `vpnc_clientlist` still
    // reading disabled, and nothing on screen saying so.
    test('switching to Internet starts a switched-off tunnel, whatever vpnc_unit was left pointing at', () async {
      // Row 0, the outgoing default, is switched off in the router.
      final c = _client(clientlist: _clientlist.replaceFirst('>password>1>9>', '>password>0>9>'));
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}, newDefaultIndex: 0));

      // Exact match: 'restart_vpnc' is a substring of 'restart_vpnc_dev_policy'.
      expect(c.commands.contains('service restart_vpnc'), isFalse,
          reason: 'Internet is not a profile - starting one is what caused ID-172');
      expect(c.commands.contains('service restart_default_wan'), isTrue, reason: 'the teardown still runs');
      // The default in the fixture is index 9, which is clientlist row 0. Naming it is what makes
      // the teardown act on the tunnel being replaced rather than on a stale pointer.
      expect(c.commands.contains('nvram set vpnc_unit=0'), isTrue);
      final unit = c.commands.indexOf('nvram set vpnc_unit=0');
      final stop = c.commands.indexOf('service stop_vpnc');
      expect(unit, isNot(-1));
      expect(unit, lessThan(stop), reason: 'the pointer is set before the service that follows it');
      // Internet writes no index, so nothing may be written back over restart_default_wan's reset.
      expect(c.ran('nvram set vpnc_default_wan='), isFalse);
    });

    // ID-220: stopping the outgoing tunnel and not starting it again left it down until its
    // watchdog rebuilt it, and with no watchdog, down for good.
    test('switching to Internet restarts the outgoing tunnel when it is switched on', () async {
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}, newDefaultIndex: 0));
      final stop = c.commands.indexOf('service stop_vpnc');
      final wan = c.commands.indexOf('service restart_default_wan');
      final start = c.commands.indexOf('service restart_vpnc');
      expect([stop, wan, start], isNot(contains(-1)));
      expect(stop, lessThan(wan));
      expect(wan, lessThan(start), reason: 'restart_default_wan tears the clients down, so it goes first');
      expect(c.commands.lastIndexOf('nvram set vpnc_unit=0'), lessThan(start), reason: 'aimed at its own row');
      expect(c.ran('nvram set vpnc_default_wan='), isFalse);
    });

    test('every service call waits for the router to be free first (ID-214)', () async {
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}, newDefaultIndex: 5));
      for (var i = 0; i < c.commands.length; i++) {
        if (!c.commands[i].startsWith('service ')) continue;
        // The queue check, then the count of calls the router has dropped so far (ID-334).
        expect(c.commands[i - 2], contains('nvram get rc_service'),
            reason: '${c.commands[i]} was not preceded by a queue check');
        expect(c.commands[i - 1], contains("grep -c 'skip the event'"),
            reason: '${c.commands[i]} was not preceded by the dropped-call count');
      }
    });

    test('a switch between tunnels still aims both services at the target row', () async {
      // The no-regression half: the sequence ID-172 changed must be untouched when there IS a target.
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}, newDefaultIndex: 5));
      final unit = c.commands.indexOf('nvram set vpnc_unit=1'); // pia-aus_perth is row 1
      final stop = c.commands.indexOf('service stop_vpnc');
      final start = c.commands.indexOf('service restart_vpnc');
      expect([unit, stop, start], isNot(contains(-1)));
      expect(unit, lessThan(stop));
      expect(stop, lessThan(start));
    });

    // ID-183, hardware 2026-09-22. `restart_vpnc_dev_policy` reinstalls a rule for every record it
    // holds, so a sweep scoped to the devices that moved leaves one extra copy per untouched device
    // per apply - four copies of one rule after a morning, cleared only by a reboot.
    test('the sweep covers devices this apply never touched', () async {
      // 192.168.1.50 is pinned to profile 3 in the fixture and is NOT in the change set. The router
      // reports two copies of its rule, the way it does after a few applies.
      final c = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('cfg_device_list')) return _blob();
        if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
        if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
        if (cmd == 'nvram get vpnc_default_wan') return '0';
        if (cmd == 'ip -o link show up') return 'wgc1 wgc5';
        if (cmd == 'ip rule show') {
          return '0:\tfrom all lookup local\n'
              '100:\tfrom 192.168.1.20 lookup 5\n'
              '100:\tfrom 192.168.1.50 lookup 3\n'
              '100:\tfrom 192.168.1.50 lookup 3\n'
              '32766:\tfrom all lookup main\n';
        }
        return '';
      });
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));

      expect(c.commands, contains('ip rule del from 192.168.1.50 lookup 3 priority 100'),
          reason: 'the duplicate belongs to a device the apply never mentioned');
      expect(c.commands.where((cmd) => cmd == 'ip rule del from 192.168.1.20 lookup 5 priority 100').length, 0,
          reason: 'the one correct rule for the moved device is kept, not deleted and re-added');
    });

    test('a device following the default has its leftover rule removed', () async {
      // `0>IP>>0>` means "follows the default", which is no rule at all. A rule left from an earlier
      // pin sends it somewhere nobody chose.
      final c = RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('cfg_device_list')) return _blob(policy: '1>192.168.1.20>>9><0>192.168.1.50>>0>');
        if (cmd == 'nvram get vpnc_dev_policy_list') return '1>192.168.1.20>>9><0>192.168.1.50>>0>';
        if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
        if (cmd == 'nvram get vpnc_default_wan') return '0';
        if (cmd == 'ip -o link show up') return 'wgc1 wgc5';
        if (cmd == 'ip rule show') {
          return '100:\tfrom 192.168.1.20 lookup 9\n100:\tfrom 192.168.1.50 lookup 5\n';
        }
        return '';
      });
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 9}, reservationsToCreate: {}));
      expect(c.commands, contains('ip rule del from 192.168.1.50 lookup 5 priority 100'));
    });

    test('the key is written AFTER restart_default_wan, never before', () async {
      // The single fact that took the longest to find: writing it first always ended with 0.
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {}, reservationsToCreate: {}, newDefaultIndex: 5));
      final wan = c.commands.indexWhere((cmd) => cmd == 'service restart_default_wan');
      final key = c.commands.indexWhere((cmd) => cmd.startsWith('nvram set vpnc_default_wan='));
      expect(wan, lessThan(key), reason: 'restart_default_wan resets the key, so it must run first');
    });

    test('a device-only apply does NOT touch the tunnels', () async {
      // The whole point of keeping the two apart: assigning a device is instant and invisible.
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      // Exact matches: 'restart_vpnc' is a substring of 'restart_vpnc_dev_policy', which a
      // device-only apply DOES call.
      expect(c.commands.contains('service stop_vpnc'), isFalse);
      expect(c.commands.contains('service restart_vpnc'), isFalse);
      expect(c.commands.contains('service restart_default_wan'), isFalse);
      expect(c.commands.contains('service restart_vpnc_dev_policy'), isTrue, reason: 'the light pair still runs');
    });

    test('no default change means no default_wan write at all', () async {
      final c = _client();
      final s = await _state(c);
      await _svc(c).apply(base: s, request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      // The batched read mentions the key, so this must look for the WRITE specifically.
      expect(c.ran('nvram set vpnc_default_wan'), isFalse);
      expect(c.ran('restart_default_wan'), isFalse);
    });
  });

  group('tunnelHealth', () {
    test('asks for nothing when there is nothing to check', () async {
      final c = _client();
      expect(await _svc(c).tunnelHealth({}), isEmpty);
      expect(c.commands, isEmpty);
    });

    test('reads every slot in one round trip, against the router clock', () async {
      final c = RecordingSSHClient(
          responder: (_) => ['', '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>', '10000', 'peer=\t9950', 'peer=\t0', '']
              .join('\n$_sep\n'));
      final h = await _svc(c).tunnelHealth({5, 1});

      expect(c.commands, hasLength(1), reason: 'a phone on wifi pays for every round trip');
      expect(c.commands.single, contains('wg show wgc1 latest-handshakes'));
      expect(c.commands.single, contains('wg show wgc5 latest-handshakes'));
      expect(h[1]!.up, isTrue);
      expect(h[1]!.handshakeAgeSeconds, 50);
      expect(h[5]!.up, isFalse);
      expect(h[5]!.handshakeAgeSeconds, isNull);
    });
  });

  // ID-213: an APPLY leaves the fail-closed guard matching the list it has just written.
  group('the fail-closed guard', () {
    RecordingSSHClient guardClient({required bool installed}) => RecordingSSHClient(responder: (cmd) {
          if (cmd.contains('cfg_device_list')) return _blob();
          if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
          if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
          if (cmd == "cat '$kGuardScriptPath' 2>/dev/null || true") return installed ? kGuardScript : '';
          if (cmd == "'$kGuardScriptPath'") return 'guarded 1';
          return '';
        });

    // ID-292: run last only, the guard came about five seconds after the firmware's rules, and in
    // that time a moved device kept its old tunnel's guard, or had none if it came from Internet.
    test('runs once the list is committed, before the firmware is asked for its rules, and again at the end', () async {
      final c = guardClient(installed: true);
      final logs = <String>[];
      final svc = DeviceAssignmentService(c,
          pollInterval: Duration.zero,
          onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logs.add(m));
      await svc.apply(base: await _state(c), request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      final written = c.commands.indexWhere((x) => x.startsWith('nvram set vpnc_dev_policy_list='));
      final first = c.commands.indexOf("'$kGuardScriptPath'");
      final last = c.commands.lastIndexOf("'$kGuardScriptPath'");
      expect(first, greaterThan(written));
      expect(first, lessThan(c.commands.indexOf('service restart_dnsmasq')));
      expect(last, greaterThan(c.commands.indexOf('service restart_vpnc_dev_policy')));
      expect(logs.where((m) => m.startsWith('Fail-closed guard in place')), hasLength(1),
          reason: 'the early run is quiet; the one at the end reports');
    });

    test('an unchanged script is run, not rewritten', () async {
      final c = guardClient(installed: true);
      await _svc(c).apply(base: await _state(c), request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {}));
      expect(c.commands.any((x) => x.contains('guard.sh') && x.contains('WATCHDOG_EOF')), isFalse);
    });

    test('a guard that cannot be put in place ends the APPLY in an error that names the device (ID-931)', () async {
      final c = guardClient(installed: false)..failWith["guard.sh.new."] = 'cat: write error: No space left on device';
      final logs = <String>[];
      final svc = DeviceAssignmentService(c,
          pollInterval: Duration.zero,
          onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => logs.add(m));
      await expectLater(
          svc.apply(base: await _state(c), request: ApplyRequest(changes: {'192.168.1.20': 5}, reservationsToCreate: {})),
          throwsA(isA<GuardIncompleteException>()));
      expect(logs.any((m) => m.startsWith('The fail-closed guard could not be put in place')), isTrue,
          reason: logs.join(' | '));
      expect(c.commands.any((x) => x.startsWith('nvram set vpnc_dev_policy_list=')), isTrue, reason: 'the pins are written');
      // ID-332: this used to end "Device assignments applied." with the guard missing. The rules are
      // read back now, and the device without a guard is named.
      expect(logs.last, allOf(startsWith('The device changes are written, but '), contains('Not held: Box (192.168.1.20)')));
      expect(c.commands.any((x) => x.startsWith('logger') && x.contains('Not held: Box (192.168.1.20)')), isTrue);
      expect(logs, isNot(contains('Device assignments applied.')));
    });
  });

  // ID-261: a device's name, and its internet disabled through the router's own Time Scheduling.
  // The router's log and its settings stay in English whatever the app's language is (ID-442).
  group('the router gets the same in Spanish', () {
    tearDown(() => currentL10n = englishL10n);

    ApplyRequest request() {
      final es = currentL10n.localeName == 'es';
      String shown(String english) => es ? 'ES $english' : english;
      return ApplyRequest(
        changes: {'192.168.1.20': 5},
        reservationsToCreate: {},
        newDefaultIndex: 5,
        defaultFrom: shown('Internet'),
        defaultTo: 'wgc5:pia-aus_perth',
        changeDescriptions: [shown('Box: default -> wgc5:pia-aus_perth')],
        renames: {'11:22:33:44:55:66': 'Study'},
        renameDescriptions: [shown('Box renamed to Study')],
        blocks: {'22:33:44:55:66:77': true},
        blockNames: {'22:33:44:55:66:77': 'Laptop'},
        blockDescriptions: [shown('Laptop: Internet access disabled')],
        inEnglish: {
          for (final line in ['Internet', 'Box: default -> wgc5:pia-aus_perth', 'Box renamed to Study', 'Laptop: Internet access disabled'])
            shown(line): line,
        },
      );
    }

    Future<List<String>> sent(String code, RecordingSSHClient c) async {
      currentL10n = lookupAppLocalizations(languageLocale(code));
      try {
        await _svc(c).apply(base: await _state(c), request: request());
      } catch (_) {
        // A change that fails part way is a case too.
      } finally {
        currentL10n = englishL10n;
      }
      return [for (final cmd in c.commands) cmd.replaceAll(RegExp(r'\.(new|tmp)\.[0-9a-f]{8}'), '.tmp')];
    }

    for (final (name, fail) in [('every kind of change', ''), ('a guard that cannot be written', 'guard.sh.new.'), ('a failed write', 'nvram commit')]) {
      test(name, () async {
        RecordingSSHClient router() => fail.isEmpty ? _client() : (_client()..failWith[fail] = 'No space left on device');
        final english = await sent('en', router());
        final spanish = await sent('es', router());
        expect(english, isNotEmpty);
        expect(spanish, english);
      });
    }
  });

  group('names and Time Scheduling', () {
    const custom = '<Box>11:22:33:44:55:66>0>20>>>>';
    String parental({String all = '0', String macs = '', String names = '', String modes = '', String days = ''}) =>
        'MULTIFILTER_ALL=$all\nMULTIFILTER_MAC=$macs\nMULTIFILTER_DEVICENAME=$names\n'
        'MULTIFILTER_ENABLE=$modes\nMULTIFILTER_MACFILTER_DAYTIME_V2=$days';

    RecordingSSHClient router({String timeScheduling = '', String? timeSchedulingOnReRead, String? customOnReRead}) {
      final ts = timeScheduling.isEmpty ? parental() : timeScheduling;
      return RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('cfg_device_list')) {
          return ['', _clientlist, _policyList, '9', _staticlist, custom, _cfgDeviceList, _clJson, _cache, ts, '']
              .join('\n$_sep\n');
        }
        if (cmd.startsWith('echo "MULTIFILTER_ALL=')) return timeSchedulingOnReRead ?? ts;
        if (cmd == 'nvram get custom_clientlist') return customOnReRead ?? custom;
        if (cmd == 'nvram get vpnc_dev_policy_list') return _policyList;
        if (cmd == 'nvram get vpnc_clientlist') return _clientlist;
        return '';
      });
    }

    test('the read carries Time Scheduling, in the same one round trip', () async {
      final c = router(timeScheduling: parental(all: '1', macs: '11:22:33:44:55:66', names: 'Box', modes: '2', days: 'x'));
      final s = await _state(c);
      expect(c.commands.where((cmd) => cmd.contains('nvram get')).length, 1);
      expect(s.isBlocked(s.devices.firstWhere((d) => d.mac == '11:22:33:44:55:66')), isTrue);
      expect(s.rawCustomClientlist, custom);
    });

    // ID-041 step 4 split apply into one function per stage. This pins the stages' order when one APPLY
    // does everything: nothing written before the check, then reservations, names, disabling, the moves
    // and the default connection, as before the split.
    test('one APPLY that does everything runs its stages in their fixed order', () async {
      final c = router();
      final s = await _state(c);
      c.commands.clear();
      await _svc(c).apply(
        base: s,
        request: ApplyRequest(
          changes: const {'192.168.1.50': 5},
          reservationsToCreate: const {'44:55:66:77:88:99': '192.168.1.50'},
          newDefaultIndex: 5,
          renames: const {'11:22:33:44:55:66': 'Kids tablet'},
          blocks: const {'11:22:33:44:55:66': true},
          blockNames: const {'11:22:33:44:55:66': 'Box'},
        ),
      );
      int first(String prefix) {
        final i = c.commands.indexWhere((cmd) => cmd.startsWith(prefix));
        expect(i, greaterThanOrEqualTo(0), reason: 'never ran: $prefix');
        return i;
      }

      final order = [
        first('nvram get vpnc_dev_policy_list'),
        first('nvram set dhcp_staticlist'),
        first('nvram set custom_clientlist'),
        first('nvram set MULTIFILTER_ALL'),
        first('service restart_firewall'),
        first('nvram set vpnc_dev_policy_list='),
        first('service restart_dnsmasq'),
        first('service restart_vpnc_dev_policy'),
        first('nvram set vpnc_default_wan'),
      ];
      expect(order, orderedEquals(List.of(order)..sort()), reason: 'stages out of order: $order');
    });

    test('a rename writes custom_clientlist, commits, and calls no service', () async {
      final c = router();
      final s = await _state(c);
      await _svc(c).apply(
        base: s,
        request: ApplyRequest(
          changes: const {},
          reservationsToCreate: const {},
          renames: const {'11:22:33:44:55:66': 'Kids tablet'},
          renameDescriptions: const ['Box renamed to Kids tablet'],
        ),
      );
      expect(c.ran("nvram set custom_clientlist='<Kids tablet>11:22:33:44:55:66>0>20>>>>'"), isTrue);
      expect(c.ran('nvram commit'), isTrue);
      expect(c.commands.where((cmd) => cmd.startsWith('service ')), isEmpty, reason: 'the web interface calls none');
      expect(c.ran('Box renamed to Kids tablet'), isTrue, reason: 'in the router log too');
    });

    test('disabling a device writes the five keys as the web interface does, then restarts the firewall', () async {
      final c = router();
      final s = await _state(c);
      await _svc(c).apply(
        base: s,
        request: ApplyRequest(
          changes: const {},
          reservationsToCreate: const {},
          blocks: const {'11:22:33:44:55:66': true},
          blockNames: const {'11:22:33:44:55:66': 'Box'},
        ),
      );
      expect(c.ran("nvram set MULTIFILTER_ALL='1'"), isTrue);
      expect(c.ran("nvram set MULTIFILTER_MAC='11:22:33:44:55:66'"), isTrue);
      expect(c.ran("nvram set MULTIFILTER_DEVICENAME='Box'"), isTrue);
      expect(c.ran("nvram set MULTIFILTER_ENABLE='2'"), isTrue);
      expect(c.ran("nvram set MULTIFILTER_MACFILTER_DAYTIME_V2='W03E21000700<W04122000800'"), isTrue);
      final commit = c.commands.indexOf('nvram commit');
      final restart = c.commands.indexOf('service restart_firewall');
      expect(restart, greaterThan(commit), reason: 'the firewall reads the committed keys');
      expect(c.commands.any((cmd) => cmd.contains('MULTIFILTER_BLOCK_ALL')), isFalse, reason: 'that blocks every device');
    });

    test('REFUSES when Time Scheduling changed under it, and writes nothing', () async {
      final c = router(timeSchedulingOnReRead: parental(all: '1', macs: '22:33:44:55:66:77', names: 'X', modes: '1', days: 'y'));
      final s = await _state(c);
      await expectLater(
        _svc(c).apply(base: s, request: ApplyRequest(changes: const {}, reservationsToCreate: const {}, blocks: const {'11:22:33:44:55:66': true})),
        throwsA(isA<AssignmentConflictException>()),
      );
      expect(c.commands.any((cmd) => cmd.startsWith('nvram set')), isFalse);
    });

    test('REFUSES when a name was changed elsewhere, and writes nothing', () async {
      final c = router(customOnReRead: '<Renamed>11:22:33:44:55:66>0>20>>>>');
      final s = await _state(c);
      await expectLater(
        _svc(c).apply(base: s, request: ApplyRequest(changes: const {}, reservationsToCreate: const {}, renames: const {'11:22:33:44:55:66': 'Y'})),
        throwsA(isA<AssignmentConflictException>()),
      );
      expect(c.commands.any((cmd) => cmd.startsWith('nvram set')), isFalse);
    });
  });
}
