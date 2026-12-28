// dns_options.dart - DNS SETTINGS (ID-594): the resolver presets, what the router's DNS settings are now, the
// change the user asked for, and the router commands that save it, test it and put it back.
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.

import 'firmware.dart' show kMakeRouterAppDir;
import 'l10n.dart';

/// The router directory the app keeps its own files in, and the backup of the DNS settings before the last change.
const String kDnsBackupFile = '/jffs/cfg-pia-wg/dns-backup';

/// What carries the router's own lookups, as the user chose it (ID-594): `wgcN`, `wan`, or no file for the firmware's choice.
const String kDnsCarrierFile = '/jffs/cfg-pia-wg/dns-carrier';

// The words and keys the file repeats, once each.
const String _cloudflare = 'Cloudflare';
const String _cleanBrowsing = 'CleanBrowsing';
const String _malwareBlocking = 'Malware blocking';
const String _noFiltering = 'No filtering';
const String _kDotOn = 'dnspriv_enable';
const String _kDotList = 'dnspriv_rulelist';
const String _kAutoDoh = 'dns_priv_override';
const String _kRestartWanDns = 'restart_wan_dns';

/// What a resolver offers, for the groups of the drop-down (ID-594).
enum DnsOffer {
  malware(_malwareBlocking),
  family('Family friendly'),
  ads('Ad and tracker blocking'),
  none(_noFiltering);

  const DnsOffer(this.title);
  final String title;
}

/// [english], a preset's name or blurb, in the app's language. A provider's own name stays as it is.
String dnsPresetText(String english) => switch (english) {
      'Malware blocking' => currentL10n.preset00,
      'No filtering' => currentL10n.preset01,
      'Family friendly' => currentL10n.preset02,
      'Ad and tracker blocking' => currentL10n.preset03,
      'Refuses known malware, phishing and command-and-control domains.' => currentL10n.preset04,
      'Blocks domains that threat feeds list as dangerous. Non-profit.' => currentL10n.preset05,
      'Malware blocking, with location hint' => currentL10n.preset06,
      'As Quad9, and it tells the provider roughly where you are, for nearer answers.' => currentL10n.preset07,
      'Standard' => currentL10n.preset08,
      "Cisco's resolver, which blocks phishing sites." => currentL10n.preset09,
      'Security filter' => currentL10n.preset10,
      'Blocks malware and phishing and nothing else.' => currentL10n.preset11,
      'Block malware' => currentL10n.preset12,
      'Blocks malware and phishing.' => currentL10n.preset13,
      'Family' => currentL10n.preset14,
      _malwareAndAdult => currentL10n.preset15,
      'Family protection' => currentL10n.preset16,
      'Blocks ads, trackers, adult content and forces safe search.' => currentL10n.preset17,
      'Blocks adult content and phishing sites.' => currentL10n.preset18,
      'Family filter' => currentL10n.preset19,
      'Blocks adult content, proxies and mixed-content sites.' => currentL10n.preset20,
      'Adult filter' => currentL10n.preset21,
      'Blocks adult content only.' => currentL10n.preset22,
      'Default' => currentL10n.preset23,
      'Blocks ads, trackers and phishing.' => currentL10n.preset24,
      'Block malware and ads' => currentL10n.preset25,
      'Blocks malware, phishing and ads.' => currentL10n.preset26,
      'Block malware, ads and social' => currentL10n.preset27,
      'Blocks malware, phishing, ads and social networks.' => currentL10n.preset28,
      'Fast and private, and blocks nothing.' => currentL10n.preset29,
      'Public DNS' => currentL10n.preset30,
      'Fast and reliable, and blocks nothing. Google keeps logs.' => currentL10n.preset31,
      'Unfiltered' => currentL10n.preset32,
      'Quad9 without any blocking.' => currentL10n.preset33,
      'Non-filtering' => currentL10n.preset34,
      'AdGuard without any blocking.' => currentL10n.preset35,
      'Does not block anything.' => currentL10n.preset36,
      'No logs, and blocks nothing.' => currentL10n.preset37,
      _ => english,
    };

/// One resolver of the drop-down. [servers] are its addresses in order and [hostname] the name on their certificate,
/// both read from the certificates on port 443 on 2026-11-29 (`.claude/testing/measurements/2026-11-29_dns-and-reboot/2026-11-29_preset-certificates-443.txt`);
/// [alsoAccepts] are the other names those certificates carry. Port 853 is confirmed from the router (ID-751).
class DnsPreset {
  const DnsPreset(this.offer, this.provider, this.name, this.blurb, this.servers, this.hostname, {this.alsoAccepts = const []});
  final DnsOffer offer;
  final String provider, name, blurb, hostname;
  final List<String> servers, alsoAccepts;

  /// The preset's id, in English whatever the language.
  String get label => '$provider - $name';

  /// What the drop-down shows.
  String get shown => '$provider - ${dnsPresetText(name)}';

  /// Every name the certificate of these addresses carries.
  List<String> get acceptedHostnames => [hostname, ...alsoAccepts];
}

/// ControlD's DNS-over-TLS addresses, which are not the plain-DNS ones it publishes (76.76.2.0 to 76.76.2.4 refuse port 853, measured
/// from the router 2026-11-29): every one of its DoT names, `p0` to `p3` and `family`, resolves to these, and the name picks the filter.
const _controlDDot = ['76.76.2.11', '76.76.10.11'];
const _malwareAndAdult = 'Blocks malware and adult content.';
const _quad9Names = ['dns.quad9.net', 'dns10.quad9.net', 'dns11.quad9.net'];
const _adguardNames = ['dns.adguard-dns.com', 'family.adguard-dns.com', 'unfiltered.adguard-dns.com'];

