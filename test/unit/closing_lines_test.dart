// test/unit/closing_lines_test.dart - a finished release block has no item left open, and no remainder untracked (ID-911).
//
// CHANGE-PROCESS.md section 1, rule 2, and section 3: an item that is built moves to CHANGELOG.md's release block, and
// when it is done it takes a `Closed <date>: <evidence>.` line, or, when part is still to do, `Partly done <date>: <what
// is built and the evidence>. Remainder: ID-NNN.`, with the remainder an item in BACKLOG.md's Current Release. On
// 2026-12-19 eight items of builds 614 to 616 were committed with only a `Now:` line, and Andrew found ID-631, which still
// waited for a TestFlight upload, among them. The rule was a sentence in three files; this makes it a check, from build 614
// on, since earlier blocks keep their older form. A block that still says `in progress` is not read: its items are being built.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The first build whose block is held to this.
const int kFirstBuild = 614;

final RegExp _header = RegExp(r'^\d{4}-\d{2}-\d{2} v\d+\.\d+\.\d+ build (\d+) - (.*)$');
final RegExp _item = RegExp(r'^- (ID-\d+) ');
final RegExp _closed = RegExp(r'^ {2}- Closed \d{4}-\d{2}-\d{2}: ', multiLine: true);
final RegExp _partly = RegExp(r'^ {2}- Partly done \d{4}-\d{2}-\d{2}: .*Remainder: (ID-\d+)\.$', multiLine: true);

/// What is wrong with the items of the finished blocks in [changelog], given the IDs that are items in [backlog], one
/// entry per fault, as `ID-NNN (build NNN): what`. A remainder that has since been built is an item in [changelog], where
/// its own closing line is read (ID-959).
List<String> faults(String changelog, String backlog) {
  final tracked = {for (final m in RegExp(r'^- (ID-\d+) ', multiLine: true).allMatches('$backlog\n$changelog')) m.group(1)!};
  final lines = changelog.replaceAll('\r\n', '\n').split('\n');
  final found = <String>[];
  int? build;
  var finished = false;
  for (var i = 0; i < lines.length; i++) {
    final h = _header.firstMatch(lines[i]);
    if (h != null) {
      build = int.parse(h.group(1)!);
      finished = build >= kFirstBuild && h.group(2) != 'in progress';
      continue;
    }
    final item = _item.firstMatch(lines[i]);
    if (item == null || !finished) continue;
    final body = StringBuffer();
    for (var j = i + 1; j < lines.length && lines[j].startsWith('  '); j++) {
      body.writeln(lines[j]);
    }
    final text = body.toString();
    final id = '${item.group(1)} (build $build)';
    final partly = _partly.firstMatch(text);
    if (_closed.hasMatch(text)) continue;
    if (partly == null) {
      found.add('$id: no Closed line, and no Partly done line ending Remainder: ID-NNN.');
    } else if (!tracked.contains(partly.group(1))) {
      found.add('$id: its remainder ${partly.group(1)} is not an item in BACKLOG.md or CHANGELOG.md');
    }
  }
  return found;
}

void main() {
  const backlog = '- ID-500 BLD: the rest\n  - Now: x\n';
  String block(String items, {String summary = 'A summary'}) => '2026-12-19 v0.8.300 build 700 - $summary\n\n$items';

  test('the check itself: an item with no closing line, or a remainder nobody tracks, is named', () {
    expect(faults(block('- ID-1 BLD: a thing\n  - Now: still going\n'), backlog), ['ID-1 (build 700): no Closed line, and no Partly done line ending Remainder: ID-NNN.']);
    expect(faults(block('- ID-1 BLD: a thing\n  - Partly done 2026-12-19: half. Remainder: ID-999.\n'), backlog), ['ID-1 (build 700): its remainder ID-999 is not an item in BACKLOG.md or CHANGELOG.md']);
  });

  test('the check itself: a Closed line, a tracked remainder, and a block still in progress pass', () {
    expect(faults(block('- ID-1 BLD: a thing\n  - Closed 2026-12-19: shown by a run.\n'), backlog), isEmpty);
    expect(faults(block('- ID-1 BLD: a thing\n  - Partly done 2026-12-19: half. Remainder: ID-500.\n'), backlog), isEmpty);
    expect(faults(block('- ID-1 BLD: a thing\n  - Now: going\n', summary: 'in progress'), backlog), isEmpty);
  });

  test('the check itself: a remainder built since is followed into CHANGELOG, where it needs a closing line of its own (ID-959)', () {
    const half = '- ID-1 BLD: a thing\n  - Partly done 2026-12-19: half. Remainder: ID-2.\n';
    expect(faults(block('- ID-2 BLD: the rest\n  - Closed 2026-12-20: shown by a run.\n\n$half'), backlog), isEmpty);
    expect(faults(block('- ID-2 BLD: the rest\n\n$half'), backlog), ['ID-2 (build 700): no Closed line, and no Partly done line ending Remainder: ID-NNN.']);
  });

  test('the check itself: blocks before build $kFirstBuild keep their older form, and a release result is not an item', () {
    const old = '2026-11-01 v0.8.100 build 500 - Old\n\n- ID-1 BLD: a thing\n  - Now: ok\n';
    expect(faults(old, backlog), isEmpty);
    expect(faults(block('- REL: v0.8.300 (700) passed 2026-12-19 (run 1): fine\n'), backlog), isEmpty);
  });

  test('every item in the finished blocks from build $kFirstBuild on is closed, or partly done with its remainder tracked', () {
    final found = faults(File('CHANGELOG.md').readAsStringSync(), File('BACKLOG.md').readAsStringSync());
    expect(found, isEmpty, reason: 'Close the item, or split it and track the rest in BACKLOG.md (CHANGE-PROCESS.md section 1, ID-911).');
  });
}
