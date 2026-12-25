// No translation is left behind when its English changes (ID-1092). tool/translations.dart says how one is recorded.
import 'dart:io';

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

  test('a whole language is recorded only with a back-translation that names each string', () {
    final dir = Directory.systemTemp.createTempSync('back_translation_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final read = File('${dir.path}/back.txt')..writeAsStringSync('1 greeting\nE Hello\nB Hello\n2 farewell\n');

    expect(allRefusal({'greeting'}, const []), contains('back-translation file'));
    expect(allRefusal({'greeting'}, ['${dir.path}/none.txt']), contains('no such file'));
    expect(allRefusal({'greeting', 'thanks'}, [read.path]), contains('thanks'));
    expect(allRefusal({'greeting', 'farewell'}, [read.path]), isNull);
  });

  test('the command records nothing without the file, and says why', () {
    final before = File('lib/l10n/source_es.json').readAsStringSync();
    final r = Process.runSync('dart', ['run', 'tool/translations.dart', 'reviewed', 'es', 'all'], runInShell: true);
    expect(r.exitCode, 2);
    expect('${r.stderr}', contains('nothing recorded'));
    expect(File('lib/l10n/source_es.json').readAsStringSync(), before);
  });
}
