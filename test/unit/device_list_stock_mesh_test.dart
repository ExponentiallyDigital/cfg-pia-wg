// test/unit/device_list_stock_mesh_test.dart - DEVICES on stock: which devices are on, read from the AiMesh client
// list, and the AiMesh node left out while it is off (ID-807).
//
// Shaped as stock 3.0.0.4.388_24386 holds them, measured 2026-12-03: `/tmp/nmp_cache.js` listing only some of the
// devices that are on (none on 5 GHz), `/jffs/nmp_cl_json.js` with no addresses, `/tmp/clientlist.json` with every
// device that is on and its address, and the node in `cfg_relist` but not `cfg_device_list`. MACs and addresses are
// invented - see test/unit/no_lan_identifiers_test.dart.
import 'package:cfg_pia_wg/device_assignment.dart';
import 'package:cfg_pia_wg/device_liveness.dart';
import 'package:flutter_test/flutter_test.dart';

// The inventory: a NAS, a tablet and a phone on, a console off, and the node off. No addresses, as stock keeps it.
const _inventory = '''
{
  "11:00:00:00:00:01": {"mac":"11:00:00:00:00:01","name":"nas","type":0,"online":1},
  "11:00:00:00:00:02": {"mac":"11:00:00:00:00:02","name":"tablet","type":9,"online":1},
  "11:00:00:00:00:03": {"mac":"11:00:00:00:00:03","name":"phone","type":9,"online":1},
  "11:00:00:00:00:04": {"mac":"11:00:00:00:00:04","name":"console","type":0,"online":0},
  "11:00:00:00:00:09": {"mac":"11:00:00:00:00:09","name":"RT-EFGH","type":24,"online":0}
}''';

// The cache: the NAS alone, as stock's left out the 5 GHz devices that were on.
const _cache = '''
{
  "maclist": ["11:00:00:00:00:01"],
  "ClientAPILevel": "5",
  "11:00:00:00:00:01": {"name":"nas","nickName":"NAS","ip":"192.168.1.200","isOnline":"1","from":"networkmapd"}
}''';

// The AiMesh client list: the NAS wired, the tablet and the phone on 5 GHz.
const _clientlist = '{"AA:BB:CC:DD:EE:FF":{"2G":{},"5G":{"11:00:00:00:00:02":{"ip":"192.168.1.160","rssi":"-48"},'
    '"11:00:00:00:00:03":{"ip":"192.168.1.51","rssi":"-66"}},"wired_mac":{"11:00:00:00:00:01":{"ip":"192.168.1.200"}}}}';

const _relist = '<11:00:00:00:00:09>11:00:00:00:00:0A>11:00:00:00:00:0B>1525499800';
const _cfgDeviceList = '<RT-ABCD>192.168.1.1>AA:BB:CC:DD:EE:FF>1';

List<LanDevice> _join({String clientlist = _clientlist, String relist = _relist}) => buildDeviceList(
      nmpClJson: _inventory,
      nmpCache: _cache,
      customClientlist: '',
      dhcpStaticlist: '',
      cfgDeviceList: _cfgDeviceList,
      mesh: (clientlist: clientlist, nodes: relist),
    );

LanDevice _by(List<LanDevice> d, String mac) => d.firstWhere((x) => x.mac == mac);

/// The router's live tables as [buildDeviceList] sees them: every device on, at [neighbour] when the table has it.
class _Live implements LiveDeviceSource {
  const _Live(this.neighbour, {this.on = true});
  final String? neighbour;
  final bool on;
  @override
  bool online(String mac, String? ip) => on;
  @override
  String? address(String mac) => neighbour;
}

// Measured on stock 2026-12-21: three devices given a static address each kept their old DHCP address in the AiMesh list, while the
// neighbour table, the cache and the reservation had the new one (ID-986). The addresses here are invented.
const _oldList = '{"AA:BB:CC:DD:EE:FF":{"wired_mac":{"11:00:00:00:00:02":{"ip":"192.168.1.58"}}}}';
String _cacheWith(String ip) => '{"maclist":["11:00:00:00:00:02"],"11:00:00:00:00:02":{"name":"tablet","ip":"$ip","isOnline":"1"}}';

LanDevice _addressOf({String cache = '{}', String reserved = '', LiveDeviceSource? liveSource, String list = _oldList}) => _by(
    buildDeviceList(
      nmpClJson: _inventory,
      nmpCache: cache,
      customClientlist: '',
      dhcpStaticlist: reserved.isEmpty ? '' : '<11:00:00:00:00:02>$reserved>>tablet',
      cfgDeviceList: _cfgDeviceList,
      mesh: (clientlist: list, nodes: ''),
      liveSource: liveSource,
    ),
    '11:00:00:00:00:02');

