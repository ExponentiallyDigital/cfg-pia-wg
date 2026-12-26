// test/unit/dns_options_test.dart - DNS SETTINGS (ID-594): the presets, the settings read, the edit and the commands.
//
// The read is the router's own output of 2026-11-29 (Merlin 388.13, DNS Director on, IPv6 off, the carrier chosen by the
// firmware). The commands were run on that router: a setting changed, applied, a lookup tested, and put back.

import 'dart:io';

import 'package:cfg_pia_wg/dns_options.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

const _read = '''@@UNIT 0
dns_fwd_local=0
dns_norebind=1
dns_priv_override=0
dnsfilter_custom1=8.8.8.8
dnsfilter_enable_x=1
dnsfilter_mode=11
dnspriv_enable=1
dnspriv_profile=1
dnspriv_rulelist=<1.1.1.2>853>security.cloudflare-dns.com><1.0.0.2>853>security.cloudflare-dns.com>
dnssec_check_unsigned_x=1
dnssec_enable=1
ipv6_dns1=
ipv6_dns2=
ipv6_dns3=
ipv6_dnsenable=1
ipv6_service=disabled
wan0_dns1_x=1.1.1.2
wan0_dns2_x=1.0.0.2
wan0_dnsenable_x=0
wan1_dns1_x=1.1.1.2
wan1_dnsenable_x=0
wgc1_desc=pia-nz
wgc1_dns=9.9.9.9, 149.112.112.112
wgc1_enable=1
wgc5_desc=pia-aus_melbourne
wgc5_dns=1.1.1.1, 1.0.0.1
wgc5_enable=1
@@RULES 0
@@ROUTE 1.1.1.2 1.1.1.2 via 198.51.100.1 dev eth0 src 198.51.100.36
@@CARRIER
''';

