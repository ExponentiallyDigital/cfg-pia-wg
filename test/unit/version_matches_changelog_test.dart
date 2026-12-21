// pubspec.yaml's version and build are the newest CHANGELOG block's (ID-983).
//
// CHANGE-PROCESS.md section 8 step 4 says the two move together: the next block is opened and the version bumped straight after a
// commit. Until this test it was kept by hand, and on 2026-12-21 the bump to 0.8.251+621 was left out when the command that carried
// it was denied by a hook, with block 621 already open; every test passed and the working tree said 620 beside a block for 621.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What is wrong with the two texts, or null when pubspec's version and build are the newest block header's.
String? versionMismatch(String pubspec, String changelog) {
  final spec = RegExp(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$', multiLine: true).firstMatch(pubspec);
  if (spec == null) return 'pubspec.yaml has no `version: x.y.z+n` line';
  final head = RegExp(r'^\d{4}-\d{2}-\d{2} v(\d+\.\d+\.\d+) build (\d+) - .+$', multiLine: true).firstMatch(changelog);
  if (head == null) return 'CHANGELOG.md has no release block header `<date> vX.Y.Z build N - <summary>`';
  final specText = '${spec.group(1)}+${spec.group(2)}', blockText = '${head.group(1)}+${head.group(2)}';
  if (specText == blockText) return null;
  return 'pubspec.yaml says $specText and the newest CHANGELOG block is ${head.group(0)!.split(' - ').first} ($blockText): open the next block '
      'and bump the version together (CHANGE-PROCESS.md section 8 step 4)';
}

void main() {
  const open = '''
## 1. Implemented - chronological change history

2026-12-21 v0.8.251 build 621 - in progress

- ID-978 TST: an item

2026-12-20 v0.8.250 build 620 - A released summary
''';

  test('the version and build in pubspec.yaml are the newest block of CHANGELOG.md', () {
    final pubspec = File('pubspec.yaml').readAsStringSync(), changelog = File('CHANGELOG.md').readAsStringSync();
    expect(versionMismatch(pubspec, changelog), isNull);
  });

  group('the check itself', () {
    test('passes when the block is open and the version was bumped with it', () {
      expect(versionMismatch('name: x\nversion: 0.8.251+621\n', open), isNull);
    });

    test('passes for the committed block before the next one is opened', () {
      expect(versionMismatch('version: 0.8.250+620\n', open.replaceFirst('2026-12-21 v0.8.251 build 621 - in progress\n\n- ID-978 TST: an item\n\n', '')), isNull);
    });

    test('fails when the next block is open and the bump was left out, naming both', () {
      final message = versionMismatch('version: 0.8.250+620\n', open);
      expect(message, allOf(contains('0.8.250+620'), contains('0.8.251+621'), contains('build 621')));
    });

    test('fails when only the build or only the version differs', () {
      expect(versionMismatch('version: 0.8.251+620\n', open), isNotNull);
      expect(versionMismatch('version: 0.8.250+621\n', open), isNotNull);
    });

    test('says so when either file has nothing to read', () {
      expect(versionMismatch('name: x\n', open), contains('no `version:'));
      expect(versionMismatch('version: 0.8.251+621\n', '# nothing here\n'), contains('no release block header'));
    });
  });
}