/// The resolvers the picker offers, grouped by what they offer and then by provider. Each has addresses and a hostname
/// that were seen to match; a provider whose addresses were not verified is not here.
const List<DnsPreset> kDnsPresets = [
  DnsPreset(DnsOffer.malware, _cloudflare, _malwareBlocking, 'Refuses known malware, phishing and command-and-control domains.',
      ['1.1.1.2', '1.0.0.2'], 'security.cloudflare-dns.com'),
  DnsPreset(DnsOffer.malware, 'Quad9', _malwareBlocking, 'Blocks domains that threat feeds list as dangerous. Non-profit.',
      ['9.9.9.9', '149.112.112.112'], 'dns.quad9.net', alsoAccepts: _quad9Names),
  DnsPreset(DnsOffer.malware, 'Quad9', 'Malware blocking, with location hint', 'As Quad9, and it tells the provider roughly where you are, for nearer answers.',
      ['9.9.9.11', '149.112.112.11'], 'dns11.quad9.net', alsoAccepts: _quad9Names),
  DnsPreset(DnsOffer.malware, 'OpenDNS', 'Standard', "Cisco's resolver, which blocks phishing sites.",
      ['208.67.222.222', '208.67.220.220'], 'dns.opendns.com'),
  DnsPreset(DnsOffer.malware, _cleanBrowsing, 'Security filter', 'Blocks malware and phishing and nothing else.',
      ['185.228.168.9', '185.228.169.9'], 'security-filter-dns.cleanbrowsing.org'),
  DnsPreset(DnsOffer.malware, 'ControlD', 'Block malware', 'Blocks malware and phishing.',
      _controlDDot, 'p1.freedns.controld.com'),
  DnsPreset(DnsOffer.family, 'ControlD', 'Family', _malwareAndAdult,
      _controlDDot, 'family.freedns.controld.com'),
  DnsPreset(DnsOffer.family, _cloudflare, 'Family', _malwareAndAdult,
      ['1.1.1.3', '1.0.0.3'], 'family.cloudflare-dns.com'),
  DnsPreset(DnsOffer.family, 'AdGuard', 'Family protection', 'Blocks ads, trackers, adult content and forces safe search.',
      ['94.140.14.15', '94.140.15.16'], 'family.adguard-dns.com', alsoAccepts: _adguardNames),
  DnsPreset(DnsOffer.family, 'OpenDNS', 'FamilyShield', 'Blocks adult content and phishing sites.',
      ['208.67.222.123', '208.67.220.123'], 'familyshield.opendns.com'),
  DnsPreset(DnsOffer.family, _cleanBrowsing, 'Family filter', 'Blocks adult content, proxies and mixed-content sites.',
      ['185.228.168.168', '185.228.169.168'], 'family-filter-dns.cleanbrowsing.org'),
  DnsPreset(DnsOffer.family, _cleanBrowsing, 'Adult filter', 'Blocks adult content only.', ['185.228.168.10'], 'adult-filter-dns.cleanbrowsing.org'),
  DnsPreset(DnsOffer.ads, 'AdGuard', 'Default', 'Blocks ads, trackers and phishing.', ['94.140.14.14', '94.140.15.15'], 'dns.adguard-dns.com',
      alsoAccepts: _adguardNames),
  DnsPreset(DnsOffer.ads, 'ControlD', 'Block malware and ads', 'Blocks malware, phishing and ads.',
      _controlDDot, 'p2.freedns.controld.com'),
  DnsPreset(DnsOffer.ads, 'ControlD', 'Block malware, ads and social', 'Blocks malware, phishing, ads and social networks.',
      _controlDDot, 'p3.freedns.controld.com'),
  DnsPreset(DnsOffer.none, _cloudflare, _noFiltering, 'Fast and private, and blocks nothing.', ['1.1.1.1', '1.0.0.1'], 'one.one.one.one'),
  DnsPreset(DnsOffer.none, 'Google', 'Public DNS', 'Fast and reliable, and blocks nothing. Google keeps logs.', ['8.8.8.8', '8.8.4.4'], 'dns.google'),
  DnsPreset(DnsOffer.none, 'Quad9', 'Unfiltered', 'Quad9 without any blocking.', ['9.9.9.10', '149.112.112.10'], 'dns10.quad9.net',
      alsoAccepts: _quad9Names),
  DnsPreset(DnsOffer.none, 'AdGuard', 'Non-filtering', 'AdGuard without any blocking.', ['94.140.14.140', '94.140.14.141'],
      'unfiltered.adguard-dns.com', alsoAccepts: _adguardNames),
  DnsPreset(DnsOffer.none, 'ControlD', _noFiltering, 'Does not block anything.', _controlDDot, 'p0.freedns.controld.com'),
  DnsPreset(DnsOffer.none, 'DNS.SB', 'Standard', 'No logs, and blocks nothing.', ['185.222.222.222', '45.11.45.11'], 'dot.sb'),
];

/// The resolver's other choices, which are not presets.
const String kDnsIsp = 'isp', kDnsCustom = 'custom', kDnsOther = 'other';

/// Every TLS hostname the picker knows, in the order of [kDnsPresets], each once.
List<String> knownDnsHostnames() => {for (final p in kDnsPresets) p.hostname}.toList();

/// The preset with exactly these [servers] in this order, or null. Where several share them (ControlD's do, and the name on the
/// certificate picks the filter) the one with [hostname] is the one; without it, the first.
DnsPreset? presetForServers(List<String> servers, {String? hostname}) {
  final same = [
    for (final p in kDnsPresets)
      if (p.servers.length == servers.length && [for (var i = 0; i < servers.length; i++) p.servers[i] == servers[i]].every((x) => x)) p,
  ];
  return same.where((p) => p.hostname == hostname).firstOrNull ?? same.firstOrNull;
}

