// The command that checks a prototype fails on a breach of each of the five code rules (ID-1254).
//
// On 2026-12-26 a prototype Andrew had approved was over the complexity limit, which only the full run showed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/prototype_rules.dart';

String _lines(int n, String Function(int) line) => [for (var i = 0; i < n; i++) line(i)].join('\n');

void main() {
  final lib = {'lib/a.dart': 'void a() {\n${_lines(12, (i) => '  final v$i = compute$i(x);')}\n}'};
  List<String> breaches(String source, {String path = 'proto/new.dart'}) => prototypeBreaches({path: source}, lib);

  test('clean code has no breach', () {
    expect(breaches('int f(int a) => a > 1 ? 1 : 2;'), isEmpty);
  });

  test('a breach of each rule is named, alone, with its file', () {
    final planted = {
      'complexity': 'void f(bool a) {\n${_lines(16, (i) => '  if (a) g$i();')}\n}',
      'parameters': 'void f(${[for (var i = 0; i < 8; i++) 'int p$i'].join(', ')}) {}',
      'repeated text': "final a = ['two words', 'two words', 'two words'];",
      'nested ternary': 'final a = x ? 1 : y ? 2 : 3;',
      'duplicated code': 'void b() {\n${_lines(12, (i) => '  final v$i = compute$i(x);')}\n}',
    };
    planted.forEach((rule, source) {
      final found = breaches(source);
      expect(found, isNotEmpty, reason: rule);
      expect(found, everyElement(allOf(contains(rule), contains('proto/new.dart'))), reason: rule);
    });
  });

  test('a new version of a file in lib/ is not a copy of the file it replaces', () {
    expect(breaches(lib['lib/a.dart']!, path: 'proto/a.dart'), isEmpty);
    expect(breaches(lib['lib/a.dart']!, path: 'proto/b.dart'), hasLength(greaterThan(0)));
  });

  test('a copy between two files of lib/ is not the prototype\'s', () {
    final twice = {...lib, 'lib/c.dart': lib['lib/a.dart']!};
    expect(prototypeBreaches({'proto/new.dart': 'int one = 1;'}, twice), isEmpty);
  });

  test('CONTEXT.md says to run it before a prototype is shown', () {
    expect(File('.claude/CONTEXT.md').readAsStringSync(), contains('sh scripts/check-prototype.sh'));
  });
}
