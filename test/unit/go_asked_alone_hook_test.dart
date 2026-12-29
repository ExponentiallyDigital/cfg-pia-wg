// test/unit/go_asked_alone_hook_test.dart - the Stop hook that keeps the go in a question of its own (ID-1320).
//
// CONTEXT.md section 1.0.4 says an approval is not a go, so the two are asked for separately. On 2026-12-29 three questions
// asked for both, and Andrew's "All approved." could not count. scripts/check-go-asked-alone.sh blocks the end of such a
// turn. These run it on a made-up transcript; each block has a control, the same thing asked as two questions.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

const String kScript = 'scripts/check-go-asked-alone.sh';
const String kBlocked = '"decision":"block"';

String _line(String type, String text) => jsonEncode({
      'type': type,
      'message': {
        'content': [
          {'type': 'text', 'text': text}
        ]
      }
    });

/// The script's stdout for a turn whose replies are [replies].
String _run(List<String> replies, {bool active = false}) {
  final tx = File('${Directory.systemTemp.path}/go_alone_${DateTime.now().microsecondsSinceEpoch}.jsonl')
    ..writeAsStringSync('${[_line('user', 'Carry on.'), for (final r in replies) _line('assistant', r)].join('\n')}\n');
  final stdinFile = File('${tx.path}.stdin');
  try {
    stdinFile.writeAsStringSync(jsonEncode({'transcript_path': scriptPath(tx.path), 'stop_hook_active': active}));
    final script = scriptPath(File(kScript).absolute.path);
    final r = runScript(['-c', 'sh "\$1" < "\$2"', 'x', script, scriptPath(stdinFile.path)]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}';
  } finally {
    tx.deleteSync();
    if (stdinFile.existsSync()) stdinFile.deleteSync();
  }
}

void main() {
  final skip = scriptToolsPresent(const ['jq']) ? false : 'needs jq and sh';

  group('the go is asked for alone', () {
    test('one question for an approval and a go is blocked: the ones asked on 2026-12-29', () {
      for (final asked in [
        'Do you approve the eleven translations, and may I move ID-1317 to `CHANGELOG.md` and close it?',
        "Are you happy with the first diagram's colours, do you approve the translations, and may I move ID-1317 to `CHANGELOG.md` and close it?",
        'Are you happy with this diagram and its caption, so that I can put them beside step 9 in `QUICKSTART.md`?',
        'Do you approve the wording\nand say go?',
      ]) {
        final out = _run(['Done.\n\n$asked']);
        expect(out, contains(kBlocked), reason: asked);
        expect(jsonDecode(out), containsPair('decision', 'block'), reason: asked);
      }
    });

    test('the same two things as separate questions are allowed, and so is either one alone', () {
      for (final asked in [
        'Do you approve the eleven translations?\n\nDo you say go for ID-1317, so that I can close it?',
        '1. Do you approve the wording? 2. May I start building ID-1317?',
        'Do you say go for ID-1317, so that I can move it to `CHANGELOG.md` as closed?',
        'Do you approve the wording of the store note?',
      ]) {
        expect(_run(['Done.\n\n$asked']), isEmpty, reason: asked);
      }
    });

    test('a statement with both in it is not a question', () {
      expect(_run(['You approved the wording, so I can move it now. Which colour do you want?']), isEmpty);
      expect(_run(['I need your approval before I can commit\n\nWhich colour do you want?']), isEmpty);
    });

    test('only the last reply counts', () {
      const both = 'Do you approve it, and may I start?';
      expect(_run([both, 'Do you approve it?']), isEmpty);
      expect(_run(['Working.', both]), contains(kBlocked));
    });

    test('lets the stop through when it has already blocked this turn, and says nothing when nothing was said', () {
      expect(_run(['Do you approve it, and may I start?'], active: true), isEmpty);
      expect(_run([]), isEmpty);
    });
  }, skip: skip);

  test('it runs at the end of every turn', () {
    final settings = jsonDecode(File('.claude/settings.json').readAsStringSync()) as Map<String, dynamic>;
    final hooks = settings['hooks'] as Map<String, dynamic>;
    expect(jsonEncode(hooks['Stop']), contains(kScript));
  });
}