/// The hostname the app knows for [address]: the router's own DNS-over-TLS list first ([dotHostnames], address to hostname), then the
/// presets; null when it knows none (ID-789).
String? hostnameForAddress(String address, {Map<String, String> dotHostnames = const {}}) {
  final fromRouter = dotHostnames[address];
  if (fromRouter != null && fromRouter.isNotEmpty) return fromRouter;
  return kDnsPresets.where((p) => p.servers.contains(address)).firstOrNull?.hostname;
}

/// Resolvers as the three DNS screens name them: each hostname, then its addresses in parentheses, and addresses with no known
/// hostname alone, with no parentheses (ID-789).
String resolversText(Iterable<String> addresses, {Map<String, String> dotHostnames = const {}}) {
  final byHost = <String, List<String>>{};
  for (final a in addresses) {
    (byHost[hostnameForAddress(a, dotHostnames: dotHostnames) ?? ''] ??= []).add(a);
  }
  return [for (final e in byHost.entries) e.key.isEmpty ? e.value.join(', ') : '${e.key} (${e.value.join(', ')})'].join(', ');
}

/// The names the certificates of these [servers] carry, from every preset that lists one of them; empty when no preset does.
Set<String> acceptedHostnamesFor(List<String> servers) =>
    {for (final p in kDnsPresets) if (p.servers.any(servers.contains)) ...p.acceptedHostnames};

/// A DNS-over-TLS list entry, as the router stores it: `<address>port>hostname>fingerprint`.
class DotServer {
  const DotServer(this.address, this.port, this.hostname, [this.spki = '']);
  final String address, port, hostname, spki;

  String get record => '<$address>$port>$hostname>$spki';
}

/// The entries of `dnspriv_rulelist`.
List<DotServer> parseDotList(String raw) {
  final out = <DotServer>[];
  for (final entry in raw.split('<')) {
    final p = entry.split('>');
    if (p.length >= 3 && p[0].isNotEmpty) out.add(DotServer(p[0], p[1], p[2], p.length > 3 ? p[3] : ''));
  }
  return out;
}

/// `dnspriv_rulelist`'s text for [servers].
String formatDotList(List<DotServer> servers) => servers.map((s) => s.record).join();

/// The settings DNS SETTINGS reads, in one round trip, and nothing else: no password or key can be among them
/// (the pattern names every key). The WAN is the one in use (`wan1_primary`), the route is the first of the router's own
/// DNS addresses by `ip route get`, and DNS Director's device rules are only counted.
const String kDnsOptionsReadCommand = r'''U=0; [ "$(nvram get wan1_primary)" = 1 ] && U=1
echo "@@UNIT $U"
nvram show 2>/dev/null | grep -E '^(wan[01]_dns(enable_x|1_x|2_x)|dnspriv_(enable|profile|rulelist)|dns_(fwd_local|norebind|priv_override)|dnssec_(enable|check_unsigned_x)|ipv6_(service|dnsenable|dns[123])|dnsfilter_(enable_x|mode|custom[123])|wgc[1-5]_(dns|desc|enable))='
echo "@@RULES $(nvram get dnsfilter_rulelist | tr '<' '\n' | grep -c '>')"
if [ "$STOCK" != 1 ] && [ "$(nvram get dnspriv_enable)" = 1 ]; then A=$(nvram get dnspriv_rulelist | tr '<' '\n' | cut -d'>' -f1 | grep . | head -1); else A=$(nvram get wan${U}_dns1_x); fi
echo "@@ROUTE $A $(ip route get "$A" 2>/dev/null | head -1)"
if [ -f /jffs/cfg-pia-wg/dns-backup ]; then echo "@@BACKUP $(head -1 /jffs/cfg-pia-wg/dns-backup)"; fi
echo "@@CARRIER $(head -1 /jffs/cfg-pia-wg/dns-carrier 2>/dev/null)"''';

/// [kDnsOptionsReadCommand] for this firmware: on stock the route probed is the DNS Server setting's first address, not the
/// DNS-over-TLS list's, as the router's own programs ask the DNS Server setting (ID-753).
String dnsOptionsReadCommand({required bool stock}) => stock ? 'STOCK=1\n$kDnsOptionsReadCommand' : kDnsOptionsReadCommand;

/// Where the router's own lookups go, from the `@@ROUTE` line: a tunnel `wgcN`, the internet connection, or unknown.
class DnsCarrier {
  const DnsCarrier.tunnel(this.slot) : known = true;
  const DnsCarrier.internet()
      : slot = null,
        known = true;
  const DnsCarrier.unknown()
      : slot = null,
        known = false;
  final int? slot;
  final bool known;
}

/// The router's DNS settings now, from [kDnsOptionsReadCommand]'s output.
class DnsSettings {
  DnsSettings(this.raw, {required this.unit, this.rules = 0, this.route = '', this.backup = '', this.carrierChoice = '', this.stock = false});

  /// True on stock firmware, where the router's own programs ask the DNS Server setting whether DNS-over-TLS is on or not (ID-753).
  final bool stock;

  /// Every key that was printed, with its value; a key that is not there does not exist on this router.
  final Map<String, String> raw;
  final int unit, rules;
  final String route, backup;

  /// What the user chose to carry the router's own lookups, from [kDnsCarrierFile]: `wgcN`, `wan`, or empty for the
  /// firmware's choice.
  final String carrierChoice;

