// No code in lib/ is duplicated (ID-859).
//
// SonarCloud counts duplication as a measure, not an issue, and every check before a commit and a merge read only its
// issues, so 62 duplicated lines in SETTINGS and DNS reached main unseen (ID-853, 2026-12-12). This finds what its
// copy-paste detector found there: the same run of meaningful lines in two places. Blank lines, comments, imports and
// lines of brackets alone don't count, and whitespace is ignored, so a reformatted copy is still a copy.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// How many meaningful lines in a row make a copy. SonarCloud's blocks in ID-853 were 14 to 16 lines with these in.
const int kWindow = 10;

/// A line that says nothing on its own: brackets, punctuation, `else`, `return;`, an annotation.
final RegExp _trivial = RegExp(r'^([\[\](){},;:]|=>|\.\.|else|try|return;|break;|continue;|@override|const|final|\s)*$');

/// The lines of [source] that carry meaning, each with its 1-based line number, whitespace taken out.
List<(int, String)> meaningfulLines(String source) {
  final out = <(int, String)>[];
  var inBlockComment = false;
  for (final (i, raw) in source.split(RegExp(r'\r?\n')).indexed) {
    var l = raw.trim();
    if (inBlockComment) {
      if (l.contains('*/')) inBlockComment = false;
      continue;
    }
    if (l.startsWith('/*')) {
      inBlockComment = !l.contains('*/');
      continue;
    }
    if (l.isEmpty || l.startsWith('//') || l.startsWith('import ') || l.startsWith('export ') || l.startsWith('part ')) continue;
    l = l.replaceAll(RegExp(r'\s+'), '');
    if (_trivial.hasMatch(l)) continue;
    out.add((i + 1, l));
  }
  return out;
}

/// Each run of [kWindow] meaningful lines found in more than one place: its first lines, as `file:line`, joined.
List<String> duplicates(Map<String, String> files) {
  final seen = <String, List<(String, int, int)>>{};
  for (final MapEntry(key: path, value: src) in files.entries) {
    final lines = meaningfulLines(src);
    for (var i = 0; i + kWindow <= lines.length; i++) {
      final key = [for (var j = i; j < i + kWindow; j++) lines[j].$2].join('\n');
      (seen[key] ??= []).add((path, i, lines[i].$1));
    }
  }
  final out = <String>{};
  for (final places in seen.values) {
    // Two windows in one file that overlap are the same lines, not a copy.
    final distinct = <(String, int, int)>[];
    for (final p in places) {
      if (!distinct.any((d) => d.$1 == p.$1 && (d.$2 - p.$2).abs() < kWindow)) distinct.add(p);
    }
    if (distinct.length > 1) out.add(distinct.map((d) => '${d.$1}:${d.$3}').join(' = '));
  }
  // Overlapping windows of one copy report the same block many times: keep the first of each run.
  final sorted = out.toList()..sort();
  return sorted;
}

void main() {
  group('the check itself', () {
    String block(String tag) => [for (var i = 0; i < kWindow; i++) 'final v$i = compute$i($tag);'].join('\n');

    test('the same ten lines in two files are found, whatever the spacing', () {
      final a = block('x');
      final b = block('x').replaceAll(' = ', '   =   ');
      expect(duplicates({'a.dart': a, 'b.dart': b}), isNotEmpty);
    });

    test('blank lines, comments, imports and brackets do not make a copy', () {
      final filler = [for (var i = 0; i < 30; i++) i.isEven ? '}' : '// note $i'].join('\n');
      expect(duplicates({'a.dart': "import 'x.dart';\n$filler", 'b.dart': "import 'x.dart';\n$filler"}), isEmpty);
    });

    test('different code, and nine lines alike, pass', () {
      expect(duplicates({'a.dart': block('x'), 'b.dart': block('y')}), isEmpty);
      final nine = [for (var i = 0; i < kWindow - 1; i++) 'final v$i = compute$i(x);'].join('\n');
      expect(duplicates({'a.dart': '$nine\nfinal a = 1;', 'b.dart': '$nine\nfinal b = 2;'}), isEmpty);
    });
  });

  test('lib/ has no run of ten meaningful lines in two places', () {
    final files = {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
        f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
    };
    final found = duplicates(files);
    expect(found, isEmpty, reason: 'Move the shared code into one function or widget (ID-853 did, for SETTINGS and DNS):\n${found.join('\n')}');
  });
}
