// router_log_scrub.dart - takes credentials and the network's own identifiers out of a copied router log (ID-937).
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
//
// Both log screens' COPY use it, APP LOG's since ID-994. People copy a log to ask for help with it, usually in public. ROUTER LOG shows the router's whole log, and the
// firmware writes more into it than it needs to: its dynamic DNS client was seen on 2026-12-19 logging the router's
// public name, its address, its MAC address and an authorisation header. COPY runs the text through here; the screen
// shows it as it is, since the person reading it there owns the router.
//
// LAN addresses and PIA's server names stay. They are what makes a log useful, and they point at nobody.

import 'device_assignment.dart' show kDeviceSourcesCommand, kSourceSeparator, parseDeviceSources;

/// The names that identify this network: its devices', and the router's own on the internet (dynamic DNS).
typedef NetworkNames = ({Set<String> devices, Set<String> hosts});

/// One read for [parseNetworkNames]: the router's dynamic DNS name, then DEVICES' own sources.
const String kNetworkNamesCommand = 'nvram get ddns_hostname_x; $kDeviceSourcesCommand';

/// The names in the output of [kNetworkNamesCommand], by the sources DEVICES names a device from.
NetworkNames parseNetworkNames(String output) {
  final host = output.split(kSourceSeparator).first.trim();
  return (
    devices: {
      for (final d in parseDeviceSources(output))
        for (final name in [d.customName?.trim() ?? '', d.detectedName?.trim() ?? ''])
          if (name.length > 1 && name.toUpperCase() != d.mac) name,
    },
    hosts: {if (host.contains('.')) host},
  );
}

const String _removed = '<redacted>';

/// An `Authorization:` header, to the end of its line: what follows the scheme depends on the scheme.
final RegExp _authHeader = RegExp(r'((?:proxy-)?authorization\s*[:=]\s*)\S[^\r\n]*', caseSensitive: false);

/// `name=value` where the name says the value is a credential; the value is quoted, or runs to a space or a separator.
final RegExp _credential = RegExp(
    r"""([A-Za-z0-9_.-]*(?:pass|pwd|priv|psk|token|key|secret|user)[A-Za-z0-9_.-]*=|[?&]pt=)"""
    r"""('(?:[^'\r\n]|'\\'')*'|"(?:[^"\\\r\n]|\\.)*"|[^\s&;,]+)""",
    caseSensitive: false);

final RegExp _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+');

/// A global or link-local IPv6 address. Link-local ones are here because many are made from the MAC address.
final RegExp _ipv6 =
    RegExp(r'(?<![0-9A-Fa-f:])(?:[23][0-9A-Fa-f]{3}|fe80)(?::[0-9A-Fa-f]{0,4}){2,7}', caseSensitive: false);

/// A MAC address with separators, or as twelve digits together, which is how the dynamic DNS client sends it.
final RegExp _mac = RegExp(r'(?<![0-9A-Fa-f])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])'
    r'|(?<![0-9A-Za-z])[0-9A-Fa-f]{12}(?![0-9A-Za-z])');

/// Four numbers and no more, so a firmware version such as 3.0.0.6.102 isn't one.
final RegExp _ipv4 = RegExp(r'(?<![\d.])\d{1,3}(?:\.\d{1,3}){3}(?!\.?\d)');

/// ASUS's dynamic DNS names, for a name the router no longer has set.
final RegExp _asusHost = RegExp(r'[A-Za-z0-9-]+\.asuscomm\.(?:com|cn)', caseSensitive: false);

/// dnsmasq's lease lines end in the name the device gave, which needn't be the one DEVICES shows.
final RegExp _leaseName = RegExp(r'DHCP[A-Z]+\([^)]*\) \S+ \S+ (\S+)');

/// An address any network can have, or that belongs to nobody: private, loopback, link-local, multicast, a mask.
/// Carrier addresses (100.64.0.0/10) are not among them: one can be this router's own on the internet's side.
bool _isLocal(String ip) {
  final o = ip.split('.').map(int.parse).toList();
  if (o.any((n) => n > 255)) return true; // not an address
  return switch (o) {
    [0 || 10 || 127, ...] => true,
    [172, >= 16 && <= 31, ...] => true,
    [192, 168, ...] || [169, 254, ...] => true,
    [>= 224, ...] => true,
    _ => false,
  };
}