  bool has(String key) => raw.containsKey(key);
  String _get(String key) => raw[key] ?? '';

  String get _wan => 'wan${unit}_';
  bool get ispDns => _get('${_wan}dnsenable_x') == '1';
  String get dns1 => _get('${_wan}dns1_x');
  String get dns2 => _get('${_wan}dns2_x');
  bool get dotOn => _get(_kDotOn) == '1';
  bool get strict => _get('dnspriv_profile') == '1';
  List<DotServer> get dotServers => parseDotList(_get(_kDotList));
  bool get forwardLocal => _get('dns_fwd_local') == '1';
  bool get rebind => _get('dns_norebind') == '1';
  bool get dnssec => _get('dnssec_enable') == '1';
  bool get dnssecUnsigned => _get('dnssec_check_unsigned_x') == '1';

  /// 0 Auto, 1 Yes, 2 No.
  String get autoDoh => _get(_kAutoDoh).isEmpty ? '0' : _get(_kAutoDoh);
  bool get ipv6On => _get('ipv6_service').isNotEmpty && _get('ipv6_service') != 'disabled';

  /// The IPv6 DNS servers and whether the provider gives them: the keys the router's IPv6 page writes, `ipv6_dns1` to `ipv6_dns3` and
  /// `ipv6_dnsenable` (1 is the provider's). Not the `_x` keys, which that page does not use.
  bool get ipv6DnsAuto => _get('ipv6_dnsenable') != '0';
  String ipv6Dns(int n) => _get('ipv6_dns$n');
  bool get dnsDirectorOn => _get('dnsfilter_enable_x') == '1';

  /// What DNS Director's global mode is, in words, as far as the app knows.
  String get dnsDirectorMode {
    final m = int.tryParse(_get('dnsfilter_mode')) ?? -1;
    if (m == 1) return currentL10n.dnsModeRouter;
    if (m >= 11 && m <= 13) {
      final custom = _get('dnsfilter_custom${m - 10}');
      return custom.isEmpty ? currentL10n.dnsModeCustom(m - 10) : currentL10n.dnsModeCustomAt(m - 10, custom);
    }
    return m < 0 ? currentL10n.dnsModeUnknown : currentL10n.dnsModeNumber(m);
  }

  /// The tunnels' DNS servers, by slot 1 to 5, and their names.
  List<String> slotDns(int slot) => _get('wgc${slot}_dns').split(RegExp(r'[,\s]+')).where((s) => s.isNotEmpty).toList();
  String slotDesc(int slot) => _get('wgc${slot}_desc');
  bool slotEnabled(int slot) => _get('wgc${slot}_enable') == '1';

  /// The router's own DNS addresses: the DNS-over-TLS list when it is on, otherwise the WAN's servers.
  List<String> get ownAddresses =>
      dotOn && !stock ? [for (final s in dotServers) s.address] : [for (final s in [dns1, dns2]) if (s.isNotEmpty) s];

  /// Where the router's own lookups leave, by `ip route get`.
  DnsCarrier get carrier {
    final m = RegExp(r' dev (\S+)').firstMatch(route);
    if (m == null) return const DnsCarrier.unknown();
    final n = RegExp(r'^wgc([1-5])$').firstMatch(m.group(1)!);
    return n == null ? const DnsCarrier.internet() : DnsCarrier.tunnel(int.parse(n.group(1)!));
  }

  /// The resolver the settings amount to: [kDnsIsp], a preset's label, [kDnsCustom], or empty for none.
  String get resolverId {
    if (ispDns) return kDnsIsp;
    final servers = dotOn ? [for (final s in dotServers) s.address] : [for (final s in [dns1, dns2]) if (s.isNotEmpty) s];
    if (servers.isEmpty) return '';
    final preset = presetForServers(servers, hostname: dotOn && dotServers.isNotEmpty ? dotServers.first.hostname : null);
    return preset == null ? kDnsCustom : preset.label;
  }
}

/// The reply of [kDnsOptionsReadCommand].
DnsSettings parseDnsSettings(String raw, {bool stock = false}) {
  final map = <String, String>{};
  var unit = 0, rules = 0;
  var route = '', backup = '', choice = '';
  for (final line in raw.split('\n')) {
    final l = line.trimRight();
    if (l.startsWith('@@CARRIER')) {
      choice = l.substring(9).trim();
    } else if (l.startsWith('@@UNIT ')) {
      unit = l.endsWith('1') ? 1 : 0;
    } else if (l.startsWith('@@RULES ')) {
      rules = int.tryParse(l.substring(8).trim()) ?? 0;
    } else if (l.startsWith('@@ROUTE ')) {
      route = l.substring(8);
    } else if (l.startsWith('@@BACKUP ')) {
      backup = l.substring(9);
    } else {
      final i = l.indexOf('=');
      if (i > 0) map[l.substring(0, i)] = l.substring(i + 1);
    }
  }
  return DnsSettings(map, unit: unit, rules: rules, route: route, backup: backup, carrierChoice: choice, stock: stock);
}

/// The values the user is editing. [toValues] gives every key it decides, and [changesFrom] only those that differ from
/// what the router has, so a setting the user did not touch is never written.
class DnsEdit {
  DnsEdit({
    this.resolver = '',
    this.primary = '',
    this.secondary = '',
    this.hostname = '',
    this.port = '853',
    this.spki = '',
    this.dotOn = true,
    this.strict = true,
    this.forwardLocal = false,
    this.rebind = true,
    this.dnssec = true,
    this.dnssecUnsigned = true,
    this.autoDoh = '0',
    this.keepList,
    this.carrier = '',
    this.ipv6Auto = true,
    this.ipv6Dns1 = '',
    this.ipv6Dns2 = '',
    this.ipv6Dns3 = '',
  });

