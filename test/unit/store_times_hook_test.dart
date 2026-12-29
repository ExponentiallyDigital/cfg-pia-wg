// test/unit/store_times_hook_test.dart - a store's approval time that Andrew gives is added to the record before the turn
// ends (ID-1312).
//
// scripts/check-store-times.sh is a Stop hook. By 2026-12-29 the times he had given were in four places, some of them only
// in the conversation. These run it in a throwaway repository with a made-up transcript. Each block is its own control: the
// same turn is allowed once scripts/ci-data/store-review-times.csv has changed since it began.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

const String kScript = 'scripts/check-store-times.sh';
const String kData = 'scripts/ci-data/store-review-times.csv';
const String kBlocked = '"decision":"block"';

String _user(Object content, DateTime at, {bool meta = false}) => jsonEncode({
      'type': 'user',
      'timestamp': '${at.toUtc().toIso8601String().substring(0, 19)}.000Z',
      if (meta) 'isMeta': true,
      'message': {'content': content}
    });

void main() {
  final ok = scriptToolsPresent(const ['git', 'jq', 'stat']);
  final skip = ok ? false : 'needs git, jq, sh and GNU stat';
  late Directory repo;

  File at(String name) => File('${repo.path}/$name');
  // The record is written now: a turn that began in the future finds it unchanged, one that began in the past finds it changed.
  DateTime unchanged() => DateTime.now().add(const Duration(hours: 1));
  DateTime changed() => DateTime.now().subtract(const Duration(hours: 1));

  String run(String line, {bool active = false}) {
    at('t.jsonl').writeAsStringSync('$line\n');
    at('stdin').writeAsStringSync(jsonEncode({'transcript_path': scriptPath(at('t.jsonl').path), 'stop_hook_active': active}));
    final r = runScript(['-c', 'sh "\$1" < "\$2"', 'x', scriptPath(File(kScript).absolute.path), scriptPath(at('stdin').path)],
        workingDirectory: repo.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  }

  setUp(() {
    if (!ok) return;
    repo = Directory(Directory.systemTemp.createTempSync('store_times_').resolveSymbolicLinksSync());
    expect(Process.runSync('git', ['init', '-q'], workingDirectory: repo.path).exitCode, 0);
    at(kData)
      ..createSync(recursive: true)
      ..writeAsStringSync('store,version\n');
  });
  tearDown(() {
    if (ok) repo.deleteSync(recursive: true);
  });

  group('a store time', () {
    const given = [
      'It was approved as at 29 Dec 2026, 10:24 am AEDT.',
      'FTR Google Play: "Your update, created on Dec 26, 2026 at 11:26 AM GMT, is live in the store." as at 22:47 AEDT',
      'TestFlight build became available at 28 Dec 2026, 10:41 pm AEDT',
      'TestFlight approved the app at 03:07am today.',
      'App Store Connect has approved 0.8.219 for iOS as at 23 Nov 2026, 18:57.',
      'Review of your submission has been completed.\nSubmitted: Nov 10, 2026 at 04:44 PM Pacific Standard Time\nApp Version 0.8.203',
    ];

    test('blocks the stop until the record has changed, however he words it', () {
      for (final said in given) {
        // The first names no store by itself, as he wrote it: the version he was answering about is in the same message.
        final message = said.startsWith('It was') ? 'apple shows 0.8.265 as available. $said' : said;
        expect(run(_user(message, unchanged())), allOf(contains(kBlocked), contains('ID-1312'), contains('store_review_times.py add')),
            reason: said);
        expect(run(_user(message, changed())), isEmpty, reason: said);
      }
    });

    test('is read from the text blocks of a message, and blocks when there is no record at all', () {
      at(kData).deleteSync();
      final blocks = [
        {'type': 'text', 'text': given.last}
      ];
      expect(run(_user(blocks, changed())), contains(kBlocked));
    });

    test('blocks once a turn, and never for what the harness sent', () {
      expect(run(_user(given.last, unchanged()), active: true), isEmpty);
      expect(run(_user(given.last, unchanged(), meta: true)), isEmpty);
    });
  }, skip: skip);

  test('a message without a store, an approval or a clock time is left alone', () {
    for (final said in [
      'Apple approved 0.8.265, go ahead.',
      'Wording approved, translations also pre-approved',
      'I approve the plan, carry on after 10:30',
      'The App Store page looked wrong at 10:24 am',
      'What is the average approval time for TestFlight and the App Store?',
      'flutter 3.50.3 is available, update to it',
    ]) {
      expect(run(_user(said, unchanged())), isEmpty, reason: said);
    }
  }, skip: skip);

  test('the hook is wired in .claude/settings.json, and the record it names is there', () {
    final hooks = (jsonDecode(File('.claude/settings.json').readAsStringSync()) as Map)['hooks'] as Map;
    expect(jsonEncode(hooks['Stop']), contains('scripts/check-store-times.sh'));
    expect(File(kData).readAsLinesSync().first, startsWith('store,version,'));
  });
}
