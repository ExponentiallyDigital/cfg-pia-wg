// Every file the app saves on the phone is named in SECURITY.md (ID-1066). Build 625 added two language files and the
// documents still said three things were kept, found only at the commit.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A file name in a string of its own: `'router.txt'`.
final _fileName = RegExp(r"'([a-z0-9_]+\.(?:txt|json|log|dat|db))'");

/// A file name held in a constant, with or without an extension: `const String kThingFile = 'thing-off';`.
final _fileConstant = RegExp(r"const String k\w*File = '([^'/]+)'");

/// The file names written in code that saves to the phone's lasting folders.
Set<String> savedFiles(String code) =>
    !RegExp('getApplication(Support|Documents)Directory').hasMatch(code)
        ? const {}
        : {for (final p in [_fileName, _fileConstant]) for (final m in p.allMatches(code)) m.group(1)!};

void main() {
  test('finds a file name beside a lasting folder, and nothing without one', () {
    expect(savedFiles("const f = 'thing.txt'; getApplicationSupportDirectory();"), {'thing.txt'});
    expect(savedFiles("const f = 'thing.txt'; getTemporaryDirectory();"), isEmpty);
    expect(savedFiles("const String kOffFile = 'thing-off'; getApplicationSupportDirectory();"), {'thing-off'});
  });

  test('every file the app saves on the phone is named in SECURITY.md', () {
    final security = File('SECURITY.md').readAsStringSync();
    final saved = <String>{
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart')) ...savedFiles(f.readAsStringSync()),
    };
    expect(saved, containsAll(['router.txt', 'language.txt', 'quickstart-off']), reason: 'the scan found the known files');
    expect([for (final name in saved) if (!security.contains(name)) name], isEmpty,
        reason: 'say what the file holds in SECURITY.md section 8, and check README sections 2 and 10');
  });
}
