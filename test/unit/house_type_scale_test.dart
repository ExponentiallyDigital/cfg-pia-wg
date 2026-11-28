// test/unit/house_type_scale_test.dart - every screen and widget draws text only at the sizes of the house type scale (ID-757).
//
// ARCHITECTURE.md 13.2 gives the scale: 28, 16, 15, 14, 13, 12, 11, 10 and 9, with body text at 13. Found 2026-11-29 by Andrew:
// ROUTER DNS OPTIONS' white text was 14 and its notes 12.5, which no other screen uses. This reads every `fontSize:` in
// `lib/screens/` and `lib/widgets/`, and a size outside the scale is listed here with its reason or it fails.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _scale = {28.0, 16.0, 15.0, 14.0, 13.0, 12.0, 11.0, 10.0, 9.0};

/// Sizes outside the scale that are meant: invisible separators, not text a person reads.
final _exempt = <String, Set<double>>{
  'lib/screens/router_dns_screen.dart': {1.0, 3.0}, // a line break and a comma of 1 and 3 points, so a selection copies as separate lines
};

void main() {
  final files = [
    for (final dir in ['lib/screens', 'lib/widgets'])
      for (final f in Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) f.path.replaceAll(r'\', '/'),
  ]..sort();

  test('the scan reads the screens and the widgets', () => expect(files.length, greaterThan(20)));

  for (final file in files) {
    test('$file draws text only at sizes of the house scale', () {
      final sizes = [for (final m in RegExp(r'fontSize: ([0-9.]+)').allMatches(File(file).readAsStringSync())) double.parse(m.group(1)!)];
      final off = sizes.where((s) => !_scale.contains(s) && !(_exempt[file] ?? const <double>{}).contains(s)).toSet();
      expect(off, isEmpty, reason: '$file uses $off, which ARCHITECTURE.md 13.2 does not have');
    });
  }

  test('ROUTER DNS OPTIONS\' white text, the text of kText, is body text at 13, or 15 for the one opening line', () {
    final src = File('lib/screens/dns_options_screen.dart').readAsStringSync();
    final white = [for (final m in RegExp(r'color: kText, fontSize: ([0-9.]+)').allMatches(src)) double.parse(m.group(1)!)];
    expect(white, isNotEmpty);
    for (final w in white) {
      expect([13.0, 15.0], contains(w), reason: 'white text at $w');
    }
  });
}
