// A language nobody speaks, for tests of the router's emails (ID-1092). Not a test itself.
//
// Each string is the English one with every letter swapped for a Cyrillic one, then [kPunctuation], which a shell would act on. So in
// an email built with it, any English word was written into the code rather than read from the language files, and the
// punctuation comes out as it went in or something acted on it.
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/l10n.dart';

/// Quotes, a variable, a command, a backslash, printf's percent, markup, and letters of two and three bytes.
const String kPunctuation = r''' '"$IFACE`id`$(id)\%s&<é€''';

final Map<String, dynamic> _english = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, dynamic>;

String _swapped(String text) => String.fromCharCodes(text.codeUnits.map((c) {
      final lower = c | 0x20;
      return lower >= 0x61 && lower <= 0x7a ? (c == lower ? 0x430 : 0x410) + lower - 0x61 : c;
    }));

class MadeUpLanguage extends AppLocalizations {
  MadeUpLanguage() : super('xx');

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = RegExp(r'"(\w+)=?"').firstMatch('${invocation.memberName}')!.group(1)!;
    final names = ((_english['@$key'] as Map<String, dynamic>?)?['placeholders'] as Map<String, dynamic>?)?.keys.toList() ?? const [];
    // A placeholder's value goes in as it is given, wherever the string puts it.
    final out = StringBuffer();
    (_english[key] as String).splitMapJoin(RegExp(r'\{(\w+)\}'), onMatch: (m) {
      out.write(invocation.positionalArguments[names.indexOf(m.group(1)!)]);
      return '';
    }, onNonMatch: (text) {
      out.write(_swapped(text));
      return '';
    });
    return '$out$kPunctuation';
  }
}
