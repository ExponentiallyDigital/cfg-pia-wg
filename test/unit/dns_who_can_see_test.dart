// test/unit/dns_who_can_see_test.dart - DNS SETTINGS and DNS PATHS say who can see the names in the same three words (ID-786).
//
// The card on DNS SETTINGS said "not encrypted" where DNS PATHS said "encrypted to PIA" for the same lookups, and each was true in its own
// sense. Now the key on DNS PATHS names three tags, the lines carry only those, and nothing else in either screen's code calls a lookup
// encrypted or plain in other words.
import 'dart:io';

import 'package:cfg_pia_wg/router_dns.dart';
import 'package:flutter_test/flutter_test.dart';

import '../router_dns_fixtures.dart';

void main() {
  final blocks = buildDnsRouting(parseDnsRouting(kRoutingFixture, names: {'192.168.1.55': 'TABLET'}, merlin: false), readAt: '04:09:30');
  final key = blocks.whereType<DnsKey>().single;
  final keyed = [for (final r in key.rows) r.$1.label];

  test('the key names the three tags, in the words of the plan', () {
    expect(keyed, ['encrypted', 'plain, inside the tunnel', 'plain, over the internet']);
    expect(key.rows.map((r) => r.$2), ['Only the resolver.', 'PIA and the resolver.', 'Your internet provider and the resolver.']);
  });

  test('every second tag on a line is one the key explains, or a kind of encryption it covers (DoT and DoH are encrypted)', () {
    for (final line in blocks.whereType<DnsFlow>().expand((f) => f.lines)) {
      final tag = line.encryption?.label;
      if (tag == null) continue;
      expect(keyed.contains(tag) || tag.startsWith('encrypted ('), isTrue, reason: '${line.head}: "$tag" is not in the key');
    }
  });

  test('the old words for it are gone from both screens', () {
    for (final file in ['lib/router_dns.dart', 'lib/screens/dns_options_screen.dart', 'lib/screens/router_dns_screen.dart']) {
      final src = File(file).readAsStringSync();
      expect(src, isNot(contains("'encrypted to PIA'")), reason: file);
      expect(src, isNot(contains("'not encrypted'")), reason: file);
      expect(src, isNot(contains('not encrypted, not through a tunnel')), reason: file);
      expect(src, isNot(contains('with no encryption and not through a tunnel')), reason: file);
    }
  });
}
