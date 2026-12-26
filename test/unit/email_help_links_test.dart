// Each step of an alert email's WHAT TO DO links to a section of the README in the email's language, and the section is
// there (ID-883).
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/watchdog_email_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('there is an anchor for every step', () {
    for (final code in kAppLanguages.keys) {
      expect(emailWhatToDo(languageWords(code)), hasLength(kEmailHelpAnchors.length), reason: code);
    }
  });

  for (final code in kAppLanguages.keys) {
    test('the $code links land in the $code README', () {
      for (final anchor in kEmailHelpAnchors) {
        final url = Uri.parse(emailHelpUrl(code, anchor));
        final readme = url.pathSegments.last;
        expect(readme, code == 'en' ? 'README.md' : 'README.$code.md');
        expect(File(readme).readAsStringSync(), contains('<a id="${url.fragment}"></a>'), reason: '$readme#$anchor');
      }
    });
  }

  test('the deployed script carries the links', () {
    expect(File('lib/watchdog_email_html.dart').readAsStringSync(), contains('emailHelpUrl(l.localeName'));
  });
}
