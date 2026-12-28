// No text is stored outside a function in the language it was first read in (ID-1292).
//
// A variable of a file or a class is filled once, so `String _kCancel = currentL10n.buttonCancel;` kept CANCEL in Russian after the
// app was changed to English, until it was restarted. A getter (`String get _kCancel => ...`) reads it each time.

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whether a piece of code reads one of [names] when it runs. What is inside a function it only holds is read later.
class _Reads extends RecursiveAstVisitor<void> {
  _Reads(this.names);
  final Set<String> names;
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) => found |= names.contains(node.name);

  @override
  void visitFunctionExpression(FunctionExpression node) {}
}

bool _reads(AstNode? code, Set<String> names) {
  if (code == null) return false;
  final v = _Reads(names);
  code.accept(v);
  return v.found;
}

/// The file and class variables of [files], by path, whose value is text in the app's language, read directly or through a getter
/// or function of a file.
List<String> storedTexts(Map<String, String> files) {
  final units = {for (final e in files.entries) e.key: parseString(content: e.value, throwIfDiagnostics: false).unit};
  final functions = [for (final u in units.values) ...u.declarations.whereType<FunctionDeclaration>()];
  final names = {'currentL10n'};
  for (var before = 0; before != names.length;) {
    before = names.length;
    names.addAll([for (final f in functions) if (_reads(f.functionExpression.body, names)) f.name.lexeme]);
  }
  final found = <String>[];
  for (final MapEntry(key: path, value: unit) in units.entries) {
    unit.accept(_Stored((v) {
      if (_reads(v.initializer, names)) found.add('$path: ${v.name.lexeme}');
    }));
  }
  return found;
}

class _Stored extends RecursiveAstVisitor<void> {
  _Stored(this.each);
  final void Function(VariableDeclaration) each;

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) => node.variables.variables.forEach(each);

  @override
  void visitFieldDeclaration(FieldDeclaration node) => node.fields.variables.forEach(each);
}

void main() {
  test('no text of the app is stored in the language it was first read in', () {
    final files = {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !f.path.replaceAll('\\', '/').contains('/generated/')) f.path.replaceAll('\\', '/'): f.readAsStringSync(),
    };
    expect(files.length, greaterThan(80), reason: 'the files were found');
    expect(storedTexts(files), isEmpty, reason: 'make each a getter: `String get name => currentL10n...;`');
  });

  test('it finds one that is planted, directly, through a getter and in a class, and leaves what is read each time', () {
    expect(
      storedTexts({
        'a.dart': 'String a = currentL10n.x;\nString get b => currentL10n.x;\nString c(int n) { return b; }\nfinal ok = () => currentL10n.x;',
        'b.dart': "final d = 'x \${c(1)}';\nclass K { static final e = b; final f = currentL10n.x; String get g => currentL10n.x; void h() { final i = currentL10n.x; } }\nconst j = 1;",
      }),
      ['a.dart: a', 'b.dart: d', 'b.dart: e', 'b.dart: f'],
    );
  });
}
