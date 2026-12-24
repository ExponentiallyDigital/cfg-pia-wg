// No string literal in a lib/ file is used three or more times, as SonarCloud counts it (dart:S1192, ID-864).
//
// CLAUDE.md asked for this to be checked by hand before every commit that changes Dart, the way the parameter limit was
// until build 609's release PR found an eighth parameter (ID-862). A hand check that failed once moves up a rung
// (CONTEXT.md 1.1), so this one is a test before it reaches a PR.
//
// SonarCloud's rule page gives only the threshold, 3, and its scope, main code. What it counts was measured on
// 2026-12-13 against today's lib/: the six literals it has flagged on this project (all later marked false positive)
// are found here with SonarCloud's own counts, and of the 40-odd other repeats it left alone, every one is a single
// word of letters, digits and underscores (up to MULTIFILTER_MACFILTER_DAYTIME_V2, 32 characters) or three characters
// long (`\s+`, `---`). The shortest it flagged is `date +%s`, 8, so somewhere from 4 to 8 is its cut-off; this test
// takes 4, the strict end. Imports, exports, parts and annotations are left out, and interpolated strings are not
// counted; both are inferred, as nothing in lib/ separates them.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// SonarCloud's threshold for dart:S1192.
const int kLiteralThreshold = 3;

/// The shortest literal counted: the strict end of what was measured.
const int kShortestCounted = 4;

final RegExp _oneWord = RegExp(r'^\w*$');

/// Literals SonarCloud flagged and that are marked false positive there: shell commands written out where they run.
const Set<String> kMarkedFalsePositive = {
  'lib/device_assignment_service.dart nvram commit',
  'lib/router_slot_service.dart nvram commit',
  'lib/router_slot_service.dart nvram get vpnc_clientlist',
  'lib/router_slot_service.dart nvram get vpnc_max_conn',
  'lib/router_slot_service.dart date +%s',
  'lib/router_watchdog.dart nvram commit',
};

class _Collect extends RecursiveAstVisitor<void> {
  final Map<String, int> counts = {};

  @override
  void visitImportDirective(ImportDirective node) {}

  @override
  void visitExportDirective(ExportDirective node) {}

  @override
  void visitPartDirective(PartDirective node) {}

  @override
  void visitAnnotation(Annotation node) {}

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    final v = node.value;
    if (v.length >= kShortestCounted && !_oneWord.hasMatch(v)) counts[v] = (counts[v] ?? 0) + 1;
  }
}

/// Each literal in [source] used [kLiteralThreshold] or more times, as `path literal` with its count.
Map<String, int> repeatedLiterals(String path, String source) {
  final c = _Collect();
  parseString(content: source, path: path, throwIfDiagnostics: false).unit.accept(c);
  return {
    for (final e in c.counts.entries)
      if (e.value >= kLiteralThreshold) '$path ${e.key}': e.value,
  };
}

/// The Dart under lib/ that is committed, which is what SonarCloud reads: not the generated translations.
Iterable<File> _committedDart() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart') && !f.path.replaceAll(r'\', '/').contains('l10n/generated/'));

void main() {
  group('the check itself', () {
    test('a literal with a space or a symbol used three times fails, twice passes', () {
      expect(repeatedLiterals('a.dart', "var a = ['nvram commit', 'nvram commit', 'nvram commit'];"), {'a.dart nvram commit': 3});
      expect(repeatedLiterals('a.dart', "var a = ['a-b-c', 'a-b-c', 'a-b-c'];"), hasLength(1));
      expect(repeatedLiterals('a.dart', "var a = ['nvram commit', 'nvram commit'];"), isEmpty);
    });

    test('one word, a short literal, an import and an annotation are not counted, as SonarCloud does not count them', () {
      expect(repeatedLiterals('a.dart', "var a = ['MULTIFILTER_ALL', 'MULTIFILTER_ALL', 'MULTIFILTER_ALL'];"), isEmpty);
      expect(repeatedLiterals('a.dart', r"var a = ['\s+', '\s+', '\s+'];"), isEmpty);
      const imports = "import 'a b.dart';\nimport 'a b.dart';\n@Deprecated('a b c')\n@Deprecated('a b c')\nvar a = 'a b.dart';";
      expect(repeatedLiterals('a.dart', imports), isEmpty);
    });
  });

  test('no literal in a lib/ file is used $kLiteralThreshold or more times', () {
    final found = <String, int>{};
    for (final f in _committedDart()) {
      found.addAll(repeatedLiterals(f.path.replaceAll(r'\', '/'), f.readAsStringSync()));
    }
    final over = {
      for (final e in found.entries)
        if (!kMarkedFalsePositive.contains(e.key)) e.key: e.value,
    };
    expect(over, isEmpty, reason: 'Give the literal a name, a const at the top of the file, and use that (ID-864).');
  });

  test('each literal marked false positive is still there, or its line goes', () {
    final found = <String>{};
    for (final f in _committedDart()) {
      found.addAll(repeatedLiterals(f.path.replaceAll(r'\', '/'), f.readAsStringSync()).keys);
    }
    expect(kMarkedFalsePositive.difference(found), isEmpty);
  });
}