  /// The settings now, as an edit with nothing changed.
  factory DnsEdit.from(DnsSettings s) {
    final list = s.dotServers;
    final servers = s.dotOn ? [for (final d in list) d.address] : [for (final a in [s.dns1, s.dns2]) if (a.isNotEmpty) a];
    return DnsEdit(
      resolver: s.resolverId,
      primary: servers.isNotEmpty ? servers[0] : '',
      secondary: servers.length > 1 ? servers[1] : '',
      hostname: list.isNotEmpty ? list.first.hostname : '',
      port: list.isNotEmpty ? list.first.port : '853',
      spki: list.isNotEmpty ? list.first.spki : '',
      dotOn: s.dotOn,
      strict: s.strict,
      forwardLocal: s.forwardLocal,
      rebind: s.rebind,
      dnssec: s.dnssec,
      dnssecUnsigned: s.dnssecUnsigned,
      autoDoh: s.autoDoh,
      keepList: s.resolverId == kDnsCustom && list.length != 2 ? s.raw[_kDotList] : null,
      carrier: s.carrierChoice,
      ipv6Auto: s.ipv6DnsAuto,
      ipv6Dns1: s.ipv6Dns(1),
      ipv6Dns2: s.ipv6Dns(2),
      ipv6Dns3: s.ipv6Dns(3),
    );
  }

  /// IPv6 DNS: from the provider, or the three addresses typed (ID-754).
  bool ipv6Auto;
  String ipv6Dns1, ipv6Dns2, ipv6Dns3;

  /// What carries the router's own lookups: `wgcN`, `wan`, or empty for the firmware's choice.
  String carrier;

  /// What carries the router's lookups once this edit is saved. Your ISP's resolver does not answer from a tunnel's address
  /// (the carrier's rules sent its lookups unreplied through wgc5, measured on Merlin 388.13 on 2026-11-29), so choosing it
  /// releases the carrier: the firmware's choice, which is empty (ID-768).
  String get effectiveCarrier => resolver == kDnsIsp ? '' : carrier;

  /// True when [effectiveCarrier] is not what the router has.
  bool carrierChanged(DnsSettings now) => effectiveCarrier != now.carrierChoice;

  String resolver, primary, secondary, hostname, port, spki, autoDoh;
  bool dotOn, strict, forwardLocal, rebind, dnssec, dnssecUnsigned;

  /// The router's own list, kept as it is while it is one the app did not make and the user has not chosen another.
  String? keepList;

  /// Chooses [id] (a preset's label, [kDnsIsp] or [kDnsOther]) and fills in what it decides.
  void choose(String id) {
    resolver = id;
    keepList = null;
    final p = kDnsPresets.where((p) => p.label == id).firstOrNull;
    if (p != null) {
      primary = p.servers[0];
      secondary = p.servers.length > 1 ? p.servers[1] : '';
      hostname = p.hostname;
      port = '853';
      spki = '';
    }
    if (id == kDnsIsp) dotOn = false;
  }

  /// The servers typed or chosen, in order.
  List<String> get servers => [for (final s in [primary, secondary]) if (s.trim().isNotEmpty) s.trim()];

  /// What is wrong with the edit, or null. Addresses must be IPv4 or IPv6, the hostname a name, the port a number.
  String? get problem {
    final v6 = _ipv6Problem();
    if (resolver == kDnsIsp || keepList != null) return v6;
    return _addressProblem() ?? (dotOn ? _tlsProblem() : null) ?? v6;
  }

  /// Typed IPv6 DNS addresses must be IPv6 addresses; empty ones are left empty.
  String? _ipv6Problem() {
    if (ipv6Auto) return null;
    for (final a in [ipv6Dns1, ipv6Dns2, ipv6Dns3]) {
      if (a.trim().isNotEmpty && !isIpv6Address(a.trim())) return currentL10n.dnsNotIpv6(a.trim());
    }
    return null;
  }

  String? _addressProblem() {
    if (servers.isEmpty) return currentL10n.dnsNeedAddress;
    for (final s in servers) {
      if (!isIpAddress(s)) return currentL10n.dnsNotIp(s);
    }
    return null;
  }

  String? _tlsProblem() {
    if (!RegExp(r'^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$').hasMatch(hostname.trim())) {
      return currentL10n.dnsNeedHostname;
    }
    final n = int.tryParse(port.trim());
    if (n == null || n < 1 || n > 65535) return currentL10n.dnsPortRange;
    if (spki.isNotEmpty && !RegExp(r'^[A-Za-z0-9+/=_-]+$').hasMatch(spki)) return currentL10n.dnsBadFingerprint;
    return null;
  }

  /// A warning, not a refusal: the hostname is not one the certificate of these addresses is known to carry.
  String? get hostnameWarning {
    if (!dotOn || resolver == kDnsIsp || keepList != null || hostname.trim().isEmpty) return null;
    final accepted = acceptedHostnamesFor(servers);
    if (accepted.isEmpty || accepted.contains(hostname.trim())) return null;
    return currentL10n.dnsWrongName(hostname.trim(), servers.first);
  }

