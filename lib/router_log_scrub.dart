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
// Home network addresses go too (ID-1160, Andrew 2026-12-26), each with its own numbered label, so lines about one device
// can still be followed. PIA's server names stay: they are what makes a log useful, and they point at nobody.

import 'device_assignment.dart' show kDeviceSourcesCommand, kSourceSeparator, parseDeviceSources;
import 'l10n.dart';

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
    r"""('(?:[^'\r\n]|'\\'')*'|"(?:[^"\\\r\n]|\\.)*"|(?:[^\s&;,]|,(?![\s]|$))+)""",
    caseSensitive: false);

/// The other ways a secret is written (ID-1181): `name = value`, `name: value`, `"name":"value"`, and an argument.
final RegExp _spacedCredential = RegExp(
    r"""((?:[A-Za-z0-9_.-]*(?:pass|pwd|psk|token|secret)[A-Za-z0-9_.-]*"?\s*[:=]\s*"?(?<![A-Za-z0-9_.-]=)|(?:^|\s)(?:-pass|--password)\s+))"""
    r"""(?!<)([^\s"&;]+)""",
    caseSensitive: false, multiLine: true);

/// A login written into an address, `scheme://user:password@host`.
final RegExp _urlLogin = RegExp(r'([a-z][a-z0-9+.-]*://)[^/\s:@]+:[^/\s@]+(?=@)', caseSensitive: false);

final RegExp _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+');

/// An address inside a home or tunnel network: the private ranges, and what a device gives itself.
bool _isHome(String ip) => switch (ip.split('.').map(int.parse).toList()) {
      [10, ...] || [192, 168, ...] || [169, 254, ...] => true,
      [172, >= 16 && <= 31, ...] => true,
      _ => false,
    };

/// A global, unique local or link-local IPv6 address. Link-local ones are here because many are made from the MAC address.
final RegExp _ipv6 =
    RegExp(r'(?<![0-9A-Fa-f:])(?:[23][0-9A-Fa-f]{3}|fe80|f[cd][0-9A-Fa-f]{2})(?::[0-9A-Fa-f]{0,4}){2,7}', caseSensitive: false);

/// A MAC address with separators, or as twelve digits together, which is how the dynamic DNS client sends it.
final RegExp _mac = RegExp(r'(?<![0-9A-Fa-f])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])'
    r'|(?<![0-9A-Za-z])[0-9A-Fa-f]{12}(?![0-9A-Za-z])');

/// Four numbers and no more, so a firmware version such as 3.0.0.6.102 isn't one.
final RegExp _ipv4 = RegExp(r'(?<![\d.])\d{1,3}(?:\.\d{1,3}){3}(?!\.?\d)');

/// ASUS's dynamic DNS names, for a name the router no longer has set.
final RegExp _asusHost = RegExp(r'[A-Za-z0-9-]+\.asuscomm\.(?:com|cn)', caseSensitive: false);

/// dnsmasq's lease lines end in the name the device gave, which needn't be the one DEVICES shows.
final RegExp _leaseName = RegExp(r'DHCP[A-Z]+\([^)]*\) \S+ \S+ (\S+)');

// ---- what the app's own lines name (ID-1170) ----
//
// A device that has been renamed, had its name cleared or been deleted is named in the logs and nowhere else, and so is
// the mail server. Each is read out of the app's own sentences, in every language a line can be written in, and then
// taken out wherever else it appears.

/// Stand in for a sentence's name and for its other values while the sentence is made into a pattern.
const String _who = '\u0001';
const String _what = '\u0002';

/// What a log line of the app's starts with: the router's tag, or the app log's time, then a split line's part number.
const String _ourLine = r'^(?:[^\r\n]*?cfg-pia-wg(?:\[\d+\])?: |\[[^\]\r\n]*\] )(?:\(\d+/\d+\) )? *';

/// A move's line, `name: from -> to`, which no translated sentence makes: in the router's log it ends in `reassigned`,
/// and in the app's it is indented under the line that counts the changes.
final RegExp _moveLine = RegExp(
    r'^(?:[^\r\n]*?cfg-pia-wg(?:\[\d+\])?: (?:\(\d+/\d+\) )?([^:\r\n]+): [^\r\n]*? -> [^\r\n]*? reassigned'
    r'|\[[^\]\r\n]*\]   ([^:\r\n]+): [^\r\n]*? -> )',
    multiLine: true);

