// tool/cognitive_complexity.dart - scores each function in lib/ for cognitive complexity, as SonarCloud's
// rule dart:S3776 does, so a function over its limit of 15 is found before a commit rather than on the release
// pull request (ID-819).
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// Run: `dart run tool/cognitive_complexity.dart` lists every function over the limit, `--all` every score.
//
// The counting is SonarSource's ("Cognitive Complexity", G. Ann Campbell):
//   - +1, and +1 for each level of nesting it sits in: if, ternary, switch, each loop, catch.
//   - +1 with no nesting increment: else if, else, a break or continue to a label, and each run of like
//     logical operators (`a && b && c` is 1, `a && b || c` is 2).
//   - Nesting goes up inside those structures' bodies and inside a closure or local function, which add
//     nothing themselves. A closure's score belongs to the function it is written in.
// Dart's collection `if` and `for` count as `if` and `for`. Whether this matches SonarCloud is not assumed:
// test/unit/cognitive_complexity_test.dart holds the 15 functions SonarCloud scored on release pull requests
// #79 to #99, each as it was when scored, and requires the same score for every one.

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// SonarCloud's limit for dart:S3776.
const int kComplexityLimit = 15;

/// One function's score, and where it starts.
class FunctionScore {
  const FunctionScore(this.name, this.line, this.score, this.source);

  /// `Class.method`, or the function's own name at the top level.
  final String name;

  /// The line of its name, where SonarCloud puts the issue.
  final int line;
  final int score;

  /// The function's own text, from its first token to its last.
  final String source;

  @override
  String toString() => '$name (line $line): $score';
}

/// Every function, method, constructor, getter and setter in [source], scored.
List<FunctionScore> scoreSource(String source) {
  final result = parseString(content: source, throwIfDiagnostics: false);
  final collector = _Collector(result.lineInfo, source);
  result.unit.accept(collector);
  return collector.scores;
}

/// The functions in [scores] over [kComplexityLimit].
List<FunctionScore> overLimit(List<FunctionScore> scores) => [for (final s in scores) if (s.score > kComplexityLimit) s];

class _Collector extends RecursiveAstVisitor<void> {
  _Collector(this._lines, this._source);

  final LineInfo _lines;
  final String _source;
  final scores = <FunctionScore>[];
  String? _owner;

  void _add(String name, Token at, AstNode node) {
    final scorer = _Scorer();
    node.accept(scorer);
    final full = _owner == null ? name : '$_owner.$name';
    scores.add(FunctionScore(full, _lines.getLocation(at.offset).lineNumber, scorer.score,
        _source.substring(node.offset, node.end)));
  }

  void _inside(String owner, void Function() visit) {
    final before = _owner;
    _owner = owner;
    visit();
    _owner = before;
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) => _inside(node.namePart.typeName.lexeme, () => super.visitClassDeclaration(node));

  @override
  void visitMixinDeclaration(MixinDeclaration node) => _inside(node.name.lexeme, () => super.visitMixinDeclaration(node));

  @override
  void visitEnumDeclaration(EnumDeclaration node) => _inside(node.namePart.typeName.lexeme, () => super.visitEnumDeclaration(node));

  @override
  void visitExtensionDeclaration(ExtensionDeclaration node) =>
      _inside(node.name?.lexeme ?? 'extension', () => super.visitExtensionDeclaration(node));

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) => _add(node.name.lexeme, node.name, node);

  @override
  void visitMethodDeclaration(MethodDeclaration node) => _add(node.name.lexeme, node.name, node);

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _add(node.name?.lexeme ?? 'new', node.name ?? node.typeName!.beginToken, node);
  }
}

class _Scorer extends RecursiveAstVisitor<void> {
  int score = 0;
  int _nesting = 0;

  // The function being scored is visited at nesting 0; anything nested in it goes one deeper.
  bool _started = false;

  void _nested(AstNode? node) {
    if (node == null) return;
    _nesting++;
    node.accept(this);
    _nesting--;
  }

