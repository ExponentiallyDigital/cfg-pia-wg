// A DoD is written against what the files already record: an item with a DoD carries a Known: line (ID-854).
//
// CONTEXT.md 1.1's "build on what's known" was a sentence, and on 2026-12-12 it was broken three times in a day:
// a "Not covered" line written while a measurement of it existed, and ID-849's DoD saying an unpinned rule leaves no
// record, when ARCHITECTURE 6.8 records the disabled one it leaves. A broken sentence moves up a rung, to this test.
// Items before ID-854 were written without the line and keep their form.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'work_item_length_test.dart' show WorkItem, workItemsIn;

/// The first ID the rule applies to.
const int kFirstKnownId = 854;

/// What is wrong with [item]: a DoD with no Known: line, from [kFirstKnownId] on.
String? missingKnown(WorkItem item) {
  final n = int.parse(item.id.substring(3));
  if (n < kFirstKnownId) return null;
  final hasDod = item.lines.any((l) => l.startsWith('  - DoD:'));
  final hasKnown = item.lines.any((l) => l.startsWith('  - Known:'));
  return hasDod && !hasKnown ? '${item.id} has a DoD and no Known: line' : null;
}

List<String> _problems(String path) => [
      for (final i in workItemsIn(File(path).readAsStringSync().split(RegExp(r'\r?\n'))))
        if (missingKnown(i) case final p?) '$path: $p',
    ];

void main() {
  group('the check itself', () {
    test('an item from ID-854 with a DoD and no Known: fails', () {
      expect(missingKnown(WorkItem('ID-900', ['- ID-900 BUG: x.', '  - DoD: y.'])), isNotNull);
    });

    test('with a Known: line it passes, and so does an item with no DoD', () {
      expect(missingKnown(WorkItem('ID-900', ['- ID-900 BUG: x.', '  - Known: ARCHITECTURE 6.8.', '  - DoD: y.'])), isNull);
      expect(missingKnown(WorkItem('ID-900', ['- ID-900 BUG: x.', '  - Closed 2026-12-12: z.'])), isNull);
    });

    test('an item before ID-854 keeps the form it was written in', () {
      expect(missingKnown(WorkItem('ID-853', ['- ID-853 MOD: x.', '  - DoD: y.'])), isNull);
    });
  });

  test('every item in BACKLOG.md and CHANGELOG.md from ID-854 with a DoD has a Known: line', () {
    expect([..._problems('BACKLOG.md'), ..._problems('CHANGELOG.md')], isEmpty);
  });
}
