// Every rule in SonarCloud's Dart profile is caught before a push, or the reason it cannot be is written down (ID-903).
//
// Build 612's pull request found three dart:S7112 issues ("use const") that `flutter analyze` could not see, because
// `flutter_lints` switches on one `const` lint and SonarCloud's profile has 118 rules. Until then each rule was copied
// into a test only after it had cost a build: complexity, parameters, string literals, nested ternaries (CHANGE-PROCESS.md
// section 8 step 5). scripts/sonar-dart-rules.json now names what catches each of the 118, and this test keeps it true:
// a lint it names is switched on in analysis_options.yaml, a test it names exists, a rule that nothing catches has a reason,
// and the rules marked as checked here are checked here. scripts/check-sonar-rules.sh compares its keys with the live
// profile, which a unit test cannot do without the network.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _kMapPath = 'scripts/sonar-dart-rules.json';
const String _kSelf = 'sonar_rules_test.dart';
const Set<String> _kKinds = {'lint', 'analyzer', 'test', 'na'};

/// A check run over lib/ for a rule that has no Dart lint: [pattern] matched against the code (full-line comments left out
/// unless [inComments]), and, for the rules about what the app depends on, against pubspec.yaml too.
class _TextRule {
  const _TextRule(this.pattern, {this.inComments = false, this.pubspecPattern});
  final RegExp pattern;
  final bool inComments;
  final RegExp? pubspecPattern;
}

final Map<String, _TextRule> _textRules = {
  'S1133': _TextRule(RegExp(r'@[Dd]eprecated\b')),
  'S1134': _TextRule(RegExp(r'\bFIXME\b'), inComments: true),
  'S1135': _TextRule(RegExp(r'\bTODO\b'), inComments: true),
  'S2245': _TextRule(RegExp(r'\bRandom\(')),
  'S4647': _TextRule(RegExp(r'Color\(\s*0x(?![0-9A-Fa-f]{8}\s*\))')),
  'S4790': _TextRule(RegExp(r'\b(md5|sha1)\b', caseSensitive: false)),
  'S4830': _TextRule(RegExp(r'badCertificateCallback\s*[=:]')),
  'S5324': _TextRule(RegExp(r'getExternal\w*Storage')),
  'S5332': _TextRule(RegExp(r'''['"]http://(?!localhost|127\.0\.0\.1|\[::1\])''')),
  'S5542': _TextRule(RegExp(r'\b(ECB|3DES|DES)\b')),
  'S5547': _TextRule(RegExp(r'\bRC4\b')),
  'S6619': _TextRule(RegExp(r'operator\s*==\s*\([^)]*\)\s*(=>|\{)[^;}]*\b\w+\s*[!=]=\s*null')),
  'S7409': _TextRule(RegExp(r'\bWebView\b'), pubspecPattern: RegExp(r'webview', caseSensitive: false)),
  'S7435': _TextRule(RegExp(r'\b(androidId|identifierForVendor|getDeviceId)\b'), pubspecPattern: RegExp(r'device_info')),
  'S7485': _TextRule(RegExp(r'\bsetNavigationDelegate\b'), pubspecPattern: RegExp(r'webview', caseSensitive: false)),
};

/// Where [key]'s check finds a violation in [source], one entry per match. [isPubspec] is for pubspec.yaml's text.
List<String> violations(String key, String source, {bool isPubspec = false}) {
  final rule = _textRules[key]!;
  final pattern = isPubspec ? rule.pubspecPattern : rule.pattern;
  if (pattern == null) return const [];
  final text = (isPubspec || rule.inComments)
      ? source
      : source.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
  return [for (final m in pattern.allMatches(text)) m.group(0)!];
}

Map<String, dynamic> _loadRules() => (jsonDecode(File(_kMapPath).readAsStringSync()) as Map<String, dynamic>)['rules'] as Map<String, dynamic>;

/// The lints analysis_options.yaml lists under `rules:`, one `- name` line each.
Set<String> _enabledLints() {
  final lines = File('analysis_options.yaml').readAsLinesSync();
  final start = lines.indexWhere((l) => l.trim() == 'rules:');
  return {
    for (final l in lines.skip(start + 1))
      if (RegExp(r'^\s+-\s+[A-Za-z_]+\s*$').hasMatch(l)) l.replaceFirst(RegExp(r'^\s+-\s+'), '').trim(),
  };
}

