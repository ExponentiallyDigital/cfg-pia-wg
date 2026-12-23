// No translation is left behind when its English changes (ID-1092). tool/translations.dart says how one is recorded.
import 'package:flutter_test/flutter_test.dart';

import '../../tool/translations.dart';

void main() {
  test('every translation was made from the English string as it is now', () {
    final english = readStrings('en');
    expect(translatedLanguages(), isNotEmpty);
    for (final code in translatedLanguages()) {
      expect(outOfDate(english, readSources(code)), isEmpty,
          reason: 'The English of these changed after the $code was made from it. Correct app_$code.arb, read it translated back against '
              'the English, then: dart run tool/translations.dart reviewed $code <name>...');
    }
  });

  test('the check itself: a changed string, a new one and one that is gone are each found, and recording them clears it', () {
    final sources = recorded({'a': 'One', 'b': 'Two', 'gone': 'Three'}, {}, {'a', 'b', 'gone'});
    final english = {'a': 'One', 'b': 'Two devices', 'c': 'New'};
    expect(outOfDate({'a': 'One', 'b': 'Two', 'gone': 'Three'}, sources), isEmpty);
    expect(outOfDate(english, sources), ['b', 'c', 'gone']);
    // Recording one leaves the others to be read.
    expect(outOfDate(english, recorded(english, sources, {'b'})), ['c']);
    expect(outOfDate(english, recorded(english, sources, {'b', 'c'})), isEmpty);
  });
}
