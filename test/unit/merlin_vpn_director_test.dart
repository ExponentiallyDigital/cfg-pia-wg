// test/unit/merlin_vpn_director_test.dart - VPN Director's rules as DEVICES and the widget use them
// on Merlin (ID-557). The file format, rule numbers and behaviour are as measured on 3004.388.13_0,
// 2026-11-12 to 14; addresses are invented.
import 'package:cfg_pia_wg/device_assignment.dart' show assignedIndexFor;
import 'package:cfg_pia_wg/merlin_guard.dart';
import 'package:cfg_pia_wg/merlin_vpn_director.dart';
import 'package:flutter_test/flutter_test.dart';

const _subnet = '192.168.1.0/24';

void main() {
  group('the rules file', () {
    const raw = '<0>wanpin>192.168.1.94>>WAN<1>vd1 (tablet to NZ)>192.168.1.55>>WGC1<1>default (all devices to mel)>192.168.1.0/24>>WGC5';

    test('reads each record, and writes it back byte for byte, with no trailing newline', () {
      final rules = parseVpnDirectorRules(raw);
      expect(rules.map((r) => r.desc), ['wanpin', 'vd1 (tablet to NZ)', 'default (all devices to mel)']);
      expect(serialiseVpnDirectorRules(rules), raw);
      expect(serialiseVpnDirectorRules(rules).endsWith('\n'), isFalse);
    });

    test('an empty or missing file is no rules, and writes as nothing', () {
      expect(parseVpnDirectorRules(''), isEmpty);
      expect(serialiseVpnDirectorRules(const []), '');
    });

    test("a rule DEVICES doesn't own - a range, a remote address, OpenVPN - isn't a device rule", () {
      expect(const VpnDirectorRule(['1', 'r', '192.168.1.0/24', '', 'WGC1']).isDeviceRule, isFalse);
      expect(const VpnDirectorRule(['1', 'r', '192.168.1.5', '8.8.8.8', 'WGC1']).isDeviceRule, isFalse);
      expect(const VpnDirectorRule(['1', 'r', '192.168.1.5', '', 'OVPN1']).isDeviceRule, isFalse);
      expect(const VpnDirectorRule(['1', 'r', '192.168.1.5', '', 'WAN']).isDeviceRule, isTrue);
    });
  });

  group('as stock-shaped data', () {
    final rules = parseVpnDirectorRules(
        '<1>phone>192.168.1.94>>WAN<1>tablet>192.168.1.55>>WGC1<0>desktop>192.168.1.250>>WGC5<1>default>192.168.1.0/24>>WGC5');

    test('a slot is pinned to 10 - slot, WAN to 0, and a switched-off rule follows the default', () {
      final p = merlinPolicies(rules);
      expect(assignedIndexFor(p, '192.168.1.55'), 9);
      expect(assignedIndexFor(p, '192.168.1.94'), 0);
      expect(assignedIndexFor(p, '192.168.1.250'), isNull);
    });

    test('the default is the whole-network rule, and the internet when there is none', () {
      expect(merlinDefaultIndex(rules, _subnet), 5);
      expect(merlinDefaultIndex(parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC1'), _subnet), 0);
      expect(merlinDefaultIndex(parseVpnDirectorRules('<0>default>192.168.1.0/24>>WGC5'), _subnet), 0,
          reason: 'switched off');
    });

    test('slots become profiles with an index of 10 - slot, active when enabled', () {
      final p = parseMerlinSlots('1>pia-nz>1\n2>>\n3>>\n4>>\n5>pia-aus_melbourne>0');
      expect([for (final r in p) (r.slot, r.desc, r.active, r.vpncStateIndex)],
          [(1, 'pia-nz', true, 9), (5, 'pia-aus_melbourne', false, 5)]);
    });

    test('the LAN as a network, from address and netmask', () {
      expect(lanSubnet('192.168.1.254', '255.255.255.0'), '192.168.1.0/24');
      expect(lanSubnet('10.1.2.3', '255.255.0.0'), '10.1.0.0/16');
      expect(lanSubnet('', '255.255.255.0'), '');
    });
  });

  group("DEVICES' changes", () {
    final base = parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC1<1>default>192.168.1.0/24>>WGC5');

    test('a new pin adds a rule named for the device, after the others', () {
      final out = applyMerlinChanges(base, changes: {'192.168.1.20': 9}, subnet: _subnet, names: {'192.168.1.20': 'Box'});
      expect(serialiseVpnDirectorRules(out), '<1>tablet>192.168.1.55>>WGC1<1>default>192.168.1.0/24>>WGC5<1>Box>192.168.1.20>>WGC1');
    });

    test("a device's own rule is switched, keeping its description, and unpinning switches it off", () {
      final moved = applyMerlinChanges(base, changes: {'192.168.1.55': 0}, subnet: _subnet);
      expect(moved.first.serialise(), '1>tablet>192.168.1.55>>WAN');
      final unpinned = applyMerlinChanges(base, changes: {'192.168.1.55': null}, subnet: _subnet);
      expect(unpinned.first.serialise(), '0>tablet>192.168.1.55>>WGC1');
    });

    test('the default: moved, switched off for the internet, or added when there is none', () {
      expect(applyMerlinChanges(base, changes: const {}, newDefaultIndex: 9, subnet: _subnet).last.serialise(),
          '1>default>192.168.1.0/24>>WGC1');
      expect(applyMerlinChanges(base, changes: const {}, newDefaultIndex: 0, subnet: _subnet).last.serialise(),
          '0>default>192.168.1.0/24>>WGC5');
      final none = parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC1');
      expect(applyMerlinChanges(none, changes: const {}, newDefaultIndex: 5, subnet: _subnet).last.serialise(),
          '1>$kDefaultRuleDesc>192.168.1.0/24>>WGC5');
    });

    test('a pin to a slot above the default is found, and none when the default is the internet', () {
      final above = parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC5<1>default>192.168.1.0/24>>WGC1');
      expect(pinsAboveDefault(above, _subnet), ['192.168.1.55']);
      expect(pinsAboveDefault(base, _subnet), isEmpty, reason: 'wgc1 is below the default on wgc5');
      expect(pinsAboveDefault(parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC5'), _subnet), isEmpty);
    });

    test("a description loses the characters the web page refuses, and is cut to its 32", () {
      expect(vpnDirectorDesc("Ann's <tablet> 100%", fallback: 'x'), 'Anns tablet 100');
      expect(vpnDirectorDesc('<>', fallback: '192.168.1.5'), '192.168.1.5');
      expect(vpnDirectorDesc('a' * 40, fallback: 'x'), 'a' * 32);
    });
  });

  group('the read-back', () {
    final rules = parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC1<1>phone>192.168.1.94>>WAN<1>default>192.168.1.0/24>>WGC5');

    test('nothing to say when the kernel holds every rule', () {
      const ip = '0: from all lookup local\n10010: from 192.168.1.94 lookup main\n11210: from 192.168.1.55 lookup wgc1\n'
          '11409: from 192.168.1.55 prohibit\n12010: from 192.168.1.0/24 lookup wgc5';
      expect(merlinRuleProblems(rules, _subnet, ip), isEmpty);
    });

    test("names what's missing: a device's rule, its hold, and the default's", () {
      expect(merlinRuleProblems(rules, _subnet, '11210: from 192.168.1.55 lookup wgc1'), [
        '192.168.1.55 is not limited to its tunnel',
        '192.168.1.94 has no VPN Director rule',
        'the default connection has no rule',
      ]);
    });
  });

  // ID-606: DELETE on Merlin left a deleted slot's devices pointed at it, held offline by the guard,
  // after a confirmation that said they would be moved to the Internet.
  group('a slot let go, for DELETE', () {
    final rules = parseVpnDirectorRules('<1>tablet>192.168.1.55>>WGC3<0>phone>192.168.1.94>>WGC3<1>desktop>192.168.1.250>>WGC1'
        '<1>range>192.168.1.128/25>>WGC3<1>site>192.168.1.60>8.8.8.8>WGC3<1>default>192.168.1.0/24>>WGC3');

    test("its device rules go to WAN, on or off as they were, and the default it carried is switched off", () {
      expect(
        serialiseVpnDirectorRules(releaseMerlinSlot(rules, 3, _subnet)),
        '<1>tablet>192.168.1.55>>WAN<0>phone>192.168.1.94>>WAN<1>desktop>192.168.1.250>>WGC1'
        '<1>range>192.168.1.128/25>>WGC3<1>site>192.168.1.60>8.8.8.8>WGC3<0>default>192.168.1.0/24>>WGC3',
      );
    });

    test("another slot's rules, and the user's own ranges and remote addresses, pass through", () {
      final out = releaseMerlinSlot(rules, 1, _subnet);
      expect(out[2].serialise(), '1>desktop>192.168.1.250>>WAN');
      expect([for (final i in [0, 1, 3, 4, 5]) out[i].serialise()], [for (final i in [0, 1, 3, 4, 5]) rules[i].serialise()]);
    });

    test('with nothing sent to the slot, nothing changes', () {
      expect(serialiseVpnDirectorRules(releaseMerlinSlot(rules, 5, _subnet)), serialiseVpnDirectorRules(rules));
    });

    test('the devices it moves are the ones with a rule switched on', () {
      expect(devicesSentTo(rules, 3), ['192.168.1.55']);
      expect(devicesSentTo(rules, 2), isEmpty);
    });
  });

  test("the guard script's priorities are the Dart constants", () {
    for (var slot = 1; slot <= 5; slot++) {
      expect(kMerlinGuardRules, contains(merlinGuardPriority(slot)));
    }
    expect(kMerlinGuardRules, contains(kMerlinRouterExemptPriority));
    expect(kMerlinGuardScript, contains("OURS='^($kMerlinRouterExemptPriority|11409|11609|11809|12009|12209):'"));
    expect(kMerlinGuardScript, contains('echo "$kMerlinRouterExemptPriority \$LANIP lookup main"'));
    expect(kMerlinGuardScript, contains('\$((${merlinGuardPriority(0)} + 200 * N))'));
    expect(merlinGuardPriority(1), 11409, reason: 'the top of wgc1 range, measured to hold on 2026-11-14');
  });

  // ID-596: the rules the app does not own. The file's shape is the maintainer's router's of 2026-11-29: device rules to one
  // tunnel, a whole-network default to the same tunnel, and a switched-off whole-network rule to the WAN. Names and addresses
  // are invented.
  group('the rules the app does not own (ID-596)', () {
    const lan = '192.168.1.0/24';
    List<VpnDirectorRule> parse(String s) => parseVpnDirectorRules(s);

    test('DEVICES\' own rules and the default are not foreign; a range, a remote address, OpenVPN and a whole-network WAN rule are', () {
      final rules = parse('<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5<1>Box>192.168.1.20>>WGC5<0>>192.168.1.0/24>>WAN'
          '<1>wanpin>192.168.1.87>203.0.113.9>WAN<1>vd2>192.168.1.64/30>>WGC1<1>work>192.168.1.200>>OVPN1');
      expect([for (final f in foreignRules(rules, lan)) f.rule.desc], ['', 'wanpin', 'vd2', 'work']);
      expect([for (final f in foreignRules(rules, lan)) f.index], [2, 3, 4, 5]);
      expect(foreignRules(rules, ''), hasLength(5), reason: 'with no LAN network known the default cannot be told from a range');
    });

    test('actions keep a rule in place when it is switched, drop it when deleted, and ignore an index that is not there', () {
      final rules = parse('<1>a>192.168.1.1>>WGC1<1>b>192.168.1.2>>WGC1<0>c>192.168.1.3>>WGC1');
      final out = applyRuleActions(rules, {0: RuleAction.switchOff, 1: RuleAction.delete, 2: RuleAction.switchOn, 9: RuleAction.delete});
      expect(serialiseVpnDirectorRules(out), '<0>a>192.168.1.1>>WGC1<1>c>192.168.1.3>>WGC1');
      expect(serialiseVpnDirectorRules(applyRuleActions(rules, {})), serialiseVpnDirectorRules(rules), reason: 'no action changes nothing');
    });

    test('kernel priorities: the WAN from 10010, each tunnel from 11010 plus 200 a slot, file order among those switched on', () {
      final rules = parse('<1>a>192.168.1.1>>WGC5<0>b>192.168.1.2>>WGC5<1>c>192.168.1.3>>WGC5<1>d>192.168.1.4>>WGC1<1>e>192.168.1.5>>WAN<1>f>192.168.1.6>>OVPN1');
      expect(kernelPriority(rules, 0), 12010);
      expect(kernelPriority(rules, 2), 12011, reason: 'the switched-off rule before it takes no place');
      expect(kernelPriority(rules, 3), 11210);
      expect(kernelPriority(rules, 4), 10010);
      expect(kernelPriority(rules, 5), isNull, reason: 'OpenVPN\'s range is not confirmed');
      expect(kernelPriority(rules, 0), merlinGuardPriority(5) - 199, reason: 'the block of a slot is 200 wide and ends at the guard priority: 12209');
    });

    test('an address is covered by itself, its range, and an empty local; not by another range or a bad one', () {
      expect(coversAddress('192.168.1.20', '192.168.1.20'), isTrue);
      expect(coversAddress('192.168.1.0/24', '192.168.1.99'), isTrue);
      expect(coversAddress('192.168.1.64/30', '192.168.1.66'), isTrue);
      expect(coversAddress('192.168.1.64/30', '192.168.1.68'), isFalse);
      expect(coversAddress('', '192.168.1.5'), isTrue);
      expect(coversAddress('0.0.0.0/0', '10.1.1.1'), isTrue);
      expect(coversAddress('192.168.2.0/24', '192.168.1.5'), isFalse);
      expect(coversAddress('192.168.1.20', '192.168.1.21'), isFalse);
      expect(coversAddress('nonsense', '192.168.1.5'), isFalse);
      expect(coversAddress('192.168.1.0/40', '192.168.1.5'), isFalse);
    });

    test('a foreign rule that acts before a pin and sends the device elsewhere is flagged; one that acts after, or sends it the same way, is not', () {
      // wanpin is a range to the WAN, whose rules act before every tunnel's, so it beats the pins to wgc1 inside it (one address
      // to the WAN is DEVICES' own rule, not a foreign one).
      final rules = parse('<1>robo>192.168.1.87>>WGC1<1>wanpin>192.168.1.80/28>>WAN<1>other>192.168.1.88>>WGC1<1>far>192.168.1.40>>WGC1');
      expect(overridesOfPins(rules, lan), {'192.168.1.87': [1], '192.168.1.88': [1]}, reason: '.40 is outside the range');
      // A range to another tunnel in a higher slot acts after a pin to wgc1.
      final later = parse('<1>robo>192.168.1.87>>WGC1<1>r>192.168.1.80/28>>WGC3');
      expect(overridesOfPins(later, lan), isEmpty);
      // The same range to a lower slot acts before the pin to wgc3.
      final earlier = parse('<1>robo>192.168.1.87>>WGC3<1>r>192.168.1.80/28>>WGC1');
      expect(overridesOfPins(earlier, lan), {'192.168.1.87': [1]});
      // To the same tunnel as the pin is no override.
      expect(overridesOfPins(parse('<1>robo>192.168.1.87>>WGC1<1>r>192.168.1.80/28>>WGC1'), lan), isEmpty);
    });

    test('a switched-off foreign rule overrides nothing, and an OpenVPN rule that covers the device may', () {
      expect(overridesOfPins(parse('<1>robo>192.168.1.87>>WGC1<0>wanpin>192.168.1.80/28>>WAN'), lan), isEmpty);
      expect(overridesOfPins(parse('<1>robo>192.168.1.87>>WGC1<1>work>192.168.1.80/28>>OVPN1'), lan), {'192.168.1.87': [1]});
    });

    test('the effect of switching a flagged rule off is that nothing is flagged', () {
      final rules = parse('<1>robo>192.168.1.87>>WGC1<1>wanpin>192.168.1.80/28>>WAN');
      expect(overridesOfPins(rules, lan), isNotEmpty);
      expect(overridesOfPins(applyRuleActions(rules, {1: RuleAction.switchOff}), lan), isEmpty);
      expect(overridesOfPins(applyRuleActions(rules, {1: RuleAction.delete}), lan), isEmpty);
    });
  });
}
