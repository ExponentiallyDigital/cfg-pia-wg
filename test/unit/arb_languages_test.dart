// Every language has every string of app_en.arb, no other, with the same placeholders (ID-444).

import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, String> _strings(String code) => {
      for (final e in (jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync()) as Map<String, dynamic>).entries)
        if (!e.key.startsWith('@')) e.key: e.value as String,
    };

/// The placeholders a message uses: `{name}` and `{name, plural, ...}` alike.
Set<String> _placeholders(String message, Set<String> declared) =>
    {for (final name in declared) if (RegExp('\\{$name[},]').hasMatch(message)) name};

Set<String> _declared(Map<String, dynamic> en, String key) =>
    ((en['@$key'] as Map<String, dynamic>?)?['placeholders'] as Map<String, dynamic>?)?.keys.toSet() ?? {};

/// The app's code for a language as Android and iOS name it: they give Chinese its script, and `zh` is the simplified one.
String _code(String name) => name == 'zh-Hans' ? 'zh' : name.replaceAll('-', '_');

void main() {
  final template = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, dynamic>;
  final english = _strings('en');
  final others = kAppLanguages.keys.where((c) => c != 'en');

  test('the languages offered are the ones the app was built with, and the ones Android and iOS are told of', () {
    final codes = kAppLanguages.keys.toSet();
    expect({for (final l in AppLocalizations.supportedLocales) l.toString()}, codes);
    final android = File('android/app/src/main/res/xml/locales_config.xml').readAsStringSync();
    expect({for (final m in RegExp(r'<locale android:name="([\w-]+)"').allMatches(android)) _code(m[1]!)}, codes);
    for (final plist in ['ios/Runner/Info.plist', 'ios/CfgPiaWgWidget/Info.plist']) {
      final list = RegExp(r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>', dotAll: true)
          .firstMatch(File(plist).readAsStringSync())!
          .group(1)!;
      expect({for (final m in RegExp(r'<string>([\w-]+)</string>').allMatches(list)) _code(m[1]!)}, codes, reason: plist);
    }
  });

  // lib/l10n/languages.json is what the store scripts and workflows go by (ID-1092).
  test('each language is in the list the stores go by, with its folder of store text', () {
    final listed = (jsonDecode(File('lib/l10n/languages.json').readAsStringSync()) as Map).cast<String, Map>();
    expect(listed.keys, kAppLanguages.keys);
    for (final MapEntry(key: code, value: l) in listed.entries) {
      expect(l['storeFolder'], code == 'en' ? '' : code);
      expect([...l['googlePlay'] as List, ...l['appStore'] as List], everyElement(anyOf(code, startsWith('${code.split('_').first}-'))));
      for (final store in ['play-store', 'app-store']) {
        expect(File('$store/${l['storeFolder']}/description.md').existsSync(), isTrue, reason: '$store, $code');
      }
    }
  });

  test('each language has every string and no other', () {
    for (final code in others) {
      final theirs = _strings(code);
      expect(english.keys.toSet().difference(theirs.keys.toSet()), isEmpty, reason: 'missing from app_$code.arb');
      expect(theirs.keys.toSet().difference(english.keys.toSet()), isEmpty, reason: 'not in app_en.arb, in app_$code.arb');
    }
  });

  test("each translation uses the English string's placeholders, and keeps `other` in a plural or a choice", () {
    for (final code in others) {
      final theirs = _strings(code);
      final wrong = [
        for (final e in english.entries)
          if (theirs[e.key] case final t?)
            if (!_same(_placeholders(e.value, _declared(template, e.key)), _placeholders(t, _declared(template, e.key))) ||
                (RegExp(', (plural|select),').hasMatch(e.value) && !t.contains('other{')))
              '${e.key}: "${e.value}" / "$t"',
      ];
      expect(wrong, isEmpty, reason: code);
    }
  });

  // Many strings are joined to others on screen: fourteen lost their space in Spanish (ID-1059).
  test("each translation keeps the space the English string has at its start and end", () {
    // Chinese and Japanese are written without spaces between words, so a joined piece has none to keep (ID-1124, ID-1049).
    for (final code in others.where((c) => !c.startsWith('zh') && c != 'ja')) {
      final theirs = _strings(code);
      final wrong = [
        for (final e in english.entries)
          if (theirs[e.key] case final t?)
            // These two are never shown: lines are matched by them, and Italian's are Nessun, Nessuno and Nessuna.
            if (!const {'uninstallNonePrefix', 'uninstallLeftPrefix'}.contains(e.key) && (e.value.startsWith(' ') != t.startsWith(' ') || e.value.endsWith(' ') != t.endsWith(' '))) e.key,
      ];
      expect(wrong, isEmpty, reason: code);
    }
  });

  // uninstallStepDidNothing reads an UNINSTALL line by how it starts: in Chinese three did not start as their prefix
  // said, so a run that removed nothing would have asked for a restart (ID-1124).
  test('in every language the UNINSTALL lines that did nothing start with their prefix, and no other line does', () {
    // setNoWidgetKeys is a line of the same report, though its name doesn't say so (ID-1050).
    final keys = english.keys.where((k) => RegExp(r'^(un[A-Z]|setNoWidgetKeys$)').hasMatch(k)).toList();
    bool didNothing(Map<String, String> words, String key) =>
        words[key]!.startsWith(words['uninstallNonePrefix']!) || words[key]!.startsWith(words['uninstallLeftPrefix']!);
    expect(keys.where((k) => didNothing(english, k)), isNotEmpty);
    for (final code in others) {
      final theirs = _strings(code);
      expect([for (final k in keys) if (didNothing(theirs, k) != didNothing(english, k)) k], isEmpty, reason: code);
    }
  });

  test('every string can be read in every language', () {
    for (final code in kAppLanguages.keys) {
      expect(lookupAppLocalizations(languageLocale(code)).localeName, code);
    }
  });
}

bool _same(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);
