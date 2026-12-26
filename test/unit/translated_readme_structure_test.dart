// Each translated README has what the English one has: the same badges and pictures, the same headings and list items, and
// links to the same places (ID-1137). The Chinese one was written with 4 badges where the English shows the whole set, its
// build chain list run into one paragraph without its links, and an extra note at the top, and no test compared them.
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _lines(String path) => File(path).readAsLinesSync();

/// The pictures and badges from the web and the project, by address. A screenshot in the language's own folder counts as the
/// English one it stands for.
List<String> _pictures(List<String> lines, String code) => [
      for (final l in lines)
        for (final m in RegExp(r'(?:<img src="|!\[[^\]]*\]\()([^")\s]+)').allMatches(l)) m[1]!.replaceFirst('images/$code/', 'images/'),
    ]..sort();

/// Each web address linked to, whichever way the link is written.
List<String> _links(List<String> lines) => [
      for (final l in lines)
        for (final m in RegExp(r'(?:href="|\]\()(https?://[^")\s]+)').allMatches(l))
          if (!_idioms.hasMatch(m[1]!)) m[1]!,
    ]..sort();

/// Explanations of English idioms, which a translation that doesn't use the idiom has no place for.
final _idioms = RegExp(r'merriam-webster\.com|wikipedia\.org/wiki/Rosetta_Stone');

/// The level of each heading and the indent of each list item, in order, outside fenced blocks.
List<String> _shape(List<String> lines) {
  final shape = <String>[];
  var fenced = false;
  for (final l in lines) {
    if (l.trimLeft().startsWith('```')) fenced = !fenced;
    if (fenced) continue;
    final heading = RegExp(r'^(#+) ').firstMatch(l);
    final item = RegExp(r'^(\s*)(?:[-*]|\d+\.) ').firstMatch(l);
    if (heading != null) shape.add(heading[1]!);
    if (item != null) shape.add('item at ${item[1]!.length}');
  }
  return shape;
}

void main() {
  final english = _lines('README.md');

  for (final code in kAppLanguages.keys.where((c) => c != 'en')) {
    final path = 'README.$code.md';
    group(path, () {
      test('shows the pictures and badges the English one does', () {
        expect(_pictures(_lines(path), code), _pictures(english, code));
      });

      test('has the headings and list items the English one does', () {
        final got = _shape(_lines(path)), want = _shape(english);
        final differs = Iterable<int>.generate(want.length).where((i) => i >= got.length || got[i] != want[i]);
        expect(differs, isEmpty, reason: differs.isEmpty ? '' : 'first difference at entry ${differs.first} of ${want.length}');
        expect(got.length, want.length);
      });

      test('links to what the English one links to', () {
        final got = _links(_lines(path)).toSet(), want = _links(english).toSet();
        expect(want.difference(got), isEmpty, reason: 'in the English one only');
      });
    });
  }
}