void main() {
  group('the presets', () {
    test('each has addresses and a hostname that its certificate carries, and a label of its own', () {
      final labels = <String>{};
      for (final p in kDnsPresets) {
        expect(labels.add(p.label), isTrue, reason: 'two presets are called ${p.label}');
        expect(p.servers, isNotEmpty, reason: p.label);
        for (final s in p.servers) {
          expect(isIpAddress(s), isTrue, reason: '${p.label}: $s');
        }
        expect(RegExp(r'^[a-z0-9.-]+$').hasMatch(p.hostname), isTrue, reason: p.label);
        expect(p.acceptedHostnames, contains(p.hostname), reason: p.label);
        expect(p.blurb, isNotEmpty, reason: p.label);
      }
      expect(kDnsPresets.length, greaterThan(15));
    });

    test('every offer has a group, and the cloud providers\' own malware, family and unfiltered resolvers are there', () {
      for (final o in DnsOffer.values) {
        expect(kDnsPresets.where((p) => p.offer == o), isNotEmpty, reason: o.title);
      }
      for (final label in ['Cloudflare - Malware blocking', 'Cloudflare - Family', 'Cloudflare - No filtering', 'Quad9 - Malware blocking']) {
        expect(kDnsPresets.map((p) => p.label), contains(label));
      }
    });

    // ROUTER-DNS.md has the same addresses and hostnames in its table; one is not changed without the other.
    test('every resolver in ROUTER-DNS.md\'s table is a preset with the same addresses and hostname', () {
      final rows = File('ROUTER-DNS.md')
          .readAsLinesSync()
          .where((l) => l.startsWith('| ') && RegExp(r'`\d+\.\d+\.\d+\.\d+`').hasMatch(l) && l.contains('`https://'))
          .toList();
      expect(rows, isNotEmpty);
      for (final row in rows) {
        final cells = row.split('|').map((c) => c.trim()).toList();
        final servers = RegExp(r'`(\d+\.\d+\.\d+\.\d+)`').allMatches(cells[3]).map((m) => m.group(1)!).toList();
        final host = RegExp(r'`([^`]+)`').firstMatch(cells[4])!.group(1)!;
        final preset = presetForServers(servers, hostname: host);
        expect(preset, isNotNull, reason: 'no preset has $servers');
        expect(preset!.hostname, host, reason: cells[1]);
      }
    });

    test('a preset is found by its servers in order, and the names their certificate carries by any one of them', () {
      expect(presetForServers(['1.1.1.2', '1.0.0.2'])!.label, 'Cloudflare - Malware blocking');
      expect(presetForServers(['1.0.0.2', '1.1.1.2']), isNull);
      expect(acceptedHostnamesFor(['9.9.9.9']), containsAll(['dns.quad9.net', 'dns10.quad9.net', 'dns11.quad9.net']));
      expect(acceptedHostnamesFor(['1.1.1.2']), {'security.cloudflare-dns.com'}, reason: 'not one.one.one.one: measured 2026-11-29');
      expect(acceptedHostnamesFor(['203.0.113.7']), isEmpty);
      // ControlD: one pair of addresses, and the hostname picks the filter.
      expect(presetForServers(['76.76.2.11', '76.76.10.11'], hostname: 'p2.freedns.controld.com')!.label, 'ControlD - Block malware and ads');
      expect(presetForServers(['76.76.2.11', '76.76.10.11'], hostname: 'family.freedns.controld.com')!.label, 'ControlD - Family');
      expect(acceptedHostnamesFor(['76.76.2.11']), hasLength(5));
    });
  });

  group('the DNS-over-TLS list', () {
    test('is read and written as the router stores it', () {
      const raw = '<1.1.1.2>853>security.cloudflare-dns.com><1.0.0.2>853>security.cloudflare-dns.com>';
      final list = parseDotList(raw);
      expect(list.map((d) => d.address), ['1.1.1.2', '1.0.0.2']);
      expect(list.first.hostname, 'security.cloudflare-dns.com');
      expect(formatDotList(list), raw);
      expect(parseDotList(''), isEmpty);
    });

    test('keeps a fingerprint', () {
      final list = parseDotList('<9.9.9.9>853>dns.quad9.net>abc123=');
      expect(list.single.spki, 'abc123=');
      expect(formatDotList(list), '<9.9.9.9>853>dns.quad9.net>abc123=');
    });
  });

  group('the router\'s settings', () {
    final s = parseDnsSettings(_read);

    test('are read from the keys the router has', () {
      expect(s.unit, 0);
      expect(s.dotOn, isTrue);
      expect(s.strict, isTrue);
      expect(s.rebind, isTrue);
      expect(s.forwardLocal, isFalse);
      expect(s.dnssec && s.dnssecUnsigned, isTrue);
      expect(s.autoDoh, '0');
      expect(s.ipv6On, isFalse);
      expect(s.has('dns_fwd_local'), isTrue);
      expect(s.has('no_such_key'), isFalse);
      expect(s.resolverId, 'Cloudflare - Malware blocking');
      expect(s.ownAddresses, ['1.1.1.2', '1.0.0.2']);
    });

    test('say where the router\'s own lookups leave, by the route', () {
      expect(s.carrier.known, isTrue);
      expect(s.carrier.slot, isNull, reason: 'dev eth0 is the internet connection');
      final viaTunnel = parseDnsSettings('$_read\n@@ROUTE 1.1.1.2 1.1.1.2 dev wgc5 src 10.116.1.223\n');
      expect(viaTunnel.carrier.slot, 5);
      expect(parseDnsSettings('@@UNIT 0\n@@ROUTE 1.1.1.2 \n').carrier.known, isFalse);
    });

    test('name the tunnels, DNS Director and the backup', () {
      expect(s.slotDesc(5), 'pia-aus_melbourne');
      expect(s.slotDns(1), ['9.9.9.9', '149.112.112.112']);
      expect(s.dnsDirectorOn, isTrue);
      expect(s.dnsDirectorMode, 'Custom 1 (8.8.8.8)');
      expect(s.backup, isEmpty);
      final withBackup = parseDnsSettings('$_read@@BACKUP # 2026-11-29 12:00\n@@CARRIER wgc5\n');
      expect(withBackup.backup, '# 2026-11-29 12:00');
      expect(backupTime(withBackup.backup), '2026-11-29 12:00');
      expect(withBackup.carrierChoice, 'wgc5');
    });

    test('use the second internet connection\'s settings when it is the one in use', () {
      final u1 = parseDnsSettings(_read.replaceFirst('@@UNIT 0', '@@UNIT 1'));
      expect(u1.unit, 1);
      expect(u1.dns1, '1.1.1.2');
    });

    test('ISP DNS is read from wanN_dnsenable_x', () {
      final isp = parseDnsSettings(_read.replaceFirst('wan0_dnsenable_x=0', 'wan0_dnsenable_x=1'));
      expect(isp.ispDns, isTrue);
      expect(isp.resolverId, kDnsIsp);
    });

    test('a list the app did not make is Custom', () {
      final custom = parseDnsSettings(_read.replaceFirst('<1.0.0.2>853>security.cloudflare-dns.com>', '<192.0.2.9>853>example.test>'));
      expect(custom.resolverId, kDnsCustom);
    });
  });

  // The card that said where the router's own lookups go is gone (ID-786): DNS PATHS says it, and says who can see the names.
  group("what carries the router's lookups", () {
    final s = parseDnsSettings(_read);

    test('the tunnels that also list the router\'s addresses are the ones to warn about', () {
      expect(slotsSharing(s, ['9.9.9.9']), [1]);
      expect(slotsSharing(s, ['1.1.1.2']), isEmpty);
      expect(firmwareChoiceText(stock: false), contains('first tunnel to start'));
      expect(firmwareChoiceText(stock: true), contains('highest-numbered'));
    });
  });

  group('the edit', () {
    final s = parseDnsSettings(_read);

    test('with nothing changed writes nothing', () {
      final e = DnsEdit.from(s);
      expect(e.changesFrom(s), isEmpty);
      expect(e.carrierChanged(s), isFalse);
      expect(e.problem, isNull);
    });

    test('a preset sets the addresses, the hostname and the list, and only what differs is written', () {
      final e = DnsEdit.from(s)..choose('Quad9 - Malware blocking');
      expect(e.changesFrom(s), {
        'wan0_dns1_x': '9.9.9.9',
        'wan0_dns2_x': '149.112.112.112',
        'dnspriv_rulelist': '<9.9.9.9>853>dns.quad9.net><149.112.112.112>853>dns.quad9.net>',
      });
    });

    test('the ISP\'s DNS turns the servers over to the ISP and encryption off', () {
      final e = DnsEdit.from(s)..choose(kDnsIsp);
      expect(e.changesFrom(s), {'wan0_dnsenable_x': '1', 'dnspriv_enable': '0'});
    });

    test('a switch changes its own key and no other', () {
      expect((DnsEdit.from(s)..rebind = false).changesFrom(s), {'dns_norebind': '0'});
      expect((DnsEdit.from(s)..strict = false).changesFrom(s), {'dnspriv_profile': '0'});
      expect((DnsEdit.from(s)..autoDoh = '2').changesFrom(s), {'dns_priv_override': '2'});
    });

    test('a key the router does not have is never written', () {
      final bare = parseDnsSettings('@@UNIT 0\ndnspriv_enable=1\ndnspriv_rulelist=<1.1.1.2>853>security.cloudflare-dns.com>\nwan0_dnsenable_x=0\nwan0_dns1_x=1.1.1.2\n');
      final e = DnsEdit.from(bare)
        ..rebind = false
        ..dnssec = false;
      expect(e.changesFrom(bare), isEmpty, reason: 'dns_norebind and dnssec_enable are not on this router');
    });

    test('a list of the router\'s own that the app did not make is kept as it is', () {
      final custom = parseDnsSettings(_read.replaceFirst('<1.0.0.2>853>security.cloudflare-dns.com>', '<192.0.2.9>853>example.test>').replaceFirst('<1.1.1.2>853>security.cloudflare-dns.com>', '<192.0.2.8>853>example.test><192.0.2.7>853>example.test>'));
      final e = DnsEdit.from(custom);
      expect(e.keepList, isNotNull);
      expect(e.changesFrom(custom), isEmpty);
      expect(e.problem, isNull);
    });

    test('what is wrong is said: an address, the hostname, the port, the fingerprint', () {
      final e = DnsEdit.from(s)..choose(kDnsOther);
      e.primary = '';
      e.secondary = '';
      expect(e.problem, 'Enter at least one resolver address.');
      e.primary = '999.1.1.1';
      expect(e.problem, '"999.1.1.1" is not an IP address.');
      e.primary = '192.0.2.1';
      e.hostname = '';
      expect(e.problem, contains('TLS hostname'));
      e.hostname = 'dns.example.test';
      e.port = '99999';
      expect(e.problem, 'The port is a number from 1 to 65535.');
      e.port = '853';
      e.spki = 'bad value!';
      expect(e.problem, contains('fingerprint'));
      e.spki = '';
      expect(e.problem, isNull);
      expect(isIpAddress('2606:4700:4700::1112'), isTrue);
      expect(isIpAddress('1.1.1'), isFalse);
    });

    test('a hostname the certificate is not known to carry is a warning, not a refusal', () {
      final e = DnsEdit.from(s)..hostname = 'dns.quad9.net';
      expect(e.hostnameWarning, contains('is not a name the certificate of 1.1.1.2 carries'));
      expect(e.problem, isNull);
      e.hostname = 'security.cloudflare-dns.com';
      expect(e.hostnameWarning, isNull);
      final other = DnsEdit.from(s)
        ..choose(kDnsOther)
        ..primary = '203.0.113.7'
        ..secondary = ''
        ..hostname = 'whatever.example';
      expect(other.hostnameWarning, isNull, reason: 'no preset knows these addresses');
    });

    // ID-754: the keys are the ones the router's IPv6 page writes, which are not the `_x` ones.
    test('IPv6 DNS: from the provider by default, three typed addresses otherwise, written with the router\'s own keys', () {
      final v6 = parseDnsSettings(_read.replaceFirst('ipv6_service=disabled', 'ipv6_service=native'));
      expect(v6.ipv6On, isTrue);
      expect(v6.ipv6DnsAuto, isTrue);
      final e = DnsEdit.from(v6);
      expect(e.changesFrom(v6), isEmpty);
      e
        ..ipv6Auto = false
        ..ipv6Dns1 = '2606:4700:4700::1112'
        ..ipv6Dns2 = '2606:4700:4700::1002';
      expect(e.problem, isNull);
      expect(e.changesFrom(v6), {
        'ipv6_dnsenable': '0',
        'ipv6_dns1': '2606:4700:4700::1112',
        'ipv6_dns2': '2606:4700:4700::1002',
      });
      expect(servicesFor(e.changesFrom(v6).keys, 0), isEmpty, reason: 'the router applies them at its next network restart, which the app does not do');
      e.ipv6Dns3 = '1.1.1.1';
      expect(e.problem, '"1.1.1.1" is not an IPv6 address.');
      e.ipv6Auto = true;
      expect(e.problem, isNull, reason: 'typed addresses are not used when the provider gives them');
    });

    test('IPv6 addresses as typed', () {
      for (final good in ['2606:4700:4700::1112', '::1', 'fe80::1', '2001:db8:0:0:0:0:0:1']) {
        expect(isIpv6Address(good), isTrue, reason: good);
      }
      for (final bad in ['1.1.1.1', '2606:::1', 'zz::1', '1:2:3:4:5:6:7:8:9', '1::2::3', 'abc']) {
        expect(isIpv6Address(bad), isFalse, reason: bad);
      }
    });

    test('a carrier change is not an nvram change', () {
      final e = DnsEdit.from(s)..carrier = 'wgc5';
      expect(e.carrierChanged(s), isTrue);
      expect(e.changesFrom(s), isEmpty);
    });

    test('choosing your ISP\'s DNS releases a chosen carrier, and choosing a resolver again takes the choice back (ID-768)', () {
      final withCarrier = parseDnsSettings(_read.replaceFirst('@@CARRIER', '@@CARRIER wgc5'));
      final e = DnsEdit.from(withCarrier);
      expect(e.effectiveCarrier, 'wgc5');
      expect(e.carrierChanged(withCarrier), isFalse);
      e.choose(kDnsIsp);
      expect(e.effectiveCarrier, '', reason: 'the ISP\'s resolver does not answer from a tunnel');
      expect(e.carrierChanged(withCarrier), isTrue);
      e.choose(kDnsPresets.first.label);
      expect(e.effectiveCarrier, 'wgc5');
      expect(e.carrierChanged(withCarrier), isFalse);
    });

    test('your ISP\'s DNS changes nothing about the carrier when none is chosen (ID-768)', () {
      final e = DnsEdit.from(s)..choose(kDnsIsp);
      expect(e.effectiveCarrier, '');
      expect(e.carrierChanged(s), isFalse);
    });
  });

  group('the commands', () {
    test('the read names every key, so no password or key can be among them', () {
      expect(kDnsOptionsReadCommand, contains("grep -E '^(wan[01]_dns(enable_x|1_x|2_x)|dnspriv_"));
      expect(kDnsOptionsReadCommand, isNot(contains('nvram show 2>/dev/null |\n')));
      expect(kDnsOptionsReadCommand, contains('wan1_primary'));
      expect(kDnsOptionsReadCommand, contains('@@CARRIER'));
    });

    test('services are the ones the router\'s own DNS page restarts, never the WAN', () {
      expect(servicesFor(['wan0_dns1_x'], 0), ['restart_wan_dns 0']);
      // Switching DNS-over-TLS also restarts dnsmasq, as the page does (measured 2026-11-29: the ISP's DNS chosen and put back).
      expect(servicesFor(['wan1_dnsenable_x', 'dnspriv_enable'], 1), ['restart_wan_dns 1', 'restart_stubby', 'restart_dnsmasq']);
      expect(servicesFor(['dns_norebind', 'dnssec_enable'], 0), ['restart_dnsmasq']);
      expect(servicesFor(['dnspriv_profile'], 0), ['restart_stubby']);
      // ID-773: DNS-over-TLS on its own also needs the WAN's DNS applied, before stubby and dnsmasq, or dnsmasq keeps forwarding to a
      // stubby that has stopped and the router's lookups fail.
      expect(servicesFor(['dnspriv_enable'], 0), ['restart_wan_dns 0', 'restart_stubby', 'restart_dnsmasq']);
      expect(servicesFor(['dns_priv_override', 'dnspriv_enable'], 1), ['restart_wan_dns 1', 'restart_stubby', 'restart_dnsmasq']);
      expect(servicesFor(['wan0_dns1_x', 'dnspriv_rulelist', 'dns_fwd_local'], 0).join(' '), isNot(contains('restart_wan_if')));
    });

    test('the save backs up first, sets, commits, applies, runs the guard, logs, and tests a lookup', () {
      final c = dnsApplyCommand({'dns_norebind': '0', 'dnspriv_profile': '0'}, 0, time: '2026-11-29 12:00');
      final order = [
        'echo "dns_norebind=\$(nvram get dns_norebind)"',
        "nvram set dns_norebind='0'",
        'nvram commit',
        'merlin-guard.sh',
        'service "restart_stubby"',
        '@@LOOKUP ok',
      ].map(c.indexOf).toList();
      expect(order.every((i) => i >= 0), isTrue, reason: c);
      expect([...order]..sort(), orderedEquals(order), reason: 'in this order');
      expect(c, contains('logger -t cfg-pia-wg "DNS SETTINGS: saving dns_norebind dnspriv_profile'));
      expect(c, contains('killall -HUP dnsmasq'), reason: 'an answer from the cache would pass for one from the new setting');
      expect(c, contains('$kDnsBackupFile.new && mv'), reason: 'a backup that is half written is never the backup');
    });

    test('a new carrier is written, stubby is restarted for it, and the old one is in the backup', () {
      final c = dnsApplyCommand({}, 0, time: 't', carrier: 'wgc5');
      expect(c, contains('echo wgc5 > $kDnsCarrierFile'));
      expect(c, contains('echo "@carrier=\$(head -1 $kDnsCarrierFile 2>/dev/null)"'));
      expect(c, contains('service "restart_stubby"'));
      expect(dnsApplyCommand({}, 0, time: 't', carrier: ''), contains('rm -f $kDnsCarrierFile'));
      expect(dnsApplyCommand({'dns_norebind': '0'}, 0, time: 't'), isNot(contains('@carrier')));
    });

    // ID-753. Stock's own programs ask the DNS Server setting and do not use stubby, and the stock guard (guard.sh) keeps the rules.
    test('on stock a carrier is written and the stock guard run, and stubby is not restarted for it', () {
      final c = dnsApplyCommand({}, 0, time: 't', carrier: 'wgc5', stock: true);
      expect(c, contains('echo wgc5 > $kDnsCarrierFile'));
      expect(c, contains('\ncarrier_before 0\n'));
      expect(c, contains('\ncarrier_after 0\n'));
      expect(c, isNot(contains('restart_stubby')));
      expect(dnsApplyCommand({'dns_norebind': '0'}, 0, time: 't', stock: true), isNot(contains('/jffs/cfg-pia-wg/guard.sh')),
          reason: 'neither the carrier nor the server moved');
      expect(dnsApplyCommand({}, 0, time: 't', carrier: 'wgc5'), isNot(contains('/jffs/cfg-pia-wg/guard.sh')), reason: 'Merlin runs its own');
      expect(dnsRestoreCommand(0), contains('\ncarrier_after 0\n'), reason: 'putting the carrier back runs the guard');
    });

    // ID-918: until build 617 a save of the server alone ran no guard, and one with a carrier ran it before the server had changed.
    test('on stock a save of the server holds it before the service and runs the guard after, with a carrier chosen or not', () {
      for (final carrier in [null, 'wgc5']) {
        final c = dnsApplyCommand({'wan0_dns1_x': '8.8.4.4'}, 0, time: 't', carrier: carrier, stock: true);
        final order = ['\ncarrier_before 0\n', 'service "restart_wan_dns 0"', '\ncarrier_after 0\n', 'killall -HUP dnsmasq'].map(c.indexOf).toList();
        expect(order.every((i) => i >= 0), isTrue, reason: c);
        expect([...order]..sort(), orderedEquals(order), reason: 'in this order');
      }
      expect(dnsApplyCommand({'wan0_dns1_x': '8.8.4.4'}, 0, time: 't'), isNot(contains('carrier_after')), reason: 'Merlin runs its own');
    });

    test('check-claims.sh proves the same text the app sends', () {
      final script = File('scripts/check-claims.sh').readAsStringSync().replaceAll('\r', '');
      expect(script, contains(kStockCarrierSaveFunctions));
      expect(script, contains(kDnsRestoreShell.replaceAll('@UNIT@', r'$WU')), reason: 'DNS-undo puts the settings back as the app does (ID-936)');
    });

    test('what was read back of the carrier is read', () {
      expect(carrierReadBack('@@CARRIER wgc5 2 1\n@@LOOKUP ok'), (tunnel: 'wgc5', servers: 2, missing: 1));
      expect(carrierReadBack('@@LOOKUP ok'), isNull);
    });

    test('on stock the router\'s own lookups use the DNS Server setting however DNS-over-TLS is set, and the route probed is its first address', () {
      final stockSettings = parseDnsSettings(_read.replaceFirst('wan0_dns1_x=1.1.1.2', 'wan0_dns1_x=9.9.9.9'), stock: true);
      expect(stockSettings.ownAddresses.first, '9.9.9.9', reason: 'the DNS Server setting, not the DoT list');
      final merlinSettings = parseDnsSettings(_read.replaceFirst('wan0_dns1_x=1.1.1.2', 'wan0_dns1_x=9.9.9.9'));
      expect(merlinSettings.ownAddresses.first, '1.1.1.2', reason: 'on Merlin DNS-over-TLS on means the DoT list');
      expect(dnsOptionsReadCommand(stock: true), startsWith('STOCK=1\n'));
      expect(dnsOptionsReadCommand(stock: true), contains(r'[ "$STOCK" != 1 ] && [ "$(nvram get dnspriv_enable)" = 1 ]'));
      expect(dnsOptionsReadCommand(stock: false), kDnsOptionsReadCommand);
    });

    test('a value or key that the shell could not take safely is refused', () {
      expect(() => dnsApplyCommand({'dns_norebind': "0'; reboot; '"}, 0, time: 't'), throwsArgumentError);
      expect(() => dnsApplyCommand({'dns_norebind;reboot': '0'}, 0, time: 't'), throwsArgumentError);
      expect(() => dnsApplyCommand({}, 0, time: 't', carrier: 'wgc9'), throwsArgumentError);
      expect(isSafeNvramValue('<1.1.1.2>853>security.cloudflare-dns.com>'), isTrue);
      expect(isSafeNvramValue(r'$(reboot)'), isFalse);
    });

    test('the restore puts back every key of the backup, the carrier included, applies it, and tests a lookup', () {
      final c = dnsRestoreCommand(0);
      expect(c, contains(kDnsBackupFile));
      expect(c, contains('@@NOBACKUP'));
      expect(c, contains('nvram commit'));
      expect(c, contains('service restart_stubby'));
      expect(c, contains('*wan[01]_dns*|*dnspriv_enable*) service "restart_wan_dns 0"'), reason: 'putting DNS-over-TLS back needs it too (ID-773)');
      expect(c, contains('@carrier='));
      expect(c, contains('rm -f "\$F"'), reason: 'once it is put back it is not offered again');
      expect(c, contains('@@LOOKUP ok'));
    });

    test('the replies are read', () {
      expect(lookupWorked('Done.\n@@LOOKUP ok'), isTrue);
      expect(lookupWorked('@@LOOKUP failed'), isFalse);
      expect(noBackup('@@NOBACKUP'), isTrue);
    });
  });

  // Run for real, with a fake nvram, so the shell text is known to be valid and to do what it says.
  group('the commands, in a shell', () {
    final shell = findShell();
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('dnsopt'));
    tearDown(() => dir.deleteSync(recursive: true));

    // `nvram`, `service`, `logger`, `killall`, `sleep` and `nslookup` as shell functions over files, and the router's
    // /jffs/cfg-pia-wg under the temp directory.
    // [wanDnsAfter] is how many one-second waits pass before the router uses a new DNS server: service only queues the work.
    Future<String> run(String command, {bool lookupOk = true, int wanDnsAfter = 0}) async {
      final fakes = '''
nvram() { D="\$STATE/nv"; mkdir -p "\$D"
  case "\$1" in
    get) cat "\$D/\$2" 2>/dev/null; echo ;;
    set) K="\${2%%=*}"; printf '%s' "\${2#*=}" > "\$D/\$K" ;;
    commit) echo commit >> "\$STATE/log" ;;
  esac
}
service() { echo "service \$*" >> "\$STATE/log"; case "\$1" in restart_wan_dns*) echo $wanDnsAfter > "\$STATE/pending"; wan_dns_moves;; esac; }
wan_dns_moves() { [ -f "\$STATE/pending" ] || return 0; P="\$(cat "\$STATE/pending")"
  if [ "\$P" -gt 0 ]; then echo \$((P - 1)) > "\$STATE/pending"; return 0; fi
  rm -f "\$STATE/pending"; nvram set wan0_dns="\$(nvram get wan0_dns1_x) \$(nvram get wan0_dns2_x)"; }
ip() { case "\$2" in
    show) cat "\$STATE/rules" 2>/dev/null ;;
    add) echo "\$8:	from all to \$4 iif lo \$9 \${10} \${11}" >> "\$STATE/rules"; echo "rule \$8 \$4" >> "\$STATE/log" ;;
  esac; }
logger() { echo "logger \$*" >> "\$STATE/log"; }
killall() { return 0; }
sleep() { wan_dns_moves; }
nslookup() { ${lookupOk ? "echo 'Name:      x'" : 'return 1'}; }
''';
      Directory('${dir.path}/jffs').createSync(recursive: true);
      final script = fakes + command.replaceAll('/jffs/cfg-pia-wg', '${shPath(dir.path)}/jffs');
      final r = await runSh(shell!, ['-c', script], environment: {'STATE': shPath(dir.path)});
      return '${r.stdout}${r.stderr}';
    }

    String nv(String k) => File('${dir.path}/nv/$k').existsSync() ? File('${dir.path}/nv/$k').readAsStringSync() : '';
    String log() => File('${dir.path}/log').existsSync() ? File('${dir.path}/log').readAsStringSync() : '';

    test('a save sets the keys, backs up what they were, applies and tests', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      Directory('${dir.path}/nv').createSync();
      File('${dir.path}/nv/dns_norebind').writeAsStringSync('1\n');
      final out = await run(dnsApplyCommand({'dns_norebind': '0'}, 0, time: 'T0'));
      expect(out, contains('@@LOOKUP ok'), reason: out);
      expect(nv('dns_norebind'), '0');
      expect(File('${dir.path}/jffs/dns-backup').readAsStringSync().replaceAll('\r', ''), matches(r'^# T0\n#save=\d+\ndns_norebind=1\n$'));
      expect(log(), contains('service restart_dnsmasq'));
      expect(log(), contains('commit'));
      expect(log(), contains('logger -t cfg-pia-wg DNS SETTINGS: saving dns_norebind'));
    });

    // ID-1181: a connection lost during the service restart sends the whole command again, after the values are set.
    test('the same save run twice keeps the values from before it in the backup', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      Directory('${dir.path}/nv').createSync();
      File('${dir.path}/nv/dns_norebind').writeAsStringSync('1\n');
      final command = dnsApplyCommand({'dns_norebind': '0'}, 0, time: 'T0');
      await run(command);
      await run(command);
      expect(File('${dir.path}/jffs/dns-backup').readAsStringSync(), contains('dns_norebind=1'));
      // The next save is a new one, and backs up what the router has by then.
      await run(dnsApplyCommand({'dns_norebind': '1'}, 0, time: 'T1'));
      expect(File('${dir.path}/jffs/dns-backup').readAsStringSync(), contains('dns_norebind=0'));
    });

    test('a restore puts the backup back, applies it, and removes it', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      Directory('${dir.path}/nv').createSync();
      File('${dir.path}/nv/dns_norebind').writeAsStringSync('1\n');
      await run(dnsApplyCommand({'dns_norebind': '0'}, 0, time: 'T0', carrier: 'wgc5'));
      expect(File('${dir.path}/jffs/dns-carrier').readAsStringSync().trim(), 'wgc5');
      final out = await run(dnsRestoreCommand(0));
      expect(out, contains('@@LOOKUP ok'), reason: out);
      expect(nv('dns_norebind').trim(), '1');
      expect(File('${dir.path}/jffs/dns-carrier').existsSync(), isFalse, reason: 'there was no choice before');
      expect(File('${dir.path}/jffs/dns-backup').existsSync(), isFalse);
      expect(await run(dnsRestoreCommand(0)), contains('@@NOBACKUP'));
    });

    // The guard here is a stand-in that makes the carrier's rules from wan0_dns as guard.sh does, so it only gets them right when it is run
    // after the router has moved to the new server.
    Future<String> saveServer({String? carrier, int after = 0, bool guardWorks = true}) async {
      Directory('${dir.path}/nv').createSync();
      for (final (k, v) in const [('ntp_ready', '1'), ('wan0_dnsenable_x', '0'), ('wan0_dns1_x', '1.1.1.2'), ('wan0_dns2_x', '1.0.0.2'), ('wan0_dns', '1.1.1.2 1.0.0.2')]) {
        File('${dir.path}/nv/$k').writeAsStringSync(v);
      }
      Directory('${dir.path}/jffs').createSync(recursive: true);
      if (carrier == null) File('${dir.path}/jffs/dns-carrier').writeAsStringSync('wgc5\n');
      final guard = File('${dir.path}/jffs/guard.sh')..writeAsStringSync("""#!/bin/sh
echo "guard ran with \$(cat "\$STATE/nv/wan0_dns")" >> "\$STATE/log"
: > "\$STATE/rules"
for A in \$(cat "\$STATE/nv/wan0_dns"); do
  ${guardWorks ? 'printf "1010:\\tfrom all to %s iif lo lookup 205\\n1011:\\tfrom all to %s iif lo prohibit\\n" "\$A" "\$A" >> "\$STATE/rules"' : ':'}
done
""");
      await runSh(shell!, ['-c', 'chmod +x "${shPath(guard.path)}"']);
      return run(dnsApplyCommand({'wan0_dns1_x': '8.8.4.4'}, 0, time: 'T0', carrier: carrier, stock: true), wanDnsAfter: after);
    }

    test('a new server is held before the service, and its rules are there after, however late the router moves to it (ID-918)', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      for (final (carrier, after) in const [(null, 0), (null, 3), ('wgc5', 3)]) {
        final out = await saveServer(carrier: carrier, after: after);
        expect(carrierReadBack(out), (tunnel: 'wgc5', servers: 2, missing: 0), reason: out);
        final l = log();
        expect(l.indexOf('rule 1011 8.8.4.4'), inExclusiveRange(-1, l.indexOf('service restart_wan_dns 0')), reason: l);
        expect(l, contains('guard ran with 8.8.4.4 1.0.0.2'), reason: l);
        expect(l, contains("the router's lookups to 2 server(s) are kept in wgc5"));
        dir.deleteSync(recursive: true);
        dir.createSync();
      }
    });

    test('a server left without its rules is said, in the reply and in the router log (ID-918)', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final out = await saveServer(guardWorks: false);
      expect(carrierReadBack(out)?.missing, 2, reason: out);
      expect(log(), contains("ERROR: DNS SETTINGS: 2 of the router's 2 DNS servers have no rule"));
    });

    test('a lookup that fails is said, so the app can put the settings back', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      Directory('${dir.path}/nv').createSync();
      final out = await run(dnsApplyCommand({'dnspriv_profile': '1'}, 0, time: 'T0'), lookupOk: false);
      expect(lookupWorked(out), isFalse, reason: out);
      expect(out, contains('@@LOOKUP failed'));
    });
  });

  // ID-789: a resolver is its hostname, then its addresses in parentheses; the addresses alone when no hostname is known.
  group('resolversText', () {
    test('a known hostname comes first, with the addresses in parentheses', () {
      expect(resolversText(['9.9.9.9', '149.112.112.112']), 'dns.quad9.net (9.9.9.9, 149.112.112.112)');
    });

    test("the router's own DNS-over-TLS list names an address before the presets do", () {
      expect(resolversText(['1.1.1.2'], dotHostnames: {'1.1.1.2': 'security.cloudflare-dns.com'}), 'security.cloudflare-dns.com (1.1.1.2)');
    });

    test('an address with no hostname is written alone, with no parentheses', () {
      expect(resolversText(['192.0.2.53']), '192.0.2.53');
      expect(resolversText(['192.0.2.53', '192.0.2.54']), '192.0.2.53, 192.0.2.54');
    });

    test('addresses are grouped by hostname, in the order they come', () {
      expect(resolversText(['9.9.9.9', '192.0.2.53', '149.112.112.112']), 'dns.quad9.net (9.9.9.9, 149.112.112.112), 192.0.2.53');
    });

    test('no addresses is no text', () => expect(resolversText([]), ''));
  });
}
