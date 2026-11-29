// test/unit/device_list_join_test.dart - joining the router's four device sources into one list.
//
// The fixtures are shaped exactly like the router's, including the two things that were found only
// by running it: the non-device keys `nmp_cache.js` mixes in among the MAC-keyed ones, and the
// /jffs inventory's `online` lagging the web interface by minutes (ID-165).
//
// MACs here are invented - see test/unit/no_lan_identifiers_test.dart.
import 'package:cfg_pia_wg/device_assignment.dart';
import 'package:flutter_test/flutter_test.dart';

const _nmpClJson = '''
{
  "11:22:33:44:55:66": {"mac":"11:22:33:44:55:66","name":"console","vendor":"MS","type":0,"online":0,"conn_ts":0},
  "22:33:44:55:66:77": {"mac":"22:33:44:55:66:77","name":"laptop","vendor":"Dell","type":9,"online":1,"conn_ts":1788851904},
  "33:44:55:66:77:88": {"mac":"33:44:55:66:77:88","name":"meshnode","vendor":"Asus","type":24,"online":1,"conn_ts":0}
}''';

// The console is off in both. The cache is the web interface's source, and wins where they differ.
const _nmpCache = '''
{
  "maclist": ["11:22:33:44:55:66","22:33:44:55:66:77","33:44:55:66:77:88"],
  "ClientAPILevel": "5",
  "11:22:33:44:55:66": {"name":"console","nickName":"Console","ip":"192.168.1.87","isOnline":"0","type":"76"},
  "22:33:44:55:66:77": {"name":"laptop","nickName":"","ip":"192.168.1.20","isOnline":"1","type":"9"},
  "33:44:55:66:77:88": {"name":"meshnode","nickName":"","ip":"192.168.1.90","isOnline":"1","type":"24"}
}''';

const _customClientlist = 'Console>11:22:33:44:55:66>0>76>>>>>';
const _dhcpStaticlist = '<11:22:33:44:55:66>192.168.1.87>>Console<44:55:66:77:88:99>192.168.1.40>>Absent';

// The router (flag 1) and one mesh node (flag 0).
const _cfgDeviceList = '<RT-ABCD>192.168.1.1>AA:BB:CC:DD:EE:FF>1<RT-EFGH>192.168.1.90>33:44:55:66:77:88>0';

List<LanDevice> _join({String? cache}) => buildDeviceList(
      nmpClJson: _nmpClJson,
      nmpCache: cache ?? _nmpCache,
      customClientlist: _customClientlist,
      dhcpStaticlist: _dhcpStaticlist,
      cfgDeviceList: _cfgDeviceList,
    );