  /// The settings this edit decides for the router in WAN unit [unit], as `key -> value`.
  Map<String, String> toValues(int unit) {
    final out = <String, String>{
      'ipv6_dnsenable': ipv6Auto ? '1' : '0',
      'ipv6_dns1': ipv6Dns1.trim(),
      'ipv6_dns2': ipv6Dns2.trim(),
      'ipv6_dns3': ipv6Dns3.trim(),
      'dns_fwd_local': forwardLocal ? '1' : '0',
      'dns_norebind': rebind ? '1' : '0',
      'dnssec_enable': dnssec ? '1' : '0',
      'dnssec_check_unsigned_x': dnssecUnsigned ? '1' : '0',
      _kAutoDoh: autoDoh,
    };
    if (resolver == kDnsIsp) {
      out['wan${unit}_dnsenable_x'] = '1';
      out[_kDotOn] = '0';
      return out;
    }
    out['wan${unit}_dnsenable_x'] = '0';
    _addServerValues(unit, out);
    return out;
  }

  /// The servers and the encryption settings, for a router on its own servers (not the ISP's).
  void _addServerValues(int unit, Map<String, String> out) {
    final s = servers;
    if (keepList == null) {
      out['wan${unit}_dns1_x'] = s.isNotEmpty ? s[0] : '';
      out['wan${unit}_dns2_x'] = s.length > 1 ? s[1] : '';
    }
    out[_kDotOn] = dotOn ? '1' : '0';
    out['dnspriv_profile'] = strict ? '1' : '0';
    if (dotOn) {
      out[_kDotList] =
          keepList ?? formatDotList([for (final a in s) DotServer(a, port.trim(), hostname.trim(), spki.trim())]);
    }
  }

  /// The keys of [toValues] the router does not already have the same value for, and has at all.
  Map<String, String> changesFrom(DnsSettings now) {
    final all = toValues(now.unit);
    return {for (final e in all.entries) if (now.has(e.key) && now.raw[e.key] != e.value) e.key: e.value};
  }
}

/// True for an IPv6 address as typed: hex groups and colons, with `::` at most once.
bool isIpv6Address(String s) =>
    s.contains(':') && RegExp(r'^[0-9A-Fa-f:]+$').hasMatch(s) && !s.contains(':::') && ':'.allMatches(s).length <= 7 + (s.contains('::') ? 1 : 0) && '::'.allMatches(s).length <= 1;

/// True for an IPv4 or IPv6 address as typed.
bool isIpAddress(String s) {
  final v4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(s);
  if (v4 != null) return [for (var i = 1; i <= 4; i++) int.parse(v4.group(i)!)].every((n) => n <= 255);
  return s.contains(':') && RegExp(r'^[0-9A-Fa-f:]+$').hasMatch(s) && !s.contains(':::');
}

/// Which services the router has to restart for these [keys], as the router's own DNS page does (read from its page
/// source on 2026-11-29): the WAN's servers `restart_wan_dns <unit>`, the DNS-over-TLS settings `restart_stubby`, the rest
/// `restart_dnsmasq`. The WAN itself is never restarted, which would drop every tunnel.
List<String> servicesFor(Iterable<String> keys, int unit) {
  final out = <String>[];
  // Switching DNS-over-TLS on or off needs it too (ID-773): the WAN's DNS is what rewrites the list dnsmasq forwards to, and
  // with only stubby and dnsmasq restarted dnsmasq kept forwarding to the stubby that had stopped, so every lookup from the
  // router failed and the save was undone (measured 2026-11-29 on Merlin 388.13 and on stock 3.0.0.4.388_24386: lookups 0 and 0,
  // and 1 and 1 with `restart_wan_dns` added).
  if (keys.any((k) => RegExp(r'^wan[01]_dns').hasMatch(k) || k == _kDotOn)) out.add('$_kRestartWanDns $unit');
  if (keys.any((k) => k.startsWith('dnspriv_'))) out.add('restart_stubby');
  // Switching DNS-over-TLS on or off also restarts dnsmasq, as the router's page does: with only stubby restarted, dnsmasq
  // kept forwarding to it after it stopped and the router's own lookups failed (ARCHITECTURE 6.8.12, measured 2026-09).
  if (keys.any((k) => RegExp(r'^(dns_|dnssec_)').hasMatch(k) || k == _kDotOn)) out.add('restart_dnsmasq');
  return out;
}

/// What a value may contain to be written to the router inside quotes: an address, a name, a number, a list.
bool isSafeNvramValue(String v) => RegExp(r'^[A-Za-z0-9.:<>_=+/ -]*$').hasMatch(v);

/// The `@@LOOKUP` line's meaning, and the steps of [dnsApplyCommand] in order.
const String kDnsLookupOk = '@@LOOKUP ok', kDnsLookupFailed = '@@LOOKUP failed';

/// The shell that tests a lookup from the router: dnsmasq's cache is cleared first, so an answer from before the
/// change does not pass for one from after it, and two names are tried, each twice.
const String _kLookupShell = r'''killall -HUP dnsmasq 2>/dev/null
sleep 2
OK=0
for NAME in www.cloudflare.com www.wikipedia.org; do
  for TRY in 1 2; do
    if nslookup "$NAME" 127.0.0.1 2>/dev/null | grep -q '^Name:'; then OK=1; break; fi
    sleep 2
  done
  [ "$OK" = 1 ] && break
done
if [ "$OK" = 1 ]; then echo "@@LOOKUP ok"; else echo "@@LOOKUP failed"; fi''';

