// test/unit/router_dns_test.dart - DNS STATUS and DNS PATHS, from real output (ID-194).
//
// The fixtures, in test/router_dns_fixtures.dart, are a stock router's real output, masked.
import 'package:cfg_pia_wg/router_dns.dart';
import 'package:flutter_test/flutter_test.dart';

import '../router_dns_fixtures.dart';

List<DnsBlock> kRoutingFixtureBlocks([String output = kRoutingFixture]) =>
    buildDnsRouting(parseDnsRouting(output, names: {'192.168.1.55': 'TABLET'}, merlin: false), readAt: '04:09:30');

List<DnsFlowLine> _flowAfter(List<DnsBlock> blocks, String group) {
  final i = blocks.indexWhere((b) => b is DnsGroup && b.title == group);
  // The first flow after the heading: a section may open with a sentence of its own before its lines.
  return blocks.skip(i + 1).whereType<DnsFlow>().first.lines;
}

void main() {
  group('the live check', () {
    test('every address the lookup returned, after Name:, and the time the router measured', () {
      final r = parseNslookup(kNslookupOkFixture);
      expect(r.ok, isTrue);
      expect(r.addresses, ['172.66.147.243', '104.20.23.154', '2606:4700:10::ac42:93f3', '2606:4700:10::6814:179a'],
          reason: 'not 127.0.0.1, the server it asked, which BusyBox prints first');
      expect(r.ms, 40);
    });

    test('a lookup that never finished is a failure with no time', () {
      final r = parseNslookup('Server:    127.0.1.1\nAddress 1: 127.0.1.1');
      expect(r.ok, isFalse);
      expect(r.finished, isFalse);
      expect(r.ms, isNull);
    });

    test('the command bounds both lookups, since BusyBox has no timeout', () {
      final c = dnsCheckCommand(withStubby: true);
      expect(c, contains('nslookup example.com 127.0.0.1'));
      expect(c, contains('nslookup example.com 127.0.1.1'));
      expect(c, contains('while [ \$W -lt 5 ]'));
      expect(c, isNot(contains('timeout ')));
      expect(dnsCheckCommand(withStubby: false), isNot(contains('127.0.1.1')));
    });
  });

  group('DNS STATUS', () {
    List<DnsBlock> build({String checks = '@@CHECK a\n$kNslookupOkFixture\n@@CHECK b\n$kNslookupOkFixture', String facts = kFactsFixture}) =>
        buildResolverStatus(facts: facts, checks: checks, files: kFilesFixture, checkedAt: '04:08:12');

    test('both resolvers answered: OK, running, every address, no advice', () {
      final check = build().whereType<DnsCheck>().first;
      expect(check.rows.map((r) => r.state), [DnsCheckState.ok, DnsCheckState.ok]);
      expect(check.rows.every((r) => r.running == true), isTrue);
      expect(check.rows.first.addresses, hasLength(4));
      expect(check.advice, isNull);
    });

    test('the files in lookup order, grouped, each with when it was written', () {
      final blocks = build();
      final files = blocks.whereType<DnsFile>().map((f) => f.name).toList();
      expect(files, [...kResolverFiles, 'Active DNS settings (nvram)']);
      expect(blocks.whereType<DnsFile>().first.written, '01:56');
      expect(blocks.whereType<DnsGroup>().map((g) => g.title), ["FILES BEHIND YOUR DEVICES' LOOKUPS", "FILES BEHIND THE ROUTER'S OWN LOOKUPS", 'SETTINGS']);
    });

    // ID-1115: a tester's DNS STATUS showed stubby's file as not present while stubby was answering.
    group("the forwarder's file", () {
      DnsFile forwarder(String files, {String facts = kFactsFixture}) =>
          buildResolverStatus(facts: facts, checks: '@@CHECK a\n$kNslookupOkFixture', files: files, checkedAt: 'x')
              .whereType<DnsFile>()
              .singleWhere((f) => f.name.contains('stubby'));
      // The stubby file elsewhere, and nothing read from it.
      final empty = kFilesFixture.replaceFirst(
          RegExp(r'@@FILE /etc/stubby/stubby\.yml[^\n]*\n[\s\S]*?(?=@@FILE)'), '@@FILE /tmp/x/stubby.yml \n');

      test('is shown where the running forwarder keeps it, with its own note', () {
        final f = forwarder(kFilesFixture.replaceFirst('@@FILE /etc/stubby/stubby.yml', '@@FILE /tmp/x/stubby.yml'));
        expect(f.name, '/tmp/x/stubby.yml');
        expect(f.role, startsWith("The router's encrypted forwarder (stubby)"));
        expect(f.content, isNot(contains('not present')));
      });

      test('with nothing to read, a running forwarder is said to have no local config file', () {
        expect(forwarder(empty).content, 'Forwarder active with no local config file');
      });

      test('with nothing to read and no forwarder running, it is not present', () {
        expect(forwarder(empty, facts: kFactsFixture.replaceFirst('@@stubby 4750', '@@stubby ')).content, '(not present)');
      });
    });

    test('dnsmasq.conf warns before it is shared, because it lists every reservation', () {
      final conf = build().whereType<DnsFile>().first;
      expect(conf.caution, "Lists every reserved device's MAC and address: review before sharing.");
    });

    test('both failing with stubby running: stubby cannot reach its servers', () {
      final check = build(checks: '@@CHECK a\n@@CHECK b').whereType<DnsCheck>().first;
      expect(check.rows.first.detail, 'no answer in 5 s');
      expect(check.advice, startsWith("The router's encrypted forwarder (stubby) is running but can't reach your DNS-over-TLS servers"));
    });

    test('stubby not running is named as the fault', () {
      final check = build(checks: '@@CHECK a\n@@CHECK b', facts: kFactsFixture.replaceFirst('@@stubby 4750', '@@stubby '))
          .whereType<DnsCheck>()
          .first;
      expect(check.rows.last.running, isFalse);
      expect(check.advice, startsWith("The router's encrypted forwarder (stubby) isn't running"));
    });

    test('dnsmasq answered from memory while stubby failed: says lookups will start to fail', () {
      final check = build(checks: '@@CHECK a\n$kNslookupOkFixture\n@@CHECK b').whereType<DnsCheck>().first;
      expect(check.advice, contains('answered from what it remembers'));
    });

    test('with DNS-over-TLS off, stubby is not checked and says why', () {
      final off = kFilesFixture.replaceFirst('server=127.0.1.1', 'server=1.1.1.2');
      final check =
          buildResolverStatus(facts: kFactsFixture, checks: '@@CHECK a\n$kNslookupOkFixture', files: off, checkedAt: 'x').whereType<DnsCheck>().first;
      expect(check.rows.last.state, DnsCheckState.notUsed);
      expect(check.rows.last.detail, 'DNS-over-TLS is off');
    });
  });

  // ID-581: on Merlin the redirects are VPN Director's, one chain per slot, one line per DNS server,
  // and one for the whole network when there is a default rule.
  group("Merlin's DNSVPN redirects", () {
    const chains = '-A DNSVPN6 -s 192.168.1.55/32 -j DNAT --to-destination 9.9.9.9\n'
        '-A DNSVPN6 -s 192.168.1.55/32 -j DNAT --to-destination 149.112.112.112\n'
        '-A DNSVPN10 -s 192.168.1.94/32 -j RETURN\n'
        '-A DNSVPN10 -s 192.168.1.0/24 -j DNAT --to-destination 9.9.9.9';

    test("a device's first redirect is the one it's shown with, and a network's is never read as a device's", () {
      expect(parseFusionRedirects(chains), {'192.168.1.55': '9.9.9.9'});
    });

    test("the whole network's redirect is read on its own", () {
      expect(parseNetworkRedirect(chains), ('192.168.1.0/24', '9.9.9.9'));
      expect(parseNetworkRedirect('-A DNSVPN6 -s 192.168.1.55/32 -j DNAT --to-destination 9.9.9.9'), isNull);
    });
  });

  // ID-581: a box's text that points to a section names it as the screen shows it, and the screen
  // colours it as it colours the heading.
  test('a section heading named in text is split out to be coloured, and nothing else is', () {
    expect(splitOnHeadings("Merlin routes them by its main table. $kDnsSlotsHeading says which slot that is."), [
      ('Merlin routes them by its main table. ', false),
      (kDnsSlotsHeading, true),
      (' says which slot that is.', false),
    ]);
    expect(splitOnHeadings('no heading here'), [('no heading here', false)]);
  });

  group('DNS PATHS', () {
    test('the one-line answer, on this router', () {
      expect((kRoutingFixtureBlocks().first as DnsVerdict).text, "Only assigned devices' lookups go through a tunnel.");
    });

    test('devices assigned to a tunnel, by tunnel, by region and by name, plain inside the tunnel', () {
      final pinned = _flowAfter(kRoutingFixtureBlocks(), "YOUR DEVICES' LOOKUPS").first;
      expect(pinned.head, 'Devices assigned to wgc1:pia-aus_perth');
      expect(pinned.rest, " → the router's DNS (dnsmasq) → dns.quad9.net (9.9.9.9)");
      expect(pinned.note, 'Devices: TABLET');
      expect(pinned.encryption!.label, 'plain, inside the tunnel');
    });

    test('everything else goes through stubby to the DoT servers, encrypted, to the Internet', () {
      final rest = _flowAfter(kRoutingFixtureBlocks(), "YOUR DEVICES' LOOKUPS").last;
      expect(rest.rest, " → the router's DNS (dnsmasq) → security.cloudflare-dns.com (1.1.1.2, 1.0.0.2)");
      expect(rest.where.label, 'Internet');
      expect(rest.encryption!.label, 'encrypted (DoT)');
    });

    test("the router's own lookups are plain DNS, and stubby only if both fail", () {
      final own = _flowAfter(kRoutingFixtureBlocks(), "THE ROUTER'S OWN LOOKUPS");
      expect(own.map((l) => l.head), ['security.cloudflare-dns.com (1.1.1.2)', 'security.cloudflare-dns.com (1.0.0.2)', "The router's encrypted forwarder"]);
      expect(own.first.encryption!.label, 'plain, over the internet');
      expect(own.last.note, 'to security.cloudflare-dns.com (1.1.1.2, 1.0.0.2), only if both of the above fail');
      expect(own.last.encryption!.label, 'encrypted (DoT)');
    });

    test('each watchdog, by region, with its encrypted DNS; an empty slot says so', () {
      final wd = _flowAfter(kRoutingFixtureBlocks(), "THE WATCHDOGS' LOOKUPS");
      expect(wd[0].head, 'wgc1:pia-aus_perth');
      expect(wd[0].note, 'freedns.controld.com (76.76.2.1)');
      expect(wd[0].encryption!.label, 'encrypted (DoH)');
      expect(wd[3].where.label, 'not configured', reason: 'wgc4');
    });

    test('shared slot DNS: facts only, naming the rules and the slot that carries them', () {
      final shared = _flowAfter(kRoutingFixtureBlocks(), "THE TUNNELS' DNS SERVERS").single;
      expect(shared.head, 'dns.quad9.net (9.9.9.9, 149.112.112.112)');
      expect(shared.where.label, 'shared by 4');
      expect(shared.note.toLowerCase(), isNot(contains('harmless')));
      // ID-610: the router's own DNS is elsewhere here, so no sentence says its lookups use a tunnel for
      // these. It read that way whenever a route existed, and Andrew took it for DNS going to New Zealand.
      expect(shared.note, contains("The router's own lookups don't use these servers: they go to security.cloudflare-dns.com (1.1.1.2"));
      expect(shared.note, isNot(contains('test lookup')), reason: 'the watchdogs section says where their lookups go (ID-786)');
      expect(shared.note, isNot(contains('Rules 1016')));
    });

    test("when the router's own DNS is one of them, the rules and the slot are named", () {
      final shared = kRoutingFixture.replaceAll('<1.1.1.2>853', '<9.9.9.9>853');
      final line = _flowAfter(kRoutingFixtureBlocks(shared), "THE TUNNELS' DNS SERVERS").single;
      expect(line.note, contains('Rules 1016 and 1017'));
      expect(line.note, contains('through wgc5:pia-aus_melbourne'));
      expect(line.note, isNot(contains("don't use these servers")));
    });

    test("a router DNS server a slot also uses goes through that slot's tunnel, and the answer says so", () {
      final shared = kRoutingFixture.replaceFirst('nameserver 1.1.1.2', 'nameserver 9.9.9.9');
      final blocks = kRoutingFixtureBlocks(shared);
      final own = _flowAfter(blocks, "THE ROUTER'S OWN LOOKUPS").first;
      expect(own.where.label, 'wgc5:pia-aus_melbourne');
      expect(own.encryption!.label, 'plain, inside the tunnel');
      expect((blocks.first as DnsVerdict).text, contains("Some of the router's own lookups use a tunnel, and some use your internet connection."));
    });

    test('nothing pinned: the redirect chain is empty, and the evidence says so', () {
      final unpinned = kRoutingFixture.replaceFirst(RegExp(r'-A VPN_FUSION .*\n'), '');
      final blocks = kRoutingFixtureBlocks(unpinned);
      expect((blocks.first as DnsVerdict).text, 'No lookups go through a tunnel.');
      final fusion = blocks.whereType<DnsFile>().firstWhere((f) => f.name.startsWith('DNS redirects'));
      expect(fusion.content, startsWith('(none'));
    });

    // ID-786: the sections in the order users care about, with a sentence under the two that need one.
    test('the sections run: the key, devices, the tunnels\' DNS servers, the watchdogs, the router\'s own, then the evidence', () {
      final blocks = kRoutingFixtureBlocks();
      expect(blocks.whereType<DnsGroup>().map((g) => g.title),
          [kDnsKeyHeading, kDnsDevicesHeading, kDnsSlotsHeading, kDnsWatchdogsHeading, kDnsRouterHeading, kDnsEvidenceHeading]);
      expect(blocks.whereType<DnsVerdict>().skip(1).map((v) => v.text), contains(kDnsWatchdogsNote));
      expect(blocks.whereType<DnsVerdict>().skip(1).map((v) => v.text), contains(kDnsRouterOwnNote));
      expect(kDnsSlotsHeading, "THE TUNNELS' DNS SERVERS");
    });

    // ID-786: a device assigned to the plain internet was on the screen nowhere. It still asks the router, so it has a line of its own, named.
    group('devices assigned to the plain internet', () {
      String withInternet(String devices) => kRoutingFixture.replaceFirst('<1>192.168.1.55>>9>', '<1>192.168.1.55>>9>$devices');
      List<DnsFlowLine> lines(String output, Map<String, String> names) =>
          _flowAfter(buildDnsRouting(parseDnsRouting(output, names: names, merlin: false), readAt: '04:09:30'), kDnsDevicesHeading);

      test('are named on their own line, with the road the other devices take', () {
        final l = lines(withInternet('<1>192.168.1.9>>0>'), {'192.168.1.9': 'invented-dev', '192.168.1.55': 'TABLET'});
        expect(l.map((x) => x.head), ['Devices assigned to wgc1:pia-aus_perth', 'Devices assigned to your internet connection', 'All other devices']);
        expect(l[1].note, 'Devices: invented-dev\nTheir other traffic leaves by your internet connection.');
        expect(l[1].rest, l[2].rest, reason: 'they ask the router, as everyone does');
        expect(l[1].where.label, l[2].where.label);
        expect(l[1].encryption!.label, l[2].encryption!.label);
      });

      test('are listed by name, in order, and by address when the router has no name for one', () {
        final l = lines(withInternet('<1>192.168.1.9>>0><1>192.168.1.8>>0>'), {'192.168.1.9': 'invented-dev'});
        expect(l[1].note, startsWith('Devices: 192.168.1.8, invented-dev\n'));
      });

      test('are not a line when none is assigned there, or when the device only follows the default', () {
        expect(lines(kRoutingFixture, const {}).map((x) => x.head), ['Devices assigned to wgc1:pia-aus_perth', 'All other devices']);
        expect(lines(withInternet('<0>192.168.1.9>>0>'), const {}).map((x) => x.head), ['Devices assigned to wgc1:pia-aus_perth', 'All other devices']);
      });
    });

    // ID-786: the first sentence says which lookups go through a tunnel and which use the internet connection.
    group('the first sentence', () {
      String sentence(String routes) =>
          (buildDnsRouting(parseDnsRouting(kRoutingFixture.replaceFirst('@@ROUTES\n', '@@ROUTES\n$routes\n'), names: const {}, merlin: false),
                  readAt: '04:09:30')
              .first as DnsVerdict)
              .text;
      const resolvers = '1.1.1.2 1.1.1.2 dev wgc1 src 10.0.0.1\n1.0.0.2 1.0.0.2 dev wgc1 src 10.0.0.1';

      test('names the devices and the router\'s own as through a tunnel, and the watchdogs as some of each', () {
        expect(sentence('$resolvers\n76.76.2.1 76.76.2.1 via 192.0.2.1 dev eth0 src 192.0.2.9'),
            "Your devices' and the router's own lookups go through a tunnel. Some watchdogs' lookups use a tunnel, and some use your internet connection.");
      });

      test('says all of them when every lookup goes through a tunnel', () {
        expect(sentence('$resolvers\n76.76.2.1 76.76.2.1 dev wgc1 src 10.0.0.1'), 'All lookups go through a tunnel.');
      });

      test('says only the assigned devices\' when nothing else does, and none when nothing does', () {
        expect(sentence(''), "Only assigned devices' lookups go through a tunnel.");
        final unassigned = kRoutingFixture.replaceFirst(RegExp(r'-A VPN_FUSION .*\n'), '');
        expect((kRoutingFixtureBlocks(unassigned).first as DnsVerdict).text, 'No lookups go through a tunnel.');
      });
    });

    test('COPY carries the answer, the tags and the evidence as text', () {
      final text = dnsReportText('DNS PATHS', kRoutingFixtureBlocks());
      expect(text, contains("Only assigned devices' lookups go through a tunnel."));
      expect(text, contains("Devices assigned to wgc1:pia-aus_perth → the router's DNS (dnsmasq) → dns.quad9.net (9.9.9.9) [wgc1:pia-aus_perth, plain, inside the tunnel] - Devices: TABLET"));
      expect(text, contains('1016:   from all to 9.9.9.9 iif lo lookup 5  # wgc5:pia-aus_melbourne'));
    });
  });
}
