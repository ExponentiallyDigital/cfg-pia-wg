// Every text field turns off suggestions, autocorrect and, on Android, keyboard learning, as README and the store
// listings say (ID-1157: router address, user name, DNS, region and five other fields set no suggestion or autocorrect
// flag).
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

const _fields = {'TextField', 'TextFormField'};
const _flags = ['autocorrect: false', 'enableSuggestions: false', 'enableIMEPersonalizedLearning: false'];

class _Fields extends RecursiveAstVisitor<void> {
  /// One entry per field: the flags it does not set.
  final found = <List<String>>[];

  void _check(String name, ArgumentList args) {
    if (!_fields.contains(name)) return;
    final set = {for (final a in args.arguments) a.toSource()};
    found.add([for (final f in _flags) if (!set.contains(f)) f]);
  }

  // Unresolved source reads `TextField(...)` as a method call, and `const TextField(...)` as a creation.
  @override
  void visitMethodInvocation(MethodInvocation node) {
    _check(node.methodName.name, node.argumentList);
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _check(node.constructorName.toSource(), node.argumentList);
    super.visitInstanceCreationExpression(node);
  }
}

List<List<String>> fieldsIn(String code) {
  final v = _Fields();
  parseString(content: code, throwIfDiagnostics: false).unit.accept(v);
  return v.found;
}

void main() {
  test('a field that leaves a flag out is found', () {
    expect(fieldsIn('final a = TextField(autocorrect: false, enableSuggestions: false);'), [
      ['enableIMEPersonalizedLearning: false'],
    ]);
  });

  test('every text field in the app keeps suggestions, autocorrect and keyboard learning off', () {
    var count = 0;
    final short = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final missing in fieldsIn(f.readAsStringSync())) {
        count++;
        if (missing.isNotEmpty) short.add('${f.path.replaceAll('\\', '/')}: ${missing.join(', ')}');
      }
    }
    expect(count, greaterThan(10), reason: 'the fields were found');
    expect(short, isEmpty);
  });
}
