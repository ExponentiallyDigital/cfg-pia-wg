// No function or method in lib/ takes more than SonarCloud's seven parameters (dart:S107, ID-862).
//
// CLAUDE.md asked for this to be checked by hand before every commit that changes Dart. On 2026-12-12 build 609's
// buildWidgetStatus gained an eighth, defaultSlot (ID-844), and SonarCloud found it on release PR #103, which made
// the release another build. A rule broken by hand moves up a rung (CONTEXT.md 1.1), to this test. Constructors are
// left out, as SonarCloud leaves them out: AppButton's has eleven and it has never been flagged.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// SonarCloud's limit for dart:S107.
const int kParameterLimit = 7;

class _Counter extends RecursiveAstVisitor<void> {
  _Counter(this.path, this.lineOf);
  final String path;
  final int Function(int offset) lineOf;
  final List<String> over = [];

  void _check(String name, FormalParameterList? params, int offset) {
    final n = params?.parameters.length ?? 0;
    if (n > kParameterLimit) over.add('$path:${lineOf(offset)} $name has $n parameters');
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _check(node.name.lexeme, node.functionExpression.parameters, node.offset);
    super.visitFunctionDeclaration(node);
  }

  /// SonarCloud leaves `copyWith` out too: on 2026-12-12 its API listed no dart:S107 issue for this project, open or
  /// resolved, though `WatchdogConfig.copyWith` (router_watchdog.dart) has sixteen, while it flagged buildWidgetStatus's
  /// eight named parameters on PR #103. Measured, not documented, so a copyWith over the limit is worth a second look.
  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.name.lexeme != 'copyWith') _check(node.name.lexeme, node.parameters, node.offset);
    super.visitMethodDeclaration(node);
  }
}

/// Each function or method in [source] over the limit, as `path:line name has N parameters`.
List<String> overTheLimit(String path, String source) {
  final unit = parseString(content: source, path: path, throwIfDiagnostics: false).unit;
  final counter = _Counter(path, (o) => unit.lineInfo.getLocation(o).lineNumber);
  unit.accept(counter);
  return counter.over;
}

void main() {
  group('the check itself', () {
    String params(int n) => [for (var i = 0; i < n; i++) 'int p$i'].join(', ');

    test('a function or method with eight parameters, named ones counted, fails', () {
      expect(overTheLimit('a.dart', 'void f(${params(8)}) {}'), hasLength(1));
      expect(overTheLimit('a.dart', 'void f(int a, {${params(7)}}) {}'), hasLength(1));
      expect(overTheLimit('a.dart', 'class C { void m(${params(8)}) {} }'), hasLength(1));
    });

    test('seven pass, and a constructor and a copyWith are not counted, as SonarCloud does not count them', () {
      expect(overTheLimit('a.dart', 'void f(${params(7)}) {}'), isEmpty);
      expect(overTheLimit('a.dart', 'class C { C(${params(9)}); }'), isEmpty);
      expect(overTheLimit('a.dart', 'class C { C copyWith({${params(9).replaceAll('int ', 'int? ')}}) => this; }'), isEmpty);
    });
  });

  test('no function or method in lib/ has more than $kParameterLimit parameters', () {
    final over = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
        ...overTheLimit(f.path.replaceAll(r'\', '/'), f.readAsStringSync()),
    ];
    expect(over, isEmpty, reason: 'Group related parameters into a record or class, as buildWidgetStatus does with live (ID-862).');
  });
}
