// ARCHITECTURE section 13.1 gives the app's colours, and `lib/app_colors.dart` is where they live (ID-881).
//
// ID-880 found the section had drifted: WATCHDOG listed as green where the code has blue, VIEW ROUTER WATCHDOG LOG as grey where it has
// orange, and two destinations and the slot colours missing. This test reads both and fails on the next difference: every constant the
// section names beside a hex value must hold that value, the five slot colours must match, and each slot-action verb must name the
// constant the code gives it. The checks run on strings, so the same code is shown to fail on a section with a value changed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kCodeFile = 'lib/app_colors.dart';
const String kDocFile = 'ARCHITECTURE.md';
const String kSectionStart = '### 13.1. The palette';
const String kSectionEnd = '### 13.2.';

/// Every `const kName = Color(0xFFRRGGBB)` in app_colors.dart, and the aliases `const kName = kOther;`, as upper-case hex.
Map<String, String> colourValues(String code) {
  final values = <String, String>{};
  for (final m in RegExp(r'const (k\w+)\s*=\s*Color\(0xFF([0-9A-Fa-f]{6})\)').allMatches(code)) {
    values[m.group(1)!] = m.group(2)!.toUpperCase();
  }
  for (final m in RegExp(r'const (k\w+)\s*=\s*(k\w+);').allMatches(code)) {
    final other = values[m.group(2)!];
    if (other != null) values[m.group(1)!] = other;
  }
  return values;
}

/// The slot number to hex of `kSlotColours`.
Map<String, String> slotValues(String code) {
  final body = RegExp(r'kSlotColours = \{(.*?)\};', dotAll: true).firstMatch(code)!.group(1)!;
  return {for (final m in RegExp(r'(\d):\s*Color\(0xFF([0-9A-Fa-f]{6})\)').allMatches(body)) m.group(1)!: m.group(2)!.toUpperCase()};
}

/// The verb label to constant name of `kSlotActionColours`.
Map<String, String> verbConstants(String code) {
  final body = RegExp(r'kSlotActionColours = \{(.*?)\};', dotAll: true).firstMatch(code)!.group(1)!;
  return {for (final m in RegExp(r"'([A-Z/ ]+)':\s*(k\w+),").allMatches(body)) m.group(1)!: m.group(2)!};
}

/// Section 13.1 of [doc].
String paletteSection(String doc) => doc.substring(doc.indexOf(kSectionStart), doc.indexOf(kSectionEnd));

/// What the section says that the code does not, one sentence each; empty when they agree.
List<String> paletteMismatches(String doc, String code) {
  final section = paletteSection(doc);
  final values = colourValues(code);
  final problems = <String>[];

  // A constant and its hex: a table row, or "`kName` (`#RRGGBB`)" in a sentence.
  final named = RegExp(r'`(k[A-Z]\w+)`(?:[^`\n]*?\|[^`\n]*?|\s*\()`#([0-9A-Fa-f]{6})`');
  for (final m in named.allMatches(section)) {
    final name = m.group(1)!;
    final hex = m.group(2)!.toUpperCase();
    final actual = values[name];
    if (actual == null) {
      problems.add('$name is not in $kCodeFile');
    } else if (actual != hex) {
      problems.add('$name is $hex in $kDocFile and $actual in $kCodeFile');
    }
  }

  final slots = slotValues(code);
  final slotMentions = RegExp(r'wgc(\d)(?: is)? \w+ `#([0-9A-Fa-f]{6})`').allMatches(section).toList();
  for (final m in slotMentions) {
    if (slots[m.group(1)!] != m.group(2)!.toUpperCase()) {
      problems.add('wgc${m.group(1)} is ${m.group(2)!.toUpperCase()} in $kDocFile and ${slots[m.group(1)!]} in $kCodeFile');
    }
  }
  if (slotMentions.length != slots.length) problems.add('$kDocFile lists ${slotMentions.length} slot colours and $kCodeFile has ${slots.length}');

  // "CREATE and CREATE/EDIT `kWatchdogColour` blue, ENABLE `kHighlight` teal, ...": clauses, each naming one constant for its verbs.
  final verbs = verbConstants(code);
  final paragraph = RegExp(r"keyed by the button's label: (.*?)\. A verb keeps").firstMatch(section);
  if (paragraph == null) {
    problems.add('the slot-action verb paragraph of $kDocFile was not found');
  } else {
    final documented = <String, String>{};
    for (final clause in paragraph.group(1)!.split(', ')) {
      final m = RegExp(r'^(.*?) `(k\w+)`').firstMatch(clause);
      if (m == null) continue;
      for (final label in m.group(1)!.split(' and ')) {
        documented[label] = m.group(2)!;
      }
    }
    verbs.forEach((label, constant) {
      if (documented[label] != constant) problems.add('$label is ${documented[label]} in $kDocFile and $constant in $kCodeFile');
    });
  }
  return problems;
}

void main() {
  final code = File(kCodeFile).readAsStringSync();
  final doc = File(kDocFile).readAsStringSync();

  test('every colour section 13.1 names is the one in app_colors.dart', () {
    expect(paletteMismatches(doc, code), isEmpty);
  });

  test('it reads the section: many values, five slots and seven verbs are checked', () {
    final section = paletteSection(doc);
    expect(RegExp(r'`#[0-9A-Fa-f]{6}`').allMatches(section).length, greaterThan(30));
    expect(slotValues(code), hasLength(5));
    expect(verbConstants(code), hasLength(7));
  });

  group('controls: the check fails when the section is wrong', () {
    test('a hex value changed', () {
      final broken = doc.replaceFirst('`kWatchdogColour` | `#699CFC`', '`kWatchdogColour` | `#8BC34A`');
      expect(broken, isNot(doc), reason: 'the row this control changes must exist');
      expect(paletteMismatches(broken, code), contains(contains('kWatchdogColour is 8BC34A')));
    });

    test('a constant that does not exist', () {
      final broken = doc.replaceFirst('`kRouterLogColour` | `#FD932F`', '`kUtilityColour` | `#FD932F`');
      expect(broken, isNot(doc));
      expect(paletteMismatches(broken, code), contains(contains('kUtilityColour is not in')));
    });

    test('a slot colour changed', () {
      final broken = doc.replaceFirst('wgc5 is lime `#BBDC17`', 'wgc5 is lime `#00FF00`');
      expect(broken, isNot(doc));
      expect(paletteMismatches(broken, code), contains(contains('wgc5 is 00FF00')));
    });

    test('a verb given another constant, as VIEW ROUTER WATCHDOG LOG was grey', () {
      final broken = doc.replaceFirst('VIEW ROUTER WATCHDOG LOG `kRouterLogColour`', 'VIEW ROUTER WATCHDOG LOG `kMuted`');
      expect(broken, isNot(doc));
      expect(paletteMismatches(broken, code), contains(contains('VIEW ROUTER WATCHDOG LOG is kMuted')));
    });

    test('a colour changed in the code and not in the document', () {
      final changed = code.replaceFirst('kWatchdogColour = Color(0xFF699CFC)', 'kWatchdogColour = Color(0xFF123456)');
      expect(changed, isNot(code));
      expect(paletteMismatches(doc, changed), contains(contains('kWatchdogColour is 699CFC')));
    });
  });
}
