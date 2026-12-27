// l10n.dart - the app's text in the user's language (ID-442).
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
// Three ways to reach the text:
//   - a widget: `context.l10n.name`, which rebuilds when the language changes;
//   - a service, the app log and the background refresh, which have no widgets: `currentL10n.name`;
//   - a message that goes both to the screen and to the router log, which stays English: a [Msg].

import 'package:flutter/widgets.dart';

import 'l10n/generated/app_localizations.dart';

export 'l10n/generated/app_localizations.dart' show AppLocalizations, lookupAppLocalizations;

const Locale kEnglish = Locale('en');

/// English, whatever the app is showing: the router log's language.
final AppLocalizations englishL10n = lookupAppLocalizations(kEnglish);

/// The language the app is showing, for code with no widgets. The app sets it from the locale it resolved, and the
/// background refresh from the language saved by the app. English until then, which is what tests get.
AppLocalizations currentL10n = englishL10n;

extension L10nContext on BuildContext {
  /// Falls back to [currentL10n] under a widget tree with no localisation delegates, as most widget tests pump.
  AppLocalizations get l10n => Localizations.of<AppLocalizations>(this, AppLocalizations) ?? currentL10n;
}

/// A message that can be read in any language: [shown] on screen and in the app log, [english] in the router log.
/// The closure takes every text it uses from the [AppLocalizations] it is given, nested messages included, so one
/// reading never holds a piece of another.
class Msg {
  final String Function(AppLocalizations l) text;
  const Msg(this.text);

  /// For text made by code that reads [currentL10n] itself: [build] is run now in the app's language and in English.
  /// Only for code that runs at once, with nothing awaited.
  factory Msg.both(String Function() build) {
    final shown = build();
    final was = currentL10n;
    currentL10n = englishL10n;
    final english = build();
    currentL10n = was;
    return Msg((l) => l.localeName == 'en' ? english : shown);
  }

  String get english => text(englishL10n);
  String get shown => text(currentL10n);

  /// English, so a message that reaches a log or a comparison by accident is the one those expect.
  @override
  String toString() => english;
}

/// An error carrying a [Msg]. Its text is the English one, so code that logs or matches on an exception keeps working;
/// `plainError` gives the user's.
class MsgException implements Exception {
  final Msg msg;
  const MsgException(this.msg);

  @override
  String toString() => 'Exception: ${msg.english}';
}

/// The space between a heading's or a button's letters: [space], and none in Arabic, whose letters join, so a gap breaks a word (ID-1050).
double spacedLetters(double space) => isRightToLeft(currentL10n) ? 0 : space;

/// Whether [l] is a language read from the right.
bool isRightToLeft(AppLocalizations l) => l.localeName == 'ar';

/// A web address, a MAC, an IPv6 address or a file's path: what a right-to-left sentence would show with its parts out of order,
/// because it holds digits before a letter, or starts or ends with a mark. A time, `14:05:02`, is only digits and is left alone.
final RegExp _leftToRightPart = RegExp(r'https?://[A-Za-z0-9._~:/?#@%&=+-]*[A-Za-z0-9/]'
    r'|(?<![\w:.])(?!\d+:\d+:\d+(?![\w:]))(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}(?:/\d+)?(?![\w:])'
    r'|(?<![\w/.\u2066])/[A-Za-z0-9._*/-]*[A-Za-z0-9*/]');

/// [text] with each address and path in it kept in its own order in Arabic, by the characters that isolate a left-to-right part
/// (U+2066 and U+2069); in every other language, [text] itself (ID-1050). [l] is the language, the app's own unless given.
String leftToRight(String text, [AppLocalizations? l]) =>
    text.replaceAllMapped(_leftToRightPart, (m) => leftToRightPart(m[0]!, l ?? currentL10n));

/// [part], all of it, kept in its own order as [leftToRight] does.
String leftToRightPart(String part, AppLocalizations l) => isRightToLeft(l) ? '\u2066$part\u2069' : part;

/// [text] without the characters [leftToRight] adds, for a copy: pasted into a settings page, they would make an address wrong.
String withoutDirectionMarks(String text) => text.replaceAll(RegExp('[\u2066\u2069]'), '');
