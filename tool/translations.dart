// tool/translations.dart - which translations were made from English that has since changed (ID-1092).
//
// `lib/l10n/source_<language>.json` holds, for each string, a fingerprint of the English its translation was made from. When the
// English changes and that doesn't, the translation still says the old thing, and `test/unit/translations_test.dart` fails.
//
//   dart run tool/translations.dart                      lists what is out of date in every language
//   dart run tool/translations.dart reviewed es <name>…  records that those translations match the English as it is now
//   dart run tool/translations.dart reviewed es all <file>…   the same for every string, as for a new language; the files are
//                                                        the back-translation that was read, naming each string (ID-1126)
//
// Record one only after reading the translation, translated back, against the English (CHANGE-PROCESS.md section 8 step 6).
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/script_fingerprint.dart';

import 'patient_save.dart';

/// The strings of `app_[code].arb`, without their descriptions.
Map<String, String> readStrings(String code) => {
      for (final e in (jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync()) as Map<String, dynamic>).entries)
        if (!e.key.startsWith('@')) e.key: e.value as String,
    };

File sourceFile(String code) => File('lib/l10n/source_$code.json');

/// The fingerprints recorded for [code], or none for a language with no file yet.
Map<String, String> readSources(String code) =>
    sourceFile(code).existsSync() ? Map<String, String>.from(jsonDecode(sourceFile(code).readAsStringSync()) as Map) : {};

/// Each language with an ARB file but English.
List<String> translatedLanguages() => [
      for (final f in Directory('lib/l10n').listSync().whereType<File>())
        if (RegExp(r'app_(\w+)\.arb$').firstMatch(f.path) case final m? when m[1] != 'en') m[1]!,
    ]..sort();

/// The strings of [english] whose translation was made from other words, or has no record; and records of strings that are gone.
List<String> outOfDate(Map<String, String> english, Map<String, String> sources) => [
      for (final e in english.entries)
        if (sources[e.key] != scriptFingerprint(e.value)) e.key,
      for (final key in sources.keys)
        if (!english.containsKey(key)) key,
    ];

/// [sources] with [keys] recorded as made from [english], in the ARB's order, and without any that are gone.
Map<String, String> recorded(Map<String, String> english, Map<String, String> sources, Set<String> keys) => {
      for (final e in english.entries)
        e.key: ?(keys.contains(e.key) ? scriptFingerprint(e.value) : sources[e.key]),
    };

/// Why `reviewed <language> all` can't record [toRecord], or null when the back-translation in [files] names each of them.
/// On 2026-12-24 the French was recorded as reviewed before anything had been read against the English.
String? allRefusal(Set<String> toRecord, List<String> files) {
  if (files.isEmpty) return 'give the back-translation file that was read: reviewed <language> all <file>...';
  final missing = [for (final f in files) if (!File(f).existsSync()) f];
  if (missing.isNotEmpty) return 'no such file: ${missing.join(', ')}';
  final named = <String>{for (final f in files) ...RegExp(r'\w+').allMatches(File(f).readAsStringSync()).map((m) => m[0]!)};
  final unread = toRecord.difference(named);
  if (unread.isEmpty) return null;
  return 'the back-translation does not name ${unread.length} of the strings, such as ${unread.take(5).join(', ')}';
}

void main(List<String> args) {
  final english = readStrings('en');
  if (args.isEmpty) {
    var stale = 0;
    for (final code in translatedLanguages()) {
      final theirs = readStrings(code);
      for (final key in outOfDate(english, readSources(code))) {
        stale++;
        stdout.writeln('$code $key\n  English: ${english[key]}\n  $code: ${theirs[key]}');
      }
    }
    stdout.writeln(stale == 0 ? 'Every translation was made from the English as it is.' : '$stale to review.');
    exitCode = stale == 0 ? 0 : 1;
    return;
  }
  if (args.length < 3 || args.first != 'reviewed' || !translatedLanguages().contains(args[1])) {
    stderr.writeln('usage: dart run tool/translations.dart [reviewed <language> <name>... | reviewed <language> all <back-translation file>...]');
    exitCode = 2;
    return;
  }
  final code = args[1];
  final keys = args[2] == 'all' ? english.keys.toSet() : args.skip(2).toSet();
  final unknown = keys.difference(english.keys.toSet());
  if (unknown.isNotEmpty) {
    stderr.writeln('not in app_en.arb: ${unknown.join(', ')}');
    exitCode = 2;
    return;
  }
  if (args[2] == 'all') {
    final refusal = allRefusal(outOfDate(english, readSources(code)).toSet().intersection(keys), args.sublist(3));
    if (refusal != null) {
      stderr.writeln('nothing recorded: $refusal');
      exitCode = 2;
      return;
    }
  }
  final now = recorded(english, readSources(code), keys);
  savePatiently(sourceFile(code), '${const JsonEncoder.withIndent('  ').convert(now)}\n');
  final held = readSources(code);
  stdout.writeln('${keys.where((k) => held[k] == scriptFingerprint(english[k]!)).length} recorded for $code.');
}