void main() {
  group('parseDeviceJson', () {
    test('SKIPS the non-device keys nmp_cache.js mixes in', () {
      // `maclist` is an array and `ClientAPILevel` a string. Assuming every value is a device
      // object throws on a real router - which is exactly how this was found.
      final parsed = parseDeviceJson(_nmpCache);
      expect(parsed.keys, isNot(contains('MACLIST')));
      expect(parsed.keys, isNot(contains('CLIENTAPILEVEL')));
      expect(parsed.length, 3);
    });

    test('malformed or empty input yields an empty map rather than throwing', () {
      // /tmp/nmp_cache.js may simply not be there. The screen must degrade, not break.
      expect(parseDeviceJson(''), isEmpty);
      expect(parseDeviceJson('not json at all'), isEmpty);
      expect(parseDeviceJson('[1,2,3]'), isEmpty);
    });

    test('keys are upper-cased, so the join needs no normalisation', () {
      expect(parseDeviceJson('{"aa:bb:cc:dd:ee:ff":{"x":1}}').keys.single, 'AA:BB:CC:DD:EE:FF');
    });
  });

  group('the NVRAM list parsers', () {
    test('dhcp_staticlist gives MAC to reserved IP', () {
      final r = parseDhcpStaticlist(_dhcpStaticlist);
      expect(r['11:22:33:44:55:66'], '192.168.1.87');
      expect(r.length, 2);
    });

    test('custom_clientlist gives MAC to the user name, tolerating short records', () {
      // Records run from six to nine fields on a real router.
      final r = parseCustomClientlistNames('A>11:22:33:44:55:66>0>4>>>>><B>22:33:44:55:66:77>0>9>>');
      expect(r['11:22:33:44:55:66'], 'A');
      expect(r['22:33:44:55:66:77'], 'B');
    });

    test('cfg_device_list gives every MAC to exclude, router and node alike', () {
      expect(parseCfgDeviceListMacs(_cfgDeviceList), {'AA:BB:CC:DD:EE:FF', '33:44:55:66:77:88'});
    });

    test('empty lists parse to nothing', () {
      expect(parseDhcpStaticlist(''), isEmpty);
      expect(parseCustomClientlistNames(''), isEmpty);
      expect(parseCfgDeviceListMacs(''), isEmpty);
    });
  });

  group('buildDeviceList', () {
    test('THE MESH NODE AND THE ROUTER ARE EXCLUDED', () {
      // Without cfg_device_list a mesh node is indistinguishable from a laptop - it carries
      // isGateway "0" in nmp_cache.js exactly like an ordinary client.
      final macs = _join().map((d) => d.mac).toList();
      expect(macs, isNot(contains('33:44:55:66:77:88')), reason: 'mesh node');
      expect(macs, isNot(contains('AA:BB:CC:DD:EE:FF')), reason: 'router');
      expect(macs.length, 3, reason: 'the laptop, the console, and the reserved device no read of the router lists (ID-771)');
    });

    // ID-165, measured 2026-09-27: the web interface and the cache changed within a second of each
    // other; the /jffs inventory was 8.5 minutes late going offline and 3 late coming back.
    test("online comes from the cache, the web interface's source, where the two disagree", () {
      LanDevice join(String inv, String cache) => buildDeviceList(
            nmpClJson: '{"AA:BB:CC:00:00:01":{"name":"tablet","online":$inv}}',
            nmpCache: '{"AA:BB:CC:00:00:01":{"name":"tablet","ip":"192.168.1.30","isOnline":"$cache"}}',
            customClientlist: '',
            dhcpStaticlist: '',
            cfgDeviceList: '',
          ).single;
      expect(join('1', '0').online, isFalse, reason: 'switched off: the inventory has not caught up');
      expect(join('0', '1').online, isTrue, reason: 'switched back on: the same lag the other way');
    });

    test('a device the cache does not list takes its state from the inventory', () {
      final d = buildDeviceList(
        nmpClJson: '{"AA:BB:CC:00:00:01":{"name":"ghost","online":0}}',
        nmpCache: '{"maclist":[],"ClientAPILevel":"5"}',
        customClientlist: '',
        dhcpStaticlist: '<AA:BB:CC:00:00:01>192.168.1.31>>Ghost',
        cfgDeviceList: '',
      ).single;
      expect(d.online, isFalse);
    });

    // ID-715, measured 2026-11-25: a device that had left was in the inventory with `online: 1`, and in no
    // cache, neighbour table or lease; the web interface showed it offline and the app showed it online.
    test('a device the cache leaves out, when the cache lists others, is offline whatever the inventory says', () {
      final devices = buildDeviceList(
        nmpClJson: '{"AA:BB:CC:00:00:01":{"name":"gone","online":1},"AA:BB:CC:00:00:02":{"name":"here","online":1}}',
        nmpCache: '{"AA:BB:CC:00:00:02":{"name":"here","ip":"192.168.1.40","isOnline":"1"}}',
        customClientlist: '',
        dhcpStaticlist: '<AA:BB:CC:00:00:01>192.168.1.41>>Gone',
        cfgDeviceList: '',
      );
      expect(devices.firstWhere((d) => d.mac == 'AA:BB:CC:00:00:01').online, isFalse);
      expect(devices.firstWhere((d) => d.mac == 'AA:BB:CC:00:00:02').online, isTrue);
    });

    test('with no device in the cache at all the inventory decides, as just after a restart', () {
      for (final cache in ['', '{}', '{"maclist":[],"ClientAPILevel":"5"}']) {
        final d = buildDeviceList(
          nmpClJson: '{"AA:BB:CC:00:00:01":{"name":"quiet","online":1}}',
          nmpCache: cache,
          customClientlist: '',
          dhcpStaticlist: '',
          cfgDeviceList: '',
        ).single;
        expect(d.online, isTrue, reason: 'cache "$cache"');
      }
    });

    test('a device listed in the cache with no isOnline field takes its state from the inventory', () {
      final d = buildDeviceList(
        nmpClJson: '{"AA:BB:CC:00:00:01":{"name":"x","online":0}}',
        nmpCache: '{"AA:BB:CC:00:00:01":{"name":"x","ip":"192.168.1.5"}}',
        customClientlist: '',
        dhcpStaticlist: '',
        cfgDeviceList: '',
      ).single;
      expect(d.online, isFalse, reason: 'listed in the cache without a state: the inventory decides');
    });

    test('an OFFLINE device keeps its address and stays assignable', () {
      final box = _join().firstWhere((d) => d.mac == '11:22:33:44:55:66');
      expect(box.ip, '192.168.1.87');
      expect(box.assignable, isTrue);
    });

    test('nickName wins over the detected name', () {
      expect(_join().firstWhere((d) => d.mac == '11:22:33:44:55:66').displayName, 'Console');
    });

    test('an empty nickName falls through to the detected name', () {
      expect(_join().firstWhere((d) => d.mac == '22:33:44:55:66:77').displayName, 'laptop');
    });

    test('reserved comes from dhcp_staticlist membership', () {
      final devices = _join();
      expect(devices.firstWhere((d) => d.mac == '11:22:33:44:55:66').reserved, isTrue);
      expect(devices.firstWhere((d) => d.mac == '22:33:44:55:66:77').reserved, isFalse);
    });

    group('which address a device is shown at (ID-644)', () {
      // The cache holds each device's last-seen address. The laptop is on and the console is off.
      String cacheWith({required String consoleIp, required String laptopIp}) => '''
{
  "maclist": ["11:22:33:44:55:66","22:33:44:55:66:77"],
  "11:22:33:44:55:66": {"name":"console","nickName":"Console","ip":"$consoleIp","isOnline":"0","type":"76"},
  "22:33:44:55:66:77": {"name":"laptop","nickName":"","ip":"$laptopIp","isOnline":"1","type":"9"}
}''';

      String addressOf(List<LanDevice> devices, String mac) => devices.firstWhere((d) => d.mac == mac).ip!;

      test('an offline device with a reservation is shown at the reservation, not its stale last-seen address', () {
        final devices = _join(cache: cacheWith(consoleIp: '192.168.1.98', laptopIp: '192.168.1.20'));
        expect(addressOf(devices, '11:22:33:44:55:66'), '192.168.1.87', reason: 'the reservation: where it will be when it reconnects');
      });

      test('an online device is shown at the address the cache has now, even when its reservation differs', () {
        final devices = buildDeviceList(
          nmpClJson: _nmpClJson,
          nmpCache: cacheWith(consoleIp: '192.168.1.87', laptopIp: '192.168.1.20'),
          customClientlist: _customClientlist,
          dhcpStaticlist: '<22:33:44:55:66:77>192.168.1.25>>Laptop',
          cfgDeviceList: _cfgDeviceList,
        );
        expect(addressOf(devices, '22:33:44:55:66:77'), '192.168.1.20', reason: 'its lease has not renewed yet, so this is the address in use');
      });

      test('an offline device with no reservation keeps its last-seen address', () {
        final devices = buildDeviceList(
          nmpClJson: _nmpClJson,
          nmpCache: cacheWith(consoleIp: '192.168.1.98', laptopIp: '192.168.1.20'),
          customClientlist: _customClientlist,
          dhcpStaticlist: '',
          cfgDeviceList: _cfgDeviceList,
        );
        expect(addressOf(devices, '11:22:33:44:55:66'), '192.168.1.98', reason: 'the only address anything knows');
      });
    });

    group('the warnings for an address that no longer fits (ID-644)', () {
      const pinnedHere = LanDevice(mac: 'AA:AA:AA:AA:AA:01', ip: '192.168.1.81', reserved: true, reservedIp: '192.168.1.75');

      test('a pinned device at an address other than its reservation is warned about, naming both', () {
        final note = addressMismatchNote(pinnedHere, pinned: true);
        expect(note, contains('192.168.1.81'));
        expect(note, contains('192.168.1.75'));
      });

      test('no warning when it is not pinned, has no reservation, or is at its reserved address', () {
        expect(addressMismatchNote(pinnedHere, pinned: false), isNull);
        expect(addressMismatchNote(const LanDevice(mac: 'AA:AA:AA:AA:AA:02', ip: '192.168.1.81'), pinned: true), isNull);
        expect(addressMismatchNote(const LanDevice(mac: 'AA:AA:AA:AA:AA:03', ip: '192.168.1.75', reservedIp: '192.168.1.75'), pinned: true), isNull);
      });

      test('an assigned rule whose address no device has is returned, and one that matches a device, or is not assigned, is not', () {
        final policies = [
          DevicePolicy(['1', '192.168.1.81', '', '9', '']), // no device has this address
          DevicePolicy(['1', '192.168.1.75', '', '9', '']), // the device above, once it is at its reservation
          DevicePolicy(['0', '192.168.1.99', '', '0', '']), // a placeholder, not assigned
        ];
        final orphans = policiesWithoutDevice(const [LanDevice(mac: 'AA:AA:AA:AA:AA:01', ip: '192.168.1.75')], policies);
        expect(orphans.map((p) => p.ip), ['192.168.1.81']);
      });

      test('buildDeviceList carries the reserved address', () {
        final devices = _join();
        expect(devices.firstWhere((d) => d.mac == '11:22:33:44:55:66').reservedIp, '192.168.1.87');
        expect(devices.firstWhere((d) => d.mac == '22:33:44:55:66:77').reservedIp, isNull);
      });
    });

    test('with no /tmp cache, the reservation supplies the address', () {
      // /tmp is rebuilt at boot, so a device that has not connected since has no cache entry. A
      // reserved one still has an address; an unreserved one has none at all and cannot be
      // assigned, because the policy record is keyed by IP.
      final devices = _join(cache: '');
      final box = devices.firstWhere((d) => d.mac == '11:22:33:44:55:66');
      expect(box.ip, '192.168.1.87', reason: 'from dhcp_staticlist');
      expect(box.customName, 'Console', reason: 'from custom_clientlist');

      final laptop = devices.firstWhere((d) => d.mac == '22:33:44:55:66:77');
      expect(laptop.ip, isNull);
      expect(laptop.assignable, isFalse, reason: 'unreserved, and no cached address to fall back on');
    });

    // Online first, then by name. 'Console' sorts before 'laptop' alphabetically but is offline,
    // so it sinks - scrolling past greyed rows to reach a device that is actually there was the
    // common case on a list this long.
    test('the result comes back sorted, online devices first', () {
      expect(_join().map((d) => d.displayName).toList(), ['laptop', 'Console', '44:55:66:77:88:99']);
    });

    // ID-771, measured on a stock router after a firmware change: the inventory held the 8 devices seen since, the router
    // kept its 16 reservations and 12 names, and the 8 others, off and pinned, were missing from DEVICES.
    group('a device the inventory and the cache do not know (ID-771)', () {
      test('is listed, off, at its reservation, and a name the user gave it is its name', () {
        final devices = buildDeviceList(
          nmpClJson: _nmpClJson,
          nmpCache: _nmpCache,
          customClientlist: '$_customClientlist<Printer>77:88:99:AA:BB:CC>0>0>>>>>',
          dhcpStaticlist: '$_dhcpStaticlist<77:88:99:AA:BB:CC>192.168.1.50>>Printer',
          cfgDeviceList: _cfgDeviceList,
        );
        final printer = devices.singleWhere((d) => d.mac == '77:88:99:AA:BB:CC');
        expect(printer.online, isFalse);
        expect(printer.ip, '192.168.1.50');
        expect(printer.displayName, 'Printer');
        expect(printer.reserved, isTrue);
        expect(printer.assignable, isTrue);
      });

      test('is listed from a name alone, with no address, and is not assignable', () {
        final devices = buildDeviceList(
          nmpClJson: '{}',
          nmpCache: '{}',
          customClientlist: 'Old phone>77:88:99:AA:BB:CC>0>0>>>>>',
          dhcpStaticlist: '',
          cfgDeviceList: '',
        );
        expect(devices.single.displayName, 'Old phone');
        expect(devices.single.online, isFalse);
        expect(devices.single.ip, isNull);
        expect(devices.single.assignable, isFalse);
      });

      test('is not listed twice when the inventory knows it, and the mesh node and the router stay out', () {
        final macs = _join().map((d) => d.mac).toList();
        expect(macs.toSet().length, macs.length);
        final withNode = buildDeviceList(
          nmpClJson: _nmpClJson,
          nmpCache: _nmpCache,
          customClientlist: _customClientlist,
          dhcpStaticlist: '$_dhcpStaticlist<33:44:55:66:77:88>192.168.1.90>>node<AA:BB:CC:DD:EE:FF>192.168.1.1>>router',
          cfgDeviceList: _cfgDeviceList,
        );
        expect(withNode.map((d) => d.mac), isNot(contains('33:44:55:66:77:88')));
        expect(withNode.map((d) => d.mac), isNot(contains('AA:BB:CC:DD:EE:FF')));
      });
    });

    test('a device known only to the cache is still listed', () {
      // The two files agreed on the test router, but one that knows a device the other does not
      // should be listed rather than silently dropped.
      final devices = buildDeviceList(
        nmpClJson: '{}',
        nmpCache: '{"55:66:77:88:99:AA":{"nickName":"Only","ip":"192.168.1.5"}}',
        customClientlist: '',
        dhcpStaticlist: '',
        cfgDeviceList: '',
      );
      expect(devices.single.displayName, 'Only');
      expect(devices.single.online, isTrue, reason: 'unknown liveness is not reported as offline');
    });
  });
}
