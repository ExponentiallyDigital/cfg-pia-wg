// The five code rules, run on a prototype's files before it is shown for approval (ID-1254).
//
// Each rule is the function its own test in test/unit/ uses on lib/, so a prototype that passes here passes there.
// `sh scripts/check-prototype.sh FILE...` runs [main]; test/unit/prototype_rules_test.dart plants a breach of each rule.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/cognitive_complexity.dart' show kComplexityLimit, overLimit, scoreSource;
import '../unit/duplicated_code_test.dart' show duplicates;
import '../unit/no_nested_ternary_test.dart' show nestedTernaryLines;
import '../unit/parameter_count_test.dart' show overTheLimit;
import '../unit/string_literal_test.dart' show kMarkedFalsePositive, repeatedLiterals;

/// The variable the script passes the prototype's files in, one on each line.
const String kPrototypeFiles = 'PROTOTYPE_FILES';

String _name(String path) => path.split('/').last;

/// Every breach of the five rules in [prototype], a map of path to source. A file with the name of one in [lib] is a new
/// version of it, so it takes that file's place: it isn't a copy of what it replaces. A copy is reported only when the
/// prototype is one side of it.
List<String> prototypeBreaches(Map<String, String> prototype, Map<String, String> lib) {
  final placed = {for (final e in prototype.entries) _placeOf(e.key, lib): e.value};
  final out = <String>[];
  placed.forEach((path, source) {
    for (final s in overLimit(scoreSource(source))) {
      out.add('$path:${s.line} complexity: ${s.name} scores ${s.score}, over $kComplexityLimit');
    }
    out.addAll([for (final o in overTheLimit(path, source)) 'parameters: $o']);
    repeatedLiterals(path, source).forEach((key, n) {
      if (!kMarkedFalsePositive.contains(key)) out.add('repeated text, $n times: $key');
    });
    out.addAll([for (final line in nestedTernaryLines(source)) '$path:$line nested ternary']);
  });
  for (final copy in duplicates({...lib, ...placed})) {
    if (placed.keys.any((p) => copy.split(' = ').any((side) => side.startsWith('$p:')))) out.add('duplicated code: $copy');
  }
  return out;
}

String _placeOf(String path, Map<String, String> lib) {
  final same = lib.keys.where((l) => l == path || _name(l) == _name(path)).toList();
  return same.length == 1 ? same.single : path;
}

/// The Dart files under [dir], but for the generated ones, as path to source.
Map<String, String> dartFilesIn(String dir) => {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !f.path.contains('generated')) f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
    };

void main() {
  test('the prototype keeps the five code rules', () {
    final paths = (Platform.environment[kPrototypeFiles] ?? '').split('\n').map((p) => p.trim()).where((p) => p.isNotEmpty);
    expect(paths, isNotEmpty, reason: 'no prototype file was given');
    final breaches = prototypeBreaches({for (final p in paths) p.replaceAll(r'\', '/'): File(p).readAsStringSync()}, dartFilesIn('lib'));
    expect(breaches, isEmpty, reason: breaches.join('\n'));
  });
}
