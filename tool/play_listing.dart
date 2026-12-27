// tool/play_listing.dart - checks the Play Store listing text and writes what gets sent (ID-045).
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
// Run by play_listing.yml: `dart tool/play_listing.dart --out listings`, which writes `listings/<language>.json` for each.
//
// The same text is counted and sent: the check writes the request body, so nothing between the
// check and the upload can change a character. A failed check writes nothing and exits 1, which
// stops the workflow before it talks to Google Play.

import 'dart:convert';
import 'dart:io';

/// Where the listing text lives, as the maintainer edits it.
const String kFullDescriptionPath = 'play-store/description.md';
const String kShortDescriptionPath = 'play-store/description_short.md';

/// The default listing language, which the workflow patches rather than replaces, keeping its title.
const String kListingLanguage = 'en-AU';

/// The app's languages, each with its folder of store text and the codes each store has it under (ID-1092).
const String kLanguagesPath = 'lib/l10n/languages.json';

/// Every listing the workflow updates, by Google Play's code, with the folder its two descriptions are in (ID-1048).
Map<String, String> readListings() {
  final languages = (jsonDecode(File(kLanguagesPath).readAsStringSync()) as Map).values.cast<Map>();
  return {
    for (final l in languages)
      for (final code in l['googlePlay'] as List) '$code': ['play-store', if (l['storeFolder'] != '') l['storeFolder']].join('/'),
  };
}

/// The app's name in the language of [folder], such as `play-store/de`, sent with every translated listing, since those are put
/// whole. It is the App Store's, from that language's `listing.md`, so both stores have one name (ID-1192): while this file held
/// a name of its own, publishing build 633's listings put the old one back in ten of them (ID-1244). Empty when it has none.
String listingName(String folder) {
  final file = File('${folder.replaceFirst('play-store', 'app-store')}/listing.md');
  if (!file.existsSync()) return '';
  return RegExp(r'^## Name[^\n]*\n\n([^\n#]+)', multiLine: true).firstMatch(listingText(file.readAsStringSync()))?.group(1)?.trim() ?? '';
}

/// Google Play's limit on the app's name.
const int kNameMax = 30;

/// Google Play's own limit on the full description.
const int kPlayFullDescriptionLimit = 4000;

/// The most this workflow accepts. Deliberately one under Play's limit: it stops at 4,000 or more.
const int kFullDescriptionMax = kPlayFullDescriptionLimit - 1;

/// Google Play's limit on the short description, accepted in full: every character counts there.
const int kShortDescriptionMax = 80;

/// The text as it is sent: line endings made LF and the file's leading and trailing blank space
/// dropped, so an editor's final newline is not counted or uploaded.
String listingText(String raw) => raw.replaceAll('\r\n', '\n').trim();

/// Characters as Google Play counts them: Unicode code points, not UTF-16 units.
int characterCount(String text) => text.runes.length;

String _n(int value) => value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Why the listing must not be sent, or an empty list when it can be.
List<String> checkListing({required String full, required String short, required String name, String folder = 'play-store'}) {
  final fullPath = '$folder/description.md', shortPath = '$folder/description_short.md';
  final errors = <String>[];
  final fullCount = characterCount(full);
  final shortCount = characterCount(short);
  final nameCount = characterCount(name);

  if (nameCount == 0 || nameCount > kNameMax) {
    errors.add('The app name for $folder, in its App Store listing.md, is $nameCount characters. Google Play takes 1 to $kNameMax. '
        'Nothing was sent to Google Play.');
  }

  if (fullCount == 0) {
    errors.add('$fullPath is empty. Nothing was sent to Google Play.');
  } else if (fullCount > kFullDescriptionMax) {
    errors.add('$fullPath is ${_n(fullCount)} characters. This workflow stops at '
        '${_n(kPlayFullDescriptionLimit)} or more, to stay inside Google Play\'s ${_n(kPlayFullDescriptionLimit)}-character '
        'limit, so the most it accepts is ${_n(kFullDescriptionMax)} and this is ${_n(fullCount - kFullDescriptionMax)} '
        'over. Nothing was sent to Google Play.');
  }

  if (shortCount == 0) {
    errors.add('$shortPath is empty. Nothing was sent to Google Play.');
  } else if (shortCount > kShortDescriptionMax) {
    errors.add('$shortPath is ${_n(shortCount)} characters. Google Play allows at most '
        '${_n(kShortDescriptionMax)}, so this is ${_n(shortCount - kShortDescriptionMax)} over. '
        'Nothing was sent to Google Play.');
  }
  return errors;
}

/// The body for the Android Publisher API's listing of [language]: patched for the default language, whose title is left as
/// Play has it, and put whole, title included, for the others.
String listingRequestBody({required String full, required String short, required String name, String language = kListingLanguage}) =>
    jsonEncode({
      'language': language,
      if (language != kListingLanguage) 'title': name,
      'fullDescription': full,
      'shortDescription': short,
    });

void main(List<String> args) {
  final outAt = args.indexOf('--out');
  final out = outAt >= 0 && outAt + 1 < args.length ? args[outAt + 1] : '';
  if (out.isEmpty) {
    stderr.writeln('usage: dart tool/play_listing.dart --out listings');
    exit(2);
  }

  String read(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      stdout.writeln('::error::$path does not exist. Nothing was sent to Google Play.');
      exit(1);
    }
    return listingText(file.readAsStringSync());
  }

  final listings = readListings();
  final bodies = <String, String>{};
  final errors = <String>{};
  for (final MapEntry(key: language, value: folder) in listings.entries) {
    final full = read('$folder/description.md');
    final short = read('$folder/description_short.md');
    final name = listingName(folder);
    stdout.writeln('$language: $folder/description.md ${_n(characterCount(full))} of at most ${_n(kFullDescriptionMax)} characters, '
        'description_short.md ${_n(characterCount(short))} of at most ${_n(kShortDescriptionMax)}');
    errors.addAll(checkListing(full: full, short: short, name: name, folder: folder));
    bodies[language] = listingRequestBody(full: full, short: short, name: name, language: language);
  }
  if (errors.isNotEmpty) {
    for (final e in errors) {
      stdout.writeln('::error::$e');
    }
    exit(1);
  }
  Directory(out).createSync(recursive: true);
  bodies.forEach((language, body) => File('$out/$language.json').writeAsStringSync(body));
  // For the workflow's steps that send the screenshots: a listing's code and its folder, one a line.
  File('$out/folders.txt').writeAsStringSync([for (final e in listings.entries) '${e.key} ${e.value}\n'].join());
  stdout.writeln('Listing text for ${listings.keys.join(', ')} is within the limits.');
}
