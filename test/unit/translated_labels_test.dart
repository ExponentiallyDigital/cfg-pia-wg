// A translated document names a button or a screen in the app's own words (ID-1059). On 2026-12-23 the Spanish README
// named six buttons the Spanish app doesn't have.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Bold or code text in capitals that is not the app's: colours in a picture of the router's page.
const Set<String> _notTheApps = {'AZULES', 'MORADA'};

final _named = RegExp(r'\*\*([^*\n]+)\*\*|`([^`\n]+)`');
final _capitals = RegExp(r'^[A-ZÀ-ÖØ-ÞА-ЯЁ0-9 /()&\-]{3,}$');

/// The names in capitals that [text] gives and no string of [strings] holds.
List<String> namesNotInApp(String text, Iterable<String> strings) {
  final all = strings.map((s) => s.toUpperCase()).join('\n');
  return [
    for (final name in {for (final m in _named.allMatches(text)) m.group(1) ?? m.group(2)!})
      if (_capitals.hasMatch(name) && !_notTheApps.contains(name) && !all.contains(name)) name,
  ];
}

void main() {
  test('a name the app does not have is found', () {
    expect(namesNotInApp('Toca **GUARDAR** y **OLVIDAR LA IP**.', ['GUARDAR', 'OLVIDAR IP']), ['OLVIDAR LA IP']);
  });

  for (final language in ['de', 'es', 'it', 'nl', 'pt', 'ru']) {
    test('the $language documents name buttons and screens as the app does', () {
      final arb = jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map<String, dynamic>;
      final strings = [for (final e in arb.entries) if (!e.key.startsWith('@')) e.value as String];
      for (final doc in ['README.$language.md', 'QUICKSTART.$language.md']) {
        expect(namesNotInApp(File(doc).readAsStringSync(), strings), isEmpty, reason: doc);
      }
    });
  }
}