  void _structure() => score += 1 + _nesting;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!_started) {
      _started = true;
      super.visitFunctionExpression(node);
      return;
    }
    _nested(node.body);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (!_started) {
      _started = true;
      node.functionExpression.body.accept(this);
      return;
    }
    _nested(node.functionExpression.body);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _started = true;
    node.body.accept(this);
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _started = true;
    node.initializers.accept(this);
    node.body.accept(this);
  }

  @override
  void visitIfStatement(IfStatement node) => _ifStatement(node, elseIf: false);

  void _ifStatement(IfStatement node, {required bool elseIf}) {
    score += elseIf ? 1 : 1 + _nesting;
    node.expression.accept(this);
    node.caseClause?.accept(this);
    _nested(node.thenStatement);
    final otherwise = node.elseStatement;
    if (otherwise is IfStatement) {
      _ifStatement(otherwise, elseIf: true);
    } else if (otherwise != null) {
      score += 1;
      _nested(otherwise);
    }
  }

  @override
  void visitIfElement(IfElement node) => _ifElement(node, elseIf: false);

  void _ifElement(IfElement node, {required bool elseIf}) {
    score += elseIf ? 1 : 1 + _nesting;
    node.expression.accept(this);
    node.caseClause?.accept(this);
    _nested(node.thenElement);
    final otherwise = node.elseElement;
    if (otherwise is IfElement) {
      _ifElement(otherwise, elseIf: true);
    } else if (otherwise != null) {
      score += 1;
      _nested(otherwise);
    }
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    _structure();
    node.condition.accept(this);
    _nested(node.thenExpression);
    _nested(node.elseExpression);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    _structure();
    node.expression.accept(this);
    _nesting++;
    node.members.accept(this);
    _nesting--;
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    _structure();
    node.expression.accept(this);
    _nesting++;
    node.cases.accept(this);
    _nesting--;
  }

  @override
  void visitForStatement(ForStatement node) {
    _structure();
    node.forLoopParts.accept(this);
    _nested(node.body);
  }

  @override
  void visitForElement(ForElement node) {
    _structure();
    node.forLoopParts.accept(this);
    _nested(node.body);
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    _structure();
    node.condition.accept(this);
    _nested(node.body);
  }

  @override
  void visitDoStatement(DoStatement node) {
    _structure();
    _nested(node.body);
    node.condition.accept(this);
  }

  @override
  void visitCatchClause(CatchClause node) {
    _structure();
    _nested(node.body);
  }

  @override
  void visitBreakStatement(BreakStatement node) {
    if (node.label != null) score++;
  }

  @override
  void visitContinueStatement(ContinueStatement node) {
    if (node.label != null) score++;
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (_isLogical(node) && !_isLogical(_parentSkippingParens(node))) {
      final ops = <TokenType>[];
      _operators(node, ops);
      for (var i = 0; i < ops.length; i++) {
        if (i == 0 || ops[i] != ops[i - 1]) score++;
      }
    }
    super.visitBinaryExpression(node);
  }

  static bool _isLogical(AstNode? node) =>
      node is BinaryExpression &&
      (node.operator.type == TokenType.AMPERSAND_AMPERSAND || node.operator.type == TokenType.BAR_BAR);

  static AstNode? _parentSkippingParens(AstNode node) {
    var parent = node.parent;
    while (parent is ParenthesizedExpression) {
      parent = parent.parent;
    }
    return parent;
  }

  /// The logical operators of the expression [node] heads, in the order they are written, through parentheses.
  static void _operators(Expression node, List<TokenType> ops) {
    final inner = node is ParenthesizedExpression ? node.unParenthesized : node;
    if (!_isLogical(inner)) return;
    final binary = inner as BinaryExpression;
    _operators(binary.leftOperand, ops);
    ops.add(binary.operator.type);
    _operators(binary.rightOperand, ops);
  }
}

/// Every Dart file under [dir], scored, by path.
Map<String, List<FunctionScore>> scoreDirectory(String dir) {
  final out = <String, List<FunctionScore>>{};
  final files = Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    out[f.path.replaceAll(r'\', '/')] = scoreSource(f.readAsStringSync());
  }
  return out;
}

void main(List<String> args) {
  final all = args.contains('--all');
  var over = 0;
  scoreDirectory('lib').forEach((path, scores) {
    for (final s in scores) {
      if (s.score > kComplexityLimit) over++;
      if (all || s.score > kComplexityLimit) stdout.writeln('$path:${s.line} ${s.name} ${s.score}');
    }
  });
  stdout.writeln('$over function(s) over $kComplexityLimit');
  if (over > 0) exitCode = 1;
}
