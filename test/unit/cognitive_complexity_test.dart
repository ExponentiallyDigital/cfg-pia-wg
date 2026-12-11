// test/unit/cognitive_complexity_test.dart - no function in lib/ goes over SonarCloud's cognitive complexity
// limit of 15 (dart:S3776), and the scorer behind that still gives SonarCloud's own scores (ID-819).
//
// Over 15 cost a release build nine times from 2026-11-01 to 2026-12-03 (ID-500, ID-593, ID-615, ID-671,
// ID-713, ID-760, ID-761, ID-798, ID-818), while the rule was a sentence in CLAUDE.md and a commit step:
// SonarCloud sees code only once it is pushed. This runs in the full `flutter test` the commit hook requires.
//
// test/fixtures/cognitive_complexity/ holds the 15 functions SonarCloud flagged on release pull requests #79
// to #99, each as it was in the commit SonarCloud scored, with SonarCloud's score in manifest.json. The
// scorer must give every one the same score, or the check below can't be trusted.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/cognitive_complexity.dart';

const String _fixtures = 'test/fixtures/cognitive_complexity';

int _score(String source) => scoreSource(source).single.score;

void main() {
  test('every function in lib/ is within SonarCloud\'s limit of $kComplexityLimit', () {
    final over = <String>[];
    scoreDirectory('lib').forEach((path, scores) {
      for (final s in overLimit(scores)) {
        over.add('$path:${s.line} ${s.name} scores ${s.score}');
      }
    });
    expect(over, isEmpty,
        reason: 'SonarCloud would fail the release pull request on these. Split each into smaller functions, '
            'then check with `dart run tool/cognitive_complexity.dart`.');
  });

  group('the scorer gives SonarCloud\'s own score', () {
    final manifest = jsonDecode(File('$_fixtures/manifest.json').readAsStringSync()) as List;

    test('for all 15 functions it flagged on release pull requests', () {
      expect(manifest, hasLength(15));
    });

    for (final entry in manifest.cast<Map<String, dynamic>>()) {
      test('${entry['function']}, ${entry['sonarcloud']} on PR #${entry['pullRequest']} at ${entry['commit']}', () {
        final source = File('$_fixtures/${entry['file']}').readAsStringSync();
        expect(_score(source), entry['sonarcloud']);
      });
    }
  });

  group('the counting', () {
    test('a function over the limit is reported, and one at it is not', () {
      final source = File('$_fixtures/99-parseMeshClientlist.dart.txt').readAsStringSync();
      expect(overLimit(scoreSource(source)).single.name, 'parseMeshClientlist');
      expect(overLimit(scoreSource('void f(bool a) { if (a) {} }')), isEmpty);
    });

    test('an if gains a point for each level it is nested in; else if and else gain one each, flat', () {
      expect(_score('void f(bool a, bool b) { if (a) { if (b) {} } }'), 3);
      expect(_score('void f(int a) { if (a == 1) {} else if (a == 2) {} else {} }'), 3);
    });

    test('a run of like logical operators is one point, and each change of operator another', () {
      expect(_score('bool f(bool a, bool b, bool c) => a && b && c;'), 1);
      expect(_score('bool f(bool a, bool b, bool c) => a && b || c;'), 2);
      expect(_score('bool f(bool a, bool b, bool c) => a && (b && c);'), 1);
    });

    test('a closure nests what is inside it, and its score is its function\'s', () {
      expect(_score('void f(List<int> l) { l.forEach((x) { if (x > 0) {} }); }'), 2);
    });

    test("Dart's collection if and for count as if and for", () {
      expect(_score('List<int> f(bool a, List<int> l) => [if (a) 1, for (final x in l) if (x > 0) x];'), 4);
    });
  });
}