/// The sentences that name a device.
List<String> _nameSentences(AppLocalizations l) => [
      l.devRenamed(_who, _who),
      l.devNameCleared(_who, _who),
      l.devInternetAccess(_who, _what),
      l.deletedRecord(_who),
      l.reservationsRemoved(1, _who),
      l.reservationsRemoved(2, _who),
      for (final n in _pluralCounts) l.reservationsRemoved(n, _who).replaceAll('$n', _what),
      l.reservationsKept(_who),
      l.writtenNotHeldNames(_what, _who),
      l.stoppedOffTailNames(_what, _who),
    ];

/// A device in one of the router's own guard lines, its name before its address (already a label by now).
final RegExp _guardName = RegExp(r'Fail-closed guard(?: on for| removed for|:) ([^\r\n]+?) <lan-\d+>');

/// The sentences that name the mail server.
List<String> _hostSentences(AppLocalizations l) =>
    [l.probeSaid(_who, _what), l.certificateSaid(_who, _what), l.testEmailFailed(_code, _what, _who).replaceAll('$_code', _what)];

/// Stands in for the one sentence value that is a number.
const int _code = 424242;

/// A count for each way a language words one: Arabic goes by the last two digits, Russian by those and the last alone (ID-1261).
const List<int> _pluralCounts = [424200, 424205, 424241, _code];

/// [sentence] as a pattern, its names captured. A sentence that ends in a name is held to the end of its line. Capitals don't
/// count, as a line an older build wrote says "the internet" where this one says "the Internet" (ID-1328).
RegExp _pattern(String sentence) {
  final body = RegExp.escape(sentence).replaceAll(_who, r'([^\r\n]+?)').replaceAll(_what, r'[^\r\n]*?');
  final end = sentence.endsWith(_who) ? r'\r?$' : '';
  return RegExp('$_ourLine$body$end', multiLine: true, caseSensitive: false);
}

/// What the app's lines name, by the sentences [sentences] gives in each language.
Iterable<String> _captured(String text, List<String> Function(AppLocalizations) sentences) sync* {
  for (final locale in AppLocalizations.supportedLocales) {
    for (final sentence in sentences(lookupAppLocalizations(locale))) {
      for (final m in _pattern(sentence).allMatches(text)) {
        for (var i = 1; i <= m.groupCount; i++) {
          yield m.group(i)!;
        }
      }
    }
  }
}

/// A label already put in, and anything a single letter long, is no name.
bool _isName(String name) => name.length > 1 && !name.startsWith('<');

Set<String> _namesInOurLines(String text) => {
      for (final m in _moveLine.allMatches(text)) (m.group(1) ?? m.group(2))!.trim(),
      for (final m in _guardName.allMatches(text)) m.group(1)!.trim(),
      for (final list in _captured(text, _nameSentences))
        for (final name in list.split(', ')) name.trim(),
    }.where(_isName).toSet();

/// The mail server as the router's scripts write it, before a port, a lookup or a failure to reach it.
final RegExp _mailHost = RegExp(r'(?:SMTP (?:probe|certificate) |; |could not reach |Looking up )'
    r'([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+)(?=:\d| resolves to |\s*$| in ordinary DNS for a fault| in ordinary DNS, to record)', multiLine: true);

Set<String> _mailHostsInOurLines(String text) => {
      for (final m in _mailHost.allMatches(text)) m.group(1)!,
      for (final host in _captured(text, _hostSentences)) host.split(':').first.trim(),
    }.where((h) => h.contains('.') && _isName(h)).toSet();

/// A line holding what a mail server's certificate says, which names whoever it was issued to. The router splits a long
/// one, and the later parts don't say what they are.
final RegExp _certificateLine = RegExp(r'SMTP (?:probe|certificate)');
final RegExp _certificateValue = RegExp(r'\b(CN|O|OU|L|ST)( ?= ?)[^,|/\r\n]+');

// ---- a line the router's log splits ----

/// The second and later parts of a split message, with what comes before their text.
final RegExp _laterPart = RegExp(r'^[^\r\n]*?: \((?:[2-9]|\d\d)/\d+\) ');

/// [text] with each split message's parts joined on the first, to be read for names.
String _joined(String text) {
  final out = <String>[];
  for (final line in text.split('\n')) {
    final part = _laterPart.firstMatch(line);
    if (part == null || out.isEmpty) {
      out.add(line);
    } else {
      out.last = '${out.last} ${line.substring(part.end)}';
    }
  }
  return out.join('\n');
}

