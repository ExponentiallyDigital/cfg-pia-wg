// widgets/language_dialog.dart - SETTINGS > LANGUAGE's box (ID-1047).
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

import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_language.dart';
import '../help_anchors.dart';
import '../l10n.dart';
import 'app_button.dart';
import 'help_button.dart';

/// What [code] is called: a language in its own words, or "Phone's language" and the language that gives.
String languageChoiceName(String code) =>
    kAppLanguages[code] ??
    currentL10n.languagePhone(kAppLanguages[resolveLanguageCode('', PlatformDispatcher.instance.locales)]!);

/// The languages' codes in the order of their own names, which is the order they are listed in.
List<String> languageCodesByName([Map<String, String> languages = kAppLanguages]) =>
    languages.keys.toList()..sort((a, b) => languages[a]!.toLowerCase().compareTo(languages[b]!.toLowerCase()));

/// The picked code, '' for the phone's language, or null when the box was closed. A tap applies; there is no SAVE.
Future<String?> showLanguageDialog(BuildContext context, String current) => showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('language_dialog'),
        backgroundColor: kSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(ctx.l10n.languageTitle, style: const TextStyle(color: kText, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final code in ['', ...languageCodesByName()])
                ListTile(
                  key: Key('language_$code'),
                  contentPadding: EdgeInsets.zero,
                  // 18 between two names, where a standard row leaves 36 (ID-1264).
                  minTileHeight: 0,
                  minVerticalPadding: 9,
                  leading: Icon(code == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: kHighlight, size: 20),
                  title: Text(languageChoiceName(code), style: const TextStyle(color: kText, fontSize: 13)),
                  onTap: () => Navigator.pop(ctx, code),
                ),
            ],
          ),
        ),
        actions: dialogActions(kHelpSettings, [
          AppButton(
              keyValue: 'language_cancel',
              label: ctx.l10n.buttonCancel,
              role: ButtonRole.dismiss,
              onPressed: () => Navigator.pop(ctx)),
        ]),
      ),
    );
