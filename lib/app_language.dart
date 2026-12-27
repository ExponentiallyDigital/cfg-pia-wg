// app_language.dart - which language the app shows, and remembering a pick (ID-1047).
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
// The pick is kept in its own file, not in the router's address file, and holds a language code alone. "Phone's
// language", the default, is no file at all.

import 'dart:io';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:path_provider/path_provider.dart';

import 'l10n.dart';

/// Filename under the app-support directory.
const String kLanguageFile = 'language.txt';

/// The language the app last showed, picked or taken from the phone.
const String kShownLanguageFile = 'language_shown.txt';

/// Each language the app has, by code, named in its own language, in alphabetical order.
const Map<String, String> kAppLanguages = {'ar': 'Arabic (العربية)', 'de': 'Deutsch', 'en': 'English', 'es': 'Español', 'fr': 'Français', 'it': 'Italiano', 'ja': 'Japanese (日本語)', 'nl': 'Nederlands', 'pt': 'Português', 'ru': 'Russian (Русский)', 'zh': 'Chinese, Simplified (简体中文)', 'zh_Hant': 'Chinese, Traditional (繁體中文)'};

/// [code] when the app has that language, and English otherwise: a language saved by a newer app, or none.
String knownLanguage(String code) => kAppLanguages.containsKey(code) ? code : kEnglish.languageCode;

/// The words of the language [code], for text whose language is a setting of its own, as a watchdog's emails have.
AppLocalizations languageWords(String code) => lookupAppLocalizations(languageLocale(knownLanguage(code)));

/// The locale of [code], one of [kAppLanguages]: `zh_Hant` is Chinese in its traditional script.
Locale languageLocale(String code) {
  final [language, ...script] = code.split('_');
  return Locale.fromSubtags(languageCode: language, scriptCode: script.firstOrNull);
}

/// The regions that write Chinese in the traditional script, for a phone that names a region and no script.
const Set<String> _traditionalRegions = {'TW', 'HK', 'MO'};

/// The code the app would have [phone] under, whether or not it has that language.
String _codeOf(Locale phone) {
  if (phone.languageCode != 'zh') return phone.languageCode;
  final script = phone.scriptCode ?? (_traditionalRegions.contains(phone.countryCode) ? 'Hant' : 'Hans');
  return script == 'Hant' ? 'zh_Hant' : 'zh';
}

/// The code of the language to show: [picked] when it is one the app has, else the first of the phone's [phone]
/// languages the app has, else English.
String resolveLanguageCode(String picked, List<Locale> phone) =>
    [picked, ...phone.map(_codeOf)].firstWhere(kAppLanguages.containsKey, orElse: () => kEnglish.languageCode);

/// [resolveLanguageCode] as a locale.
Locale resolveLanguage(String picked, List<Locale> phone) => languageLocale(resolveLanguageCode(picked, phone));

/// Reads and writes the picked language.
class LanguagePrefs {
  /// [directory] is a test seam. Under `flutter test` without one, the store is inert, as `RouterPrefs` is.
  LanguagePrefs({Future<Directory> Function()? directory})
      : _directory = directory ?? (Platform.environment.containsKey('FLUTTER_TEST') ? _inert : getApplicationSupportDirectory);

  static Future<Directory> _inert() async => throw const FileSystemException('LanguagePrefs: no directory under flutter test');

  final Future<Directory> Function() _directory;

  Future<File> _file([String name = kLanguageFile]) async => File('${(await _directory()).path}/$name');

  /// The code the app last showed, or ''. Never throws.
  Future<String> loadShown() => _read(kShownLanguageFile);

  /// Keeps what the app is showing, for code that runs without it. Never throws.
  Future<void> saveShown(String code) async {
    try {
      await (await _file(kShownLanguageFile)).writeAsString(code, flush: true);
    } catch (_) {}
  }

  /// The picked code, or '' for the phone's language. Never throws.
  Future<String> load() => _read(kLanguageFile);

  Future<String> _read(String name) async {
    try {
      final f = await _file(name);
      if (!await f.exists()) return '';
      final code = (await f.readAsString()).trim();
      return kAppLanguages.containsKey(code) ? code : '';
    } catch (_) {
      return '';
    }
  }

  /// Keeps [code], or forgets the pick when it is ''. False when that could not be done.
  Future<bool> save(String code) async {
    try {
      final f = await _file();
      if (code.isEmpty) {
        if (await f.exists()) await f.delete();
      } else {
        await f.writeAsString(code, flush: true);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Sets [currentL10n] for code that runs without the app's widgets, such as the background refresh: the pick, else what the
/// app last showed (a background task may not be told the phone's languages), else the phone's.
Future<void> loadLanguageWithoutUi({LanguagePrefs? prefs, List<Locale>? phone}) async {
  final store = prefs ?? LanguagePrefs();
  var picked = await store.load();
  if (picked.isEmpty) picked = await store.loadShown();
  currentL10n = lookupAppLocalizations(resolveLanguage(picked, phone ?? PlatformDispatcher.instance.locales));
}
