// test/unit/assigned_not_pinned_test.dart - what a user reads says "assigned" of a device, never "pinned" (ID-1328).
//
// "Pinned" is slang to someone whose first language isn't English, and the eleven translations never used it. This reads the
// app's English, the lines its scripts write to the router's log, and the English guides and store descriptions.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/dns_wording.dart';
import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:flutter_test/flutter_test.dart';

final RegExp _pin = RegExp(r'\b(?:un)?pin(?:s|ned|ning)?\b', caseSensitive: false);

/// "the internet" on its own takes a capital; "the internet connection", "address" and "provider" don't.
final RegExp _internet = RegExp(r'\bthe internet\b(?! (?:connection|address|provider))');

/// The strings that say pin of something other than a device: a DNS server's key.
const _ofSomethingElse = {'dnsSpkiNote'};

/// Lines of the guides that say pinned of the project's own build, and old addresses, which the translations and older
/// copies of the app still link to.
final List<RegExp> _allowed = [
  RegExp(r'Pinned GitHub Action hashes'),
  RegExp(r'Pinned dependencies'),
  RegExp(r'''<a (?:id|name)=["'][^"']*["']></a>'''),
  RegExp(r'\]\(#[^)]*\)'),
];

/// The lines of [text] that match [what], numbered, once what is allowed is taken out.
List<String> _found(String text, RegExp what) => [
      for (final (i, line) in const LineSplitter().convert(text).indexed)
        if (what.hasMatch(_allowed.fold(line, (l, a) => l.replaceAll(a, '')))) '${i + 1}: $line',
    ];

void main() {
  final strings = {
    for (final e in (jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, dynamic>).entries)
      if (!e.key.startsWith('@') && !_ofSomethingElse.contains(e.key)) e.key: (e.value as String).replaceAll(RegExp(r'\{\w+\}'), ''),
  };

  test('no English string of the app or its emails says pinned', () {
    expect(strings, hasLength(greaterThan(900)), reason: 'the strings were read');
    expect([for (final e in strings.entries) if (_pin.hasMatch(e.value)) e.key], isEmpty);
  });

  test('no English string says "the internet" without its capital', () {
    expect([for (final e in strings.entries) if (_internet.hasMatch(e.value)) e.key], isEmpty);
  });

  test("the lines the guard writes to the router's log don't either", () {
    final said = [
      for (final line in const LineSplitter().convert(kGuardScript))
        if (RegExp(r'\b(?:lw_)?say "|GMSG="').hasMatch(line)) line,
    ];
    expect(said, hasLength(greaterThan(5)), reason: 'the log lines were found');
    expect(said.where(_pin.hasMatch), isEmpty);
    expect(DnsWording.stock.watchdogResolverTail, allOf(contains('assigned to a VPN'), isNot(contains('pinned'))));
  });

  for (final guide in ['README.md', 'QUICKSTART.md', 'ROUTER-DNS.md', 'play-store/description.md', 'app-store/description.md']) {
    test('$guide says neither', () {
      final text = File(guide).readAsStringSync();
      expect(text, contains('ssigned'), reason: 'it does talk of assigning');
      expect(_found(text, _pin), isEmpty);
      expect(_found(text, _internet), isEmpty);
    });
  }

  test('control: each would be found', () {
    expect(_found('one\nA pinned device\nUnpin it\nPinned dependencies, and the internet', _pin), ['2: A pinned device', '3: Unpin it']);
    expect(_found('no internet\nthe internet connection\nreach the internet', _internet), ['3: reach the internet']);
  });
}
