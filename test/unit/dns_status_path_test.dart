// test/unit/dns_status_path_test.dart - DNS STATUS says which way the router's own lookups go (ID-1111).
//
// A tester saved DNS SETTINGS, read only "The router is answering DNS lookups" and thought nothing had changed. The
// readings below are invented, in the shape the routing command writes: the resolvers, then `ip route get` for each.
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_dns.dart';
import 'package:flutter_test/flutter_test.dart';

import '../router_dns_fixtures.dart';

const String _tunnel = 'dev wgc5 table 205 src 10.0.0.2';
const String _wan = 'via 203.0.113.1 dev eth0 src 203.0.113.2';

DnsRouting _router({required List<String> nameservers, Map<String, String> routes = const {}, List<String> dot = const [], String up = 'wgc5'}) =>
    parseDnsRouting(
        [
          '@@RESOLV',
          for (final n in nameservers) 'nameserver $n',
          '@@DNSMASQ',
          if (dot.isEmpty) 'server=9.9.9.9' else 'server=127.0.1.1',
          '@@NVRAM',
          'wgc5_desc=pia-nz',
          'dnspriv_rulelist=${[for (final a in dot) '<$a>853>dns.example>'].join()}',
          '@@ROUTES',
          for (final e in routes.entries) '${e.key} ${e.key} ${e.value}',
          '@@UP',
          up,
        ].join('\n'),
        names: const {},
        merlin: false);

void main() {
  final slot = 'wgc5:pia-nz';

  test('through a tunnel, out the internet connection, and some of each', () {
    expect(routerOwnPath(_router(nameservers: ['9.9.9.9'], routes: {'9.9.9.9': _tunnel})), englishL10n.dnsStatusOwnTunnel(slot));
    expect(routerOwnPath(_router(nameservers: ['9.9.9.9'], routes: {'9.9.9.9': _wan})), englishL10n.dnsStatusOwnInternet);
    expect(routerOwnPath(_router(nameservers: ['9.9.9.9', '1.1.1.1'], routes: {'9.9.9.9': _tunnel, '1.1.1.1': _wan})),
        englishL10n.dnsStatusOwnMixed(slot));
  });

  test('the forwarder is followed to the encrypted servers it asks', () {
    expect(routerOwnPath(_router(nameservers: ['127.0.1.1'], dot: ['1.1.1.2'], routes: {'1.1.1.2': _tunnel})),
        englishL10n.dnsStatusOwnTunnel(slot));
  });

  test('what was not read, or goes neither way, is unknown and never guessed', () {
    final unknown = englishL10n.dnsStatusOwnUnknown;
    expect(routerOwnPath(parseDnsRouting('', names: const {}, merlin: false)), unknown);
    expect(routerOwnPath(_router(nameservers: ['9.9.9.9'])), unknown, reason: 'no route read');
    expect(routerOwnPath(_router(nameservers: ['9.9.9.9', '1.1.1.1'], routes: {'9.9.9.9': _wan})), unknown, reason: 'one not read');
    expect(routerOwnPath(_router(nameservers: ['9.9.9.9'], routes: {'9.9.9.9': _tunnel}, up: 'br0')), unknown, reason: 'tunnel down');
    expect(routerOwnPath(_router(nameservers: ['192.168.1.5'], routes: {'192.168.1.5': 'dev br0 src 192.168.1.1'})), unknown);
  });

  group('on the screen', () {
    List<DnsBlock> status({required bool answers, DnsRouting? routing}) => buildResolverStatus(
        facts: '@@dnsmasq 100\n@@NVRAM\n',
        checks: answers ? '@@CHECK a\n$kNslookupOkFixture' : '@@CHECK a\n',
        files: '',
        checkedAt: '10:00:00',
        routing: routing);
    final routing = _router(nameservers: ['9.9.9.9'], routes: {'9.9.9.9': _wan});

    test('the line sits under the first sentence', () {
      final lead = status(answers: true, routing: routing).first as DnsVerdict;
      expect(lead.text, '${englishL10n.dnsAnswering}\n${englishL10n.dnsStatusOwnInternet}');
    });

    test('it is left out when the router is not answering', () {
      final lead = status(answers: false, routing: routing).first as DnsVerdict;
      expect(lead.text, englishL10n.dnsNotAnswering);
    });
  });
}
