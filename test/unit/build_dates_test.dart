// test/unit/build_dates_test.dart - a build number in README.md or ARCHITECTURE.md carries its date (ID-846).
//
// Andrew, 2026-12-12: a build number alone is hard for a reader to place; its date says when. The date is the build's
// commit date, written `build 564 (2026-11-05)`; README's testing line keeps its own form, `build 609 (11 December 2026)`.
// Code spans and fenced blocks are left alone. Where git's history is here, each date is also checked against the
// build's commit; a shallow checkout, as CI's can be, checks that a date is there.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _files = ['README.md', 'ARCHITECTURE.md'];
// A whole three-digit number: not three digits from inside a date's year.
final _num = RegExp(r'\b\d{3}(?!\d)');
// A run of numbers after "build(s)", a written date allowed after each, so the second of "builds 480 (2026-09-30) to
// 490" is still read.
const _date = r'(?: \((?:\d{4}-\d{2}-\d{2}|\d{1,2} [A-Z][a-z]+ \d{4})\))?';
final _run = RegExp(r'\b(builds?) (\d{3}(?!\d)' + _date + r'(?:(?:,? and |,? or | to |, |-)\d{3}(?!\d)' + _date + r')*)');
final _dated = RegExp(r' \((\d{4}-\d{2}-\d{2}|\d{1,2} [A-Z][a-z]+ \d{4})');

/// Each build number outside code in [text], with its line and the date written after it ('' when none).
List<(int, String, String)> buildNumbers(String text) {
  final out = <(int, String, String)>[];
  var fenced = false;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trimLeft().startsWith('```')) {
      fenced = !fenced;
      continue;
    }
    if (fenced) continue;
    final parts = line.split('`');
    for (var j = 0; j < parts.length; j += 2) {
      for (final run in _run.allMatches(parts[j])) {
        // The numbers start straight after "build " or "builds ".
        final numbersAt = run.start + run.group(1)!.length + 1;
        for (final n in _num.allMatches(run.group(2)!)) {
          final after = parts[j].substring(numbersAt + n.end);
          out.add((i + 1, n.group(0)!, _dated.matchAsPrefix(after)?.group(1) ?? ''));
        }
      }
    }
  }
  return out;
}

/// Build number to its commit date, from git's history; empty when the history isn't here.
Map<String, String> commitDates() {
  final r = Process.runSync('git', ['log', '--all', '--format=%ad %s', '--date=short']);
  if (r.exitCode != 0) return {};
  final out = <String, String>{};
  for (final line in (r.stdout as String).split('\n').reversed) {
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2}) v[\d.]+ build (\d{3}) - ').firstMatch(line);
    if (m != null) out.putIfAbsent(m.group(2)!, () => m.group(1)!);
  }
  return out;
}

void main() {
  test('the rule reads build numbers outside code, each in a list, and its date', () {
    const text = 'Since build 564 (2026-11-05), and builds 480 (2026-09-30) to 490.\n'
        'As at build 609 (11 December 2026). See `build 416` in code.\n```\nbuild 123\n```\n';
    expect(buildNumbers(text), [
      (1, '564', '2026-11-05'),
      (1, '480', '2026-09-30'),
      (1, '490', ''),
      (2, '609', '11 December 2026'),
    ]);
  });

  final commits = commitDates();
  for (final file in _files) {
    test('every build number in $file has its date', () {
      final missing = [
        for (final (line, n, date) in buildNumbers(File(file).readAsStringSync()))
          if (date.isEmpty) '$file:$line build $n',
      ];
      expect(missing, isEmpty, reason: 'write it as build NNN (YYYY-MM-DD), the commit date of that build');
    });

    test("each ISO date in $file is its build's commit date, where git's history is here", () {
      final wrong = [
        for (final (line, n, date) in buildNumbers(File(file).readAsStringSync()))
          if (commits[n] != null && RegExp(r'^\d{4}-').hasMatch(date) && date != commits[n])
            '$file:$line build $n says $date, its commit is ${commits[n]}',
      ];
      expect(wrong, isEmpty);
    }, skip: commits.length < 100 ? 'git history not here (a shallow checkout)' : null);
  }
}