/// An address that belongs to nobody: loopback, "this network", multicast, a mask.
bool _isNobodys(String ip) {
  final o = ip.split('.').map(int.parse).toList();
  if (o.any((n) => n > 255)) return true; // not an address
  return switch (o) {
    [0 || 127, ...] => true,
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
    ..replace(_spacedCredential, (m) => '${m.group(1)}$_removed')
    ..replace(_urlLogin, (m) => '${m.group(1)}$_removed')
    ..words(secrets, (_) => _removed)
    ..replace(_email, (m) => scrub.label('email', m.group(0)!))
    ..replace(_ipv6, (m) => scrub.label('ip', m.group(0)!))
    ..replace(_mac, (m) => scrub.label('mac', m.group(0)!.replaceAll(RegExp('[:-]'), '')));
  final leases = [for (final m in _leaseName.allMatches(scrub.text)) m.group(1)!];
  scrub.replace(_ipv4, (m) {
    final kind = _isHome(m.group(0)!) ? 'lan' : 'ip';
    return _isNobodys(m.group(0)!) ? null : scrub.label(kind, m.group(0)!);
  });
  final joined = _joined(scrub.text);
  final hosts = {...names.hosts, ..._mailHostsInOurLines(joined)};
  final devices = {...names.devices, ...leases.where((n) => n != '*' && !n.startsWith('<')), ..._namesInOurLines(joined)};
  scrub
    ..certificates()
    ..splitNames(hosts, 'host')
    ..splitNames(devices, 'device')
    ..words(hosts, (h) => scrub.label('host', h))
    ..replace(_asusHost, (m) => scrub.label('host', m.group(0)!))
    ..words(devices, (n) => scrub.label('device', n));
  return (text: scrub.text, count: scrub.count);
}

/// What COPY says it did. [namesRead] is false when the router couldn't be asked for its devices' names.
String copiedLogMessage(int count, {required bool namesRead}) {
  final done = count == 0
      ? currentL10n.copiedClean
      : currentL10n.copiedScrubbed(count);
  return namesRead ? done : currentL10n.copiedNamesUnread(done);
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
    // In any letter case: a DNS name has none, and a firmware line needn't write a name as DEVICES does.
    replace(RegExp('(?<![A-Za-z0-9<])(?:${sorted.map(RegExp.escape).join('|')})(?![A-Za-z0-9])', caseSensitive: false), (m) => by(m.group(0)!));
  }

  /// Takes the owner out of a mail server's certificate, on its line and on each later part of it.
  void certificates() {
    var within = false;
    text = text.split('\n').map((line) {
      within = _certificateLine.hasMatch(line) || (within && _laterPart.hasMatch(line));
      if (!within) return line;
      return line.replaceAllMapped(_certificateValue, (v) {
        count++;
        return '${v.group(1)}${v.group(2)}$_removed';
      });
    }).join('\n');
  }

  /// Replaces both halves of a name the router's log cut between two parts of one message. The number of lines stays.
  void splitNames(Iterable<String> names, String kind) {
    final lines = text.split('\n');
    for (var i = 1; i < lines.length; i++) {
      final part = _laterPart.firstMatch(lines[i]);
      if (part == null) continue;
      final before = lines[i - 1].trimRight();
      final after = lines[i].substring(part.end);
      for (final name in names) {
        final cut = _cutIn(name, before, after);
        if (cut == null) continue;
        final put = label(kind, name);
        final (head, tail) = cut;
        lines[i - 1] = '${before.substring(0, before.length - head)}$put';
        lines[i] = '${part.group(0)}$put${after.substring(tail)}';
        count += 2;
        break;
      }
    }
    text = lines.join('\n');
  }

  /// How much of [name] ends [before] and starts [after], when the two halves make it up.
  (int, int)? _cutIn(String name, String before, String after) {
    for (var at = 1; at < name.length; at++) {
      final head = name.substring(0, at).trimRight();
      final tail = name.substring(at).trimLeft();
      if (before.toLowerCase().endsWith(head.toLowerCase()) && after.toLowerCase().startsWith(tail.toLowerCase())) return (head.length, tail.length);
    }
    return null;
  }

  /// `<kind-N>`, the same N for the same [value], in the order they are met.
  String label(String kind, String value) {
    final seen = _labels.putIfAbsent(kind, () => {});
    return '<$kind-${seen.putIfAbsent(value.toLowerCase(), () => seen.length + 1)}>';
  }
}
