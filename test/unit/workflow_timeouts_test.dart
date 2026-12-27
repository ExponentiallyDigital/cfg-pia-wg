// test/unit/workflow_timeouts_test.dart - a stall in a workflow costs minutes and leaves its log (ID-906).
//
// On 2026-12-18 the iOS simulator tests on the new `xcode-27` runner stalled until the job's 45 minutes ended, and the
// cancelled job kept no log, so the cause could not be read (ID-902). Two things fail here. A job with no `timeout-minutes`
// at all, which GitHub lets run for six hours. And the simulator test step without a limit of its own, or whose log is kept
// only when the step passes: the job limit alone cancelled the whole job and took the log with it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kWorkflows = '.github/workflows';
const String kSimulatorStep = 'sh scripts/ios-sim-tests.sh';

List<String> _lines(String yaml) => yaml.replaceAll('\r\n', '\n').split('\n');

/// The jobs of [yaml] with no `timeout-minutes` at job level, as `job-id`. A job that calls a reusable workflow
/// (`uses:` at job level) takes no limit of its own and is left out.
List<String> jobsWithoutTimeout(String yaml) {
  final lines = _lines(yaml);
  final start = lines.indexWhere((l) => l.trim() == 'jobs:' && !l.startsWith(' '));
  if (start < 0) return const [];
  final missing = <String>[];
  String? job;
  var hasTimeout = false;
  var callsReusable = false;
  void close() {
    final j = job;
    if (j != null && !hasTimeout && !callsReusable) missing.add(j);
  }

  for (final l in lines.skip(start + 1)) {
    if (l.isNotEmpty && !l.startsWith(' ') && !l.startsWith('#')) break; // the next top-level key ends `jobs:`
    final id = RegExp(r'^  ([A-Za-z0-9_-]+):\s*$').firstMatch(l);
    if (id != null) {
      close();
      job = id.group(1);
      hasTimeout = false;
      callsReusable = false;
    } else if (l.startsWith('    timeout-minutes:')) {
      hasTimeout = true;
    } else if (l.startsWith('    uses:')) {
      callsReusable = true;
    }
  }
  close();
  return missing;
}

/// The lines of the step in [yaml] whose text contains [needle], from its `- name:` line to the line before the next step.
List<String> stepContaining(String yaml, String needle) {
  final lines = _lines(yaml);
  final hit = lines.indexWhere((l) => l.contains(needle) && !l.trimLeft().startsWith('#'));
  if (hit < 0) return const [];
  var from = hit;
  while (from > 0 && !lines[from].startsWith('      - ')) {
    from--;
  }
  var to = hit + 1;
  while (to < lines.length && !lines[to].startsWith('      - ') && !(lines[to].isNotEmpty && !lines[to].startsWith(' '))) {
    to++;
  }
  return lines.sublist(from, to);
}

void main() {
  // ID-1243: the time a listing run takes grows with each language, and build 633's was ended by its limit at the eighth of eleven.
  test('each listing workflow has two minutes or more for every listing it sends', () {
    final languages = (jsonDecode(File('lib/l10n/languages.json').readAsStringSync()) as Map<String, dynamic>).values;
    for (final (workflow, store) in [('play_listing.yml', 'googlePlay'), ('app_store_listing.yml', 'appStore')]) {
      final listings = languages.expand((l) => (l as Map<String, dynamic>)[store] as List).length;
      final limit = RegExp(r'^    timeout-minutes: (\d+)$', multiLine: true).firstMatch(_lines(File('$kWorkflows/$workflow').readAsStringSync()).join('\n'));
      expect(listings, greaterThan(9), reason: 'the listings were read');
      expect(int.parse(limit!.group(1)!), greaterThanOrEqualTo(2 * listings), reason: '$workflow sends $listings listings');
    }
  });

  test('the job check itself: a job with no limit is named, one with a limit or a reusable workflow is not', () {
    const yaml = 'on: push\njobs:\n  a:\n    runs-on: x\n    steps: []\n  b:\n    timeout-minutes: 5\n    runs-on: x\n  c:\n    uses: ./w.yml\n';
    expect(jobsWithoutTimeout(yaml), ['a']);
    expect(jobsWithoutTimeout('on: push\n'), isEmpty);
  });

  test('the step check itself: the step around a line is found, and ends at the next step', () {
    const yaml = 'jobs:\n  a:\n    steps:\n      - name: one\n        run: x\n      - name: two\n        timeout-minutes: 5\n        run: |\n          y test\n      - name: three\n        run: z\n';
    final step = stepContaining(yaml, 'y test').join('\n');
    expect(step, contains('name: two'));
    expect(step, contains('timeout-minutes: 5'));
    expect(step, isNot(contains('name: three')));
  });

  test('every job in every workflow has timeout-minutes', () {
    final missing = <String>[];
    for (final f in Directory(kWorkflows).listSync().whereType<File>().where((f) => f.path.endsWith('.yml'))) {
      final name = f.path.replaceAll(r'\', '/').split('/').last;
      missing.addAll(jobsWithoutTimeout(f.readAsStringSync()).map((j) => '$name: $j'));
    }
    expect(missing, isEmpty, reason: 'Give the job a timeout-minutes, so a stall is cancelled early (ID-906).');
  });

  // ID-909: both kept logs of a stall ended with xcodebuild's copy of the simulator unable to connect.
  test('the iOS simulator tests run on the simulator itself, not on a copy of it', () {
    expect(File('scripts/ios-sim-tests.sh').readAsStringSync(), contains('-parallel-testing-enabled NO'));
  });
}