/// Stock: keeps the router's own lookups in the tunnel chosen to carry them while a save changes the DNS server (ID-918). The guard's
/// rules name the servers, read from `wanN_dns`, which only `restart_wan_dns` changes. Measured 2026-12-19 on stock 3.0.0.4.388: with the
/// guard not run, or run before that service, lookups to the new server left by the WAN. So the new servers are held first, and the guard is
/// run once the router uses them and read back. scripts/check-claims.sh carries the same text, held to it by dns_options_test.dart.
const String kStockCarrierSaveFunctions = r'''
carrier_before() {  # $1 the WAN unit: hold the servers about to be used, before anything can ask them
  [ -x /jffs/cfg-pia-wg/guard.sh ] && [ "$(nvram get ntp_ready)" = 1 ] && [ "$(nvram get wan$1_dnsenable_x)" = 0 ] || return 0
  CB="$(head -1 /jffs/cfg-pia-wg/dns-carrier 2>/dev/null | tr -dc 'a-z0-9')"
  case "$CB" in wgc[1-5]) ;; *) return 0 ;; esac
  for A in $(nvram get wan$1_dns1_x) $(nvram get wan$1_dns2_x); do
    ip rule show | grep -q "^1011:.* to $A iif lo " || ip rule add to "$A" iif lo priority 1011 prohibit 2>/dev/null
    ip rule show | grep -q "^1010:.* to $A iif lo " || ip rule add to "$A" iif lo priority 1010 lookup $((200 + ${CB#wgc})) 2>/dev/null
  done
}
carrier_after() {  # $1 the WAN unit: once the router uses them, run the guard, then read its rules back
  [ -x /jffs/cfg-pia-wg/guard.sh ] || return 0
  CW1="$(nvram get wan$1_dns1_x)"; CI=0
  while [ "$(nvram get wan$1_dnsenable_x)" = 0 ] && [ -n "$CW1" ] && [ "$CI" -lt 10 ] && ! echo " $(nvram get wan$1_dns) " | grep -qF " $CW1 "; do
    sleep 1; CI=$((CI + 1))
  done
  /jffs/cfg-pia-wg/guard.sh >/dev/null 2>&1
  CA1="$(head -1 /jffs/cfg-pia-wg/dns-carrier 2>/dev/null | tr -dc 'a-z0-9')"
  case "$CA1" in wgc[1-5]) CT=$((200 + ${CA1#wgc})) ;; *) return 0 ;; esac
  CN1=0; CM=0
  for A in $(nvram get wan$1_dns); do
    case "$A" in *[!0-9.]*) continue ;; esac
    CN1=$((CN1 + 1))
    { ip rule show | grep -qE "^1010:.* to $A iif lo lookup $CT( |\$)" && ip rule show | grep -qE "^1011:.* to $A iif lo prohibit"; } || CM=$((CM + 1))
  done
  echo "@@CARRIER $CA1 $CN1 $CM"
  if [ "$CM" = 0 ]; then logger -t cfg-pia-wg "DNS SETTINGS: the router's lookups to $CN1 server(s) are kept in $CA1"
  else logger -t cfg-pia-wg "ERROR: DNS SETTINGS: $CM of the router's $CN1 DNS servers have no rule keeping them in $CA1"; fi
}
''';

/// The router command that saves [changes], one `key -> value` for each setting that differs, for WAN unit [unit]: it
/// writes the values the router has now to [kDnsBackupFile] first, sets and commits the new ones, applies them the way
/// the router's DNS page does, keeps the lookups in their carrier ([kStockCarrierSaveFunctions] on stock, Merlin's own guard there), and tests a lookup. Throws for a value the shell
/// could not take safely.
String dnsApplyCommand(Map<String, String> changes, int unit, {required String time, String? carrier, bool stock = false}) {
  _refuseUnsafe(changes, carrier);
  // A lost connection sends this whole command again, after the values are set: the backup is made once for each save,
  // or the second run would record the new values as the old ones (ID-1181).
  final save = '#save=${DateTime.now().microsecondsSinceEpoch}';
  final keys = changes.keys.toList();
  final backup = [
    for (final k in keys) 'echo "$k=\$(nvram get $k)"',
    if (carrier != null) 'echo "@carrier=\$(head -1 $kDnsCarrierFile 2>/dev/null)"',
  ].join('; ');
  final sets = [for (final e in changes.entries) "nvram set ${e.key}='${e.value}'"].join('\n');
  // A new carrier changes the route the router's encrypted connections take, so stubby is restarted: its old connections
  // were made by the other route and break (measured 2026-11-29: lookups refused until it was).
  // Not on stock, whose own programs do not use stubby (ID-753).
  final services = {...servicesFor(keys, unit), if (carrier != null && !stock) 'restart_stubby'};
  final carrierSet = _carrierSetLine(carrier);
  final moves = stock && (carrier != null || services.any((s) => s.startsWith(_kRestartWanDns)));
  return '''${moves ? kStockCarrierSaveFunctions : ''}umask 077
$kMakeRouterAppDir
grep -qxF '$save' $kDnsBackupFile 2>/dev/null || { { echo "# $time"; echo '$save'; $backup; } > $kDnsBackupFile.new && mv $kDnsBackupFile.new $kDnsBackupFile; }
logger -t cfg-pia-wg "DNS SETTINGS: saving ${keys.join(' ')}${carrier == null ? '' : ' and the carrier of the router\'s lookups'}"
$sets
nvram commit
$carrierSet
[ -x /jffs/cfg-pia-wg/merlin-guard.sh ] && /jffs/cfg-pia-wg/merlin-guard.sh >/dev/null 2>&1
${moves ? 'carrier_before $unit\n' : ''}${[for (final s in services) 'service "$s"'].join('\n')}
${moves ? 'carrier_after $unit' : ''}
$_kLookupShell''';
}

/// Throws for a setting, a value or a carrier the shell could not take safely.
void _refuseUnsafe(Map<String, String> changes, String? carrier) {
  for (final e in changes.entries) {
    if (!RegExp(r'^[a-z0-9_]+$').hasMatch(e.key) || !isSafeNvramValue(e.value)) throw ArgumentError.value(e.key, 'key');
  }
  if (carrier != null && !RegExp(r'^(wgc[1-5]|wan|)$').hasMatch(carrier)) throw ArgumentError.value(carrier, 'carrier');
}