// Without lib/l10n/generated: git-ignored, so SonarCloud never reads it.
Iterable<File> _libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart') && !f.path.replaceAll(r'\', '/').contains('l10n/generated/'));

void main() {
  group('the map of SonarCloud rules', () {
    test('every entry says how it is caught, in one of the four ways', () {
      final bad = [
        for (final e in _loadRules().entries)
          if (!_kKinds.contains((e.value as Map)['by']) || ((e.value as Map)['ref'] as String? ?? '').isEmpty) e.key,
      ];
      expect(bad, isEmpty);
      expect(_loadRules().length, greaterThan(100));
    });

    test('every lint it names is switched on in analysis_options.yaml', () {
      final enabled = _enabledLints();
      final missing = [
        for (final e in _loadRules().entries)
          if ((e.value as Map)['by'] == 'lint' && !enabled.contains((e.value as Map)['ref'])) '${e.key} ${(e.value as Map)['ref']}',
      ];
      expect(missing, isEmpty, reason: 'Switch the lint on in analysis_options.yaml, or the rule is not caught before a push (ID-903).');
    });

    test('every test it names exists', () {
      final missing = [
        for (final e in _loadRules().entries)
          if ((e.value as Map)['by'] == 'test' && !File('test/unit/${(e.value as Map)['ref']}').existsSync()) '${e.key} ${(e.value as Map)['ref']}',
      ];
      expect(missing, isEmpty);
    });

    test('every rule nothing catches says why, in words', () {
      final bare = [
        for (final e in _loadRules().entries)
          if ((e.value as Map)['by'] == 'na' && ((e.value as Map)['why'] as String? ?? '').length < 40) e.key,
      ];
      expect(bare, isEmpty);
    });

    test('the rules marked as checked here are the rules this file checks', () {
      final marked = {
        for (final e in _loadRules().entries)
          if ((e.value as Map)['by'] == 'test' && (e.value as Map)['ref'] == _kSelf) e.key,
      };
      expect(_textRules.keys.toSet(), marked);
    });
  });

  group('the checks of this file', () {
    test('each finds what it is for, and leaves alone what it is not', () {
      expect(violations('S2245', 'final r = Random();'), isNotEmpty);
      expect(violations('S2245', 'final r = Random.secure();'), isEmpty);
      expect(violations('S4647', 'const c = Color(0xFFF);'), isNotEmpty);
      expect(violations('S4647', 'const c = Color(0xFF0F3D2E);'), isEmpty);
      expect(violations('S5332', "final u = 'http://example.com/a';"), isNotEmpty);
      expect(violations('S5332', "final u = 'https://example.com/a';"), isEmpty);
      expect(violations('S5332', "final u = 'http://localhost:8080/a';"), isEmpty);
      expect(violations('S1135', '// TODO: later'), isNotEmpty);
      expect(violations('S1135', 'final autoDoh = 1;'), isEmpty);
      expect(violations('S1133', '@Deprecated("x")\nvoid f() {}'), isNotEmpty);
      expect(violations('S1133', '// the @deprecated tag is not used here'), isEmpty);
      expect(violations('S4830', 'c.badCertificateCallback = (a, b, c) => true;'), isNotEmpty);
      expect(violations('S6619', 'bool operator ==(Object other) => other == null || true;'), isNotEmpty);
      expect(violations('S6619', 'bool operator ==(Object other) => other is A && other.x == x;'), isEmpty);
      expect(violations('S7435', 'device_info_plus: ^1.0.0', isPubspec: true), isNotEmpty);
      expect(violations('S7409', 'webview_flutter: ^4.0.0', isPubspec: true), isNotEmpty);
    });
  });

  group('lib/ against the rules that have no Dart lint', () {
    for (final key in _textRules.keys) {
      test('$key finds nothing in lib/ or pubspec.yaml', () {
        final found = <String>[];
        for (final f in _libFiles()) {
          found.addAll(violations(key, f.readAsStringSync()).map((m) => '${f.path.replaceAll(r'\', '/')}: $m'));
        }
        found.addAll(violations(key, File('pubspec.yaml').readAsStringSync(), isPubspec: true).map((m) => 'pubspec.yaml: $m'));
        expect(found, isEmpty, reason: 'dart:$key would be raised on a pull request (ID-903).');
      });
    }
  });
}
