// test/unit/snyk_policy_test.dart - ID-1008: .snyk keeps the developer tools and tests out of Snyk's
// code scan, and nothing else. An exclusion added there is silent: Snyk reports no findings for a folder
// it was told to skip, so a line naming lib/ or scripts/ would read as a clean scan.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('.snyk excludes tool/ and test/ from the code scan, and nothing else (ID-1008)', () {
    final lines = File('.snyk')
        .readAsLinesSync()
        .map((l) => l.trimRight())
        .where((l) => l.isNotEmpty && !l.trimLeft().startsWith('#'))
        .toList();
    expect(lines, ['exclude:', '  code:', '    - tool/**', '    - test/**']);
  });
}