/// The line that records the chosen carrier: none when the save did not touch it, the file removed for the firmware's choice.
String _carrierSetLine(String? carrier) {
  if (carrier == null) return '';
  return carrier.isEmpty ? 'rm -f $kDnsCarrierFile' : 'echo $carrier > $kDnsCarrierFile';
}

/// What the stock save read back of the carrier's rules: the tunnel, how many DNS servers the router uses, and how many of them have no
/// rule keeping them in it. Null when no tunnel carries the lookups, or the save did not touch them.
({String tunnel, int servers, int missing})? carrierReadBack(String raw) {
  final m = RegExp(r'@@CARRIER (wgc[1-5]) (\d+) (\d+)').firstMatch(raw);
  return m == null ? null : (tunnel: m.group(1)!, servers: int.parse(m.group(2)!), missing: int.parse(m.group(3)!));
}

/// [dnsRestoreCommand]'s work, `@UNIT@` the WAN unit. scripts/check-claims.sh carries the same text and puts back a save that
/// stopped the router's lookups with it (ID-936), held to it by dns_options_test.dart.
const String kDnsRestoreShell = '''F=$kDnsBackupFile
if [ ! -f "\$F" ]; then echo "@@NOBACKUP"; exit 0; fi
KEYS=""
while IFS= read -r L; do
  case "\$L" in "@carrier="*)
    C="\${L#@carrier=}"
    if [ -n "\$C" ]; then echo "\$C" > $kDnsCarrierFile; else rm -f $kDnsCarrierFile; fi
    KEYS="\$KEYS dnspriv_carrier"
    continue;; esac
  case "\$L" in "#"*|"") continue;; esac
  K="\${L%%=*}"; V="\${L#*=}"
  nvram set "\$K=\$V"
  KEYS="\$KEYS \$K"
done < "\$F"
nvram commit
logger -t cfg-pia-wg "DNS SETTINGS: the settings saved before the last change are being put back"
carrier_before @UNIT@
case "\$KEYS" in *wan[01]_dns*|*dnspriv_enable*) service "$_kRestartWanDns @UNIT@";; esac
case "\$KEYS" in *dnspriv_*) service restart_stubby;; esac
case "\$KEYS" in *dns_*|*dnssec_*) service restart_dnsmasq;; esac
[ -x /jffs/cfg-pia-wg/merlin-guard.sh ] && /jffs/cfg-pia-wg/merlin-guard.sh >/dev/null 2>&1
carrier_after @UNIT@
rm -f "\$F"
$_kLookupShell''';

/// The router command that puts back what [kDnsBackupFile] holds and applies it, then tests a lookup; the backup is
/// removed once it has been put back. Prints `@@NOBACKUP` when there is none.
String dnsRestoreCommand(int unit) => '${kStockCarrierSaveFunctions}umask 077\n${kDnsRestoreShell.replaceAll('@UNIT@', '$unit')}';

/// True when a reply from [dnsApplyCommand] or [dnsRestoreCommand] says the lookup worked.
bool lookupWorked(String raw) => raw.contains(kDnsLookupOk);

/// True when [dnsRestoreCommand] found no backup.
bool noBackup(String raw) => raw.contains('@@NOBACKUP');

/// The backup's first line, `# <time>`, as the time it was made; empty when there is none.
String backupTime(String line) => line.startsWith('#') ? line.substring(1).trim() : line.trim();

/// The amber note under WHAT CARRIES THE ROUTER'S LOOKUPS (ID-786), for both firmwares: lookups through the tunnel are refused while it is
/// down, and the tunnel itself is not (on stock the rules at 1010 and 1011 catch every connection the router makes to its DNS Server
/// addresses, which includes the DNS-over-TLS it sends for devices when that list uses the same addresses: ID-753).
String get kCarrierDownNote => currentL10n.dnsCarrierDown;

/// What stock does with your ISP's DNS while a tunnel is the default connection (ID-774, measured on stock 3.0.0.4.388_24386 on
/// 2026-11-29): the router's own programs ask the provider, but dnsmasq, which devices use, is given the default tunnel's DNS
/// servers by VPN Fusion and sends their lookups there, through the highest-numbered tunnel that lists them (2026-11-29, with the
/// default on wgc1 and wgc5 listing the same addresses, they left through wgc5: ID-776).
String get kStockIspTunnelNote => currentL10n.dnsStockIspTunnel;

/// A tunnel as the screens name it: `wgc5:pia-aus_melbourne`, or `wgc5` when it has no name.
String slotName(DnsSettings s, int slot) => s.slotDesc(slot).isEmpty ? 'wgc$slot' : 'wgc$slot:${s.slotDesc(slot)}';

/// The tunnels, configured and not stopped, that list one of [servers] as their DNS: where the firmware may send the
/// router's own lookups, which the screen warns about in amber (ID-636, ID-609).
List<int> slotsSharing(DnsSettings s, List<String> servers) =>
    [for (var n = 1; n <= 5; n++) if (s.slotDesc(n).isNotEmpty && s.slotDns(n).any(servers.contains)) n];

/// What "the firmware's choice" is on this router, in words: on Merlin the first tunnel to start that lists the router's DNS
/// addresses, and on stock the highest-numbered; the internet connection when none does.
String firmwareChoiceText({required bool stock}) => stock
    ? currentL10n.dnsChoiceStock
    : currentL10n.dnsChoiceMerlin;