/// An SSH key: a public key after its type, or a fingerprint as dropbear and `ssh` write one (ID-994). Neither logs
/// anyone in, but each is the same in every log that key appears in. Taken out before [_credential], whose value stops at
/// the space after the type.
final RegExp _sshKey = RegExp(r'(?<=(?:ssh-(?:rsa|dss|ed25519)|ecdsa-sha2-[A-Za-z0-9-]+)(?:@openssh\.com)? )AAAA[A-Za-z0-9+/]+={0,2}'
    r'|SHA256:[A-Za-z0-9+/]{20,}={0,2}'
    r'|(?<![0-9A-Fa-f:])(?:[0-9A-Fa-f]{2}:){15}[0-9A-Fa-f]{2}(?![0-9A-Fa-f:])');

/// [text] with its credentials and the network's identifiers replaced, and how many replacements were made.
///
/// Each MAC address, public address, device name and email address gets a label, the same one every time, so the log
/// can still be followed. [secrets] are the session's own (`SessionController.secretForms`), and go wherever they are.
/// The lines, and their number, stay as they are.
({String text, int count}) scrubRouterLog(String text, {required NetworkNames names, Iterable<String> secrets = const []}) {
  final scrub = _Scrub(text);
  scrub
    ..replace(_authHeader, (m) => '${m.group(1)}$_removed')
    ..replace(_sshKey, (m) => scrub.label('key', m.group(0)!))
    ..replace(_credential, (m) => '${m.group(1)}$_removed')
    ..words(secrets, (_) => _removed)
    ..replace(_email, (m) => scrub.label('email', m.group(0)!))
    ..replace(_ipv6, (m) => scrub.label('ip', m.group(0)!))
    ..replace(_mac, (m) => scrub.label('mac', m.group(0)!.replaceAll(RegExp('[:-]'), '')));
  final leases = [for (final m in _leaseName.allMatches(scrub.text)) m.group(1)!];
  scrub
    ..replace(_ipv4, (m) => _isLocal(m.group(0)!) ? null : scrub.label('ip', m.group(0)!))
    ..words(names.hosts, (h) => scrub.label('host', h))
    ..replace(_asusHost, (m) => scrub.label('host', m.group(0)!))
    ..words({...names.devices, ...leases.where((n) => n != '*' && !n.startsWith('<'))}, (n) => scrub.label('device', n));
  return (text: scrub.text, count: scrub.count);
}

/// What COPY says it did. [namesRead] is false when the router couldn't be asked for its devices' names.
String copiedLogMessage(int count, {required bool namesRead}) {
  final done = count == 0
      ? 'Copied. It held no passwords, SSH keys, MAC addresses, public addresses or device names to take out.'
      : 'Copied. Passwords, SSH keys, MAC addresses, public addresses and device names were taken out ($count).';
  return namesRead ? done : "$done The router couldn't be asked for its device names, so look for those before you share it.";
}

class _Scrub {
  _Scrub(this.text);

  String text;
  int count = 0;
  final Map<String, Map<String, int>> _labels = {};

  /// Replaces each match of [pattern] by what [by] gives, or leaves it when that is null.
  void replace(RegExp pattern, String? Function(Match m) by) {
    text = text.replaceAllMapped(pattern, (m) {
      final out = by(m);
      if (out == null) return m.group(0)!;
      count++;
      return out;
    });
  }

  /// Replaces [words] where each stands on its own, longest first, so one inside another doesn't cut it short.
  void words(Iterable<String> words, String Function(String word) by) {
    final sorted = words.where((w) => w.isNotEmpty).toSet().toList()..sort((a, b) => b.length.compareTo(a.length));
    if (sorted.isEmpty) return;
    // `<` before a word is a label put in already, such as <device-1>.
    replace(RegExp('(?<![A-Za-z0-9<])(?:${sorted.map(RegExp.escape).join('|')})(?![A-Za-z0-9])'), (m) => by(m.group(0)!));
  }

  /// `<kind-N>`, the same N for the same [value], in the order they are met.
  String label(String kind, String value) {
    final seen = _labels.putIfAbsent(kind, () => {});
    return '<$kind-${seen.putIfAbsent(value.toLowerCase(), () => seen.length + 1)}>';
  }
}