void main() {
  group('stock: the AiMesh client list says which devices are on (ID-807)', () {
    test('a device the cache leaves out is on, at the list\'s address, and assignable', () {
      final d = _join();
      expect(_by(d, '11:00:00:00:00:02').online, isTrue);
      expect(_by(d, '11:00:00:00:00:02').ip, '192.168.1.160');
      expect(_by(d, '11:00:00:00:00:03').online, isTrue);
      expect(_by(d, '11:00:00:00:00:03').assignable, isTrue);
    });

    test('a device in neither the list nor the cache is off, whatever the inventory says (ID-715 kept)', () {
      final inv = _inventory.replaceFirst('"name":"console","type":0,"online":0', '"name":"console","type":0,"online":1');
      final d = buildDeviceList(
          nmpClJson: inv, nmpCache: _cache, customClientlist: '', dhcpStaticlist: '', cfgDeviceList: _cfgDeviceList,
          mesh: (clientlist: _clientlist, nodes: _relist));
      expect(_by(d, '11:00:00:00:00:04').online, isFalse);
      expect(_by(d, '11:00:00:00:00:04').ip, isNull, reason: 'no source has its address: connect this device once');
    });

    test('the cache saying a device is on still counts when the list leaves it out', () {
      final d = _join(clientlist: '{"AA:BB:CC:DD:EE:FF":{"5G":{"11:00:00:00:00:02":{"ip":"192.168.1.160"}}}}');
      expect(_by(d, '11:00:00:00:00:01').online, isTrue);
      expect(_by(d, '11:00:00:00:00:01').ip, '192.168.1.200');
    });

    test('online devices come first, so the list sorts as the ASUS app does', () {
      final d = _join();
      expect(d.takeWhile((x) => x.online).map((x) => x.mac).toSet(),
          {'11:00:00:00:00:01', '11:00:00:00:00:02', '11:00:00:00:00:03'});
    });

    test('a paired AiMesh node is left out while it is off, from cfg_relist', () {
      expect(_join().any((x) => x.mac == '11:00:00:00:00:09'), isFalse);
      expect(_join(relist: '').any((x) => x.mac == '11:00:00:00:00:09'), isTrue,
          reason: 'without cfg_relist the node read as a device, the fault');
    });

    test('with no AiMesh list the reading is as before, so Merlin, which passes none, is unchanged', () {
      final before = buildDeviceList(
          nmpClJson: _inventory, nmpCache: _cache, customClientlist: '', dhcpStaticlist: '', cfgDeviceList: _cfgDeviceList);
      final now = _join(clientlist: '', relist: '');
      expect([for (final x in now) '${x.mac} ${x.online} ${x.ip}'], [for (final x in before) '${x.mac} ${x.online} ${x.ip}']);
      expect(_by(before, '11:00:00:00:00:02').online, isFalse, reason: 'the old reading: off, the fault on stock');
    });

    test('a malformed or empty list is no list', () {
      expect(parseMeshClientlist(''), isEmpty);
      expect(parseMeshClientlist('not json'), isEmpty);
      expect(parseMeshClientlist('[1,2]'), isEmpty);
      expect(parseMeshClientlist('{"AA:BB:CC:DD:EE:FF":{"5G":{"11:00:00:00:00:02":"x"}}}'), {'11:00:00:00:00:02': ''});
    });

    test('a device given a static address is at that address: the neighbour table, then the cache, then the reservation, not the old list',
        () {
      expect(_addressOf(liveSource: const _Live('192.168.1.110'), cache: _cacheWith('192.168.1.111'), reserved: '192.168.1.112').ip,
          '192.168.1.110');
      expect(_addressOf(liveSource: const _Live(null), cache: _cacheWith('192.168.1.111'), reserved: '192.168.1.112').ip, '192.168.1.111');
      expect(_addressOf(liveSource: const _Live(null), reserved: '192.168.1.112').ip, '192.168.1.112');
    });

    test('without the live tables, as the widget reads it, the cache and then the reservation still come before the list', () {
      expect(_addressOf(cache: _cacheWith('192.168.1.111'), reserved: '192.168.1.112').ip, '192.168.1.111');
      expect(_addressOf(reserved: '192.168.1.112').ip, '192.168.1.112');
    });

    test('the list still answers when nothing else has an address, as for the 5 GHz devices the cache left out (ID-807)', () {
      expect(_addressOf(liveSource: const _Live(null)).ip, '192.168.1.58');
      expect(_addressOf().ip, '192.168.1.58');
    });

    test('an offline device keeps its reservation first, and is not given the old address while any other is known', () {
      const off = _Live(null, on: false);
      expect(_addressOf(liveSource: off, reserved: '192.168.1.112', cache: _cacheWith('192.168.1.111')).ip, '192.168.1.112');
      expect(_addressOf(liveSource: off, cache: _cacheWith('192.168.1.111')).ip, '192.168.1.111');
    });

    test('a MAC with two neighbour entries takes the reachable one, whichever line comes last', () {
      const fresh = '192.168.1.110 dev br0 lladdr 11:00:00:00:00:02 REACHABLE';
      const old = '192.168.1.58 dev br0 lladdr 11:00:00:00:00:02 STALE';
      for (final lines in ['$fresh\n$old', '$old\n$fresh']) {
        expect(parseNeighbours(lines).byMac['11:00:00:00:00:02']!.ip, '192.168.1.110', reason: lines);
      }
    });

    test('cfg_relist gives every MAC in it', () {
      expect(parseCfgRelistMacs(_relist), {'11:00:00:00:00:09', '11:00:00:00:00:0A', '11:00:00:00:00:0B'});
      expect(parseCfgRelistMacs(''), isEmpty);
    });
  });

  group('kDeviceSourcesCommand: stock\'s reads on stock only (ID-807)', () {
    String output(String firmware) => [
          '',
          '', // dhcp_staticlist
          '', // custom_clientlist
          _cfgDeviceList,
          _inventory,
          _cache,
          firmware,
          _clientlist,
          _relist,
          '',
        ].join(kSourceSeparator);

    test('on stock the tablet the cache left out is named at its address', () {
      expect(deviceNamesByIp(parseDeviceSources(output(''))), containsPair('192.168.1.160', 'tablet'));
    });

    test('on Merlin the two reads are not used', () {
      expect(deviceNamesByIp(parseDeviceSources(output('merlin'))).containsKey('192.168.1.160'), isFalse);
    });

    test('the command reads them, and the firmware, after the five it always read', () {
      expect(kDeviceSourcesCommand, contains('nvram get 3rd-party'));
      expect(kDeviceSourcesCommand, contains('cat /tmp/clientlist.json'));
      expect(kDeviceSourcesCommand, contains('nvram get cfg_relist'));
    });
  });
}
