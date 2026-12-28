// test/unit/review_offered_hook_test.dart - the Stop hook that makes a correction from Andrew end with the offer of a review (ID-913).
//
// CONTEXT.md section 1.1 and CHANGE-PROCESS.md section 8 step 7 say a session with a correction ends with one line offering
// a review. It was skipped through 2026-11-22 and again on 2026-12-19. scripts/check-review-offered.sh blocks the end of a
// turn whose opening user message has correction wording and whose reply does not mention a review. These run it on a
// made-up transcript. Each block is its own control: the same turn with the offer added is allowed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

const String kScript = 'scripts/check-review-offered.sh';
const String kBlocked = '"decision":"block"';

String _user(String text) => jsonEncode({
      'type': 'user',
      'message': {'content': text}
    });

String _userBlocks(String text) => jsonEncode({
      'type': 'user',
      'message': {
        'content': [
          {'type': 'text', 'text': text}
        ]
      }
    });

String _toolResult() => jsonEncode({
      'type': 'user',
      'message': {
        'content': [
          {'type': 'tool_result', 'content': 'you should have done this'}
        ]
      }
    });

String _reply(String text) => jsonEncode({
      'type': 'assistant',
      'message': {
        'content': [
          {'type': 'text', 'text': text}
        ]
      }
    });

/// The script's stdout for a turn ending after [transcript].
String _run(List<String> transcript, {bool active = false}) {
  final tx = File('${Directory.systemTemp.path}/review_offered_${DateTime.now().microsecondsSinceEpoch}.jsonl')
    ..writeAsStringSync('${transcript.join('\n')}\n');
  final stdinFile = File('${tx.path}.stdin');
  try {
    stdinFile.writeAsStringSync(jsonEncode({'transcript_path': scriptPath(tx.path), 'stop_hook_active': active}));
    final script = scriptPath(File(kScript).absolute.path);
    // Process.runSync has no stdin, and JSON with backslashes does not survive a Windows command line: redirect a file.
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

  group('the review offer', () {
    test('a turn that follows a correction and offers no review is blocked, whichever wording the correction has', () {
      for (final said in [
        'TOTALLY UNACCEPTABLE!!! You continue to ignore explicit processes written as instructions!',
        'if ID-631 isnt done, you should have created a new item',
        'this keeps on happening again and again',
        'you keep making the same mistakes',
        'You are not following documented processes',
      ]) {
        final out = _run([_user(said), _reply('Understood, I have fixed it.')]);
        expect(out, contains(kBlocked), reason: said);
        expect(out, contains('1.1'), reason: said);
      }
    });

    test('is allowed once the reply offers a review', () {
      expect(_run([_user('you should have done that'), _reply('Fixed. Want a review of this session?')]), isEmpty);
      expect(_run([_user('you should have done that'), _reply('Working.'), _toolResult(), _reply('Done. Review offered below.')]), isEmpty);
    });

    test('is allowed when the message is not a correction', () {
      expect(_run([_user('Go.'), _reply('Done.')]), isEmpty);
      expect(_run([_user('please commit this'), _reply('Committed.')]), isEmpty);
    });

    // ID-1280: on 2026-12-28 a request to leave a folder out was read as a correction.
    test('a request to ignore something is not a correction, and saying that Claude ignored something is', () {
      expect(_run([_user('Ignore the .got folder, but look at the rest of the repo.'), _reply('Done.')]), isEmpty);
      for (final said in ['you ignored the rule', 'Claude is ignoring the backlog', 'you ignore documented rules']) {
        expect(_run([_user(said), _reply('Fixed.')]), contains(kBlocked), reason: said);
      }
    });

    test('reads the text blocks of a message as well as a plain string', () {
      expect(_run([_userBlocks('that is unacceptable'), _reply('Sorry.')]), contains(kBlocked));
    });

    test('only the message that began the turn counts, and a tool result is not one', () {
      expect(_run([_user('you should have done that'), _reply('Fixed. Review?'), _user('Go.'), _reply('Done.')]), isEmpty);
      expect(_run([_user('Go.'), _reply('Working.'), _toolResult(), _reply('Done.')]), isEmpty, reason: 'a tool result is not Andrew speaking');
    });

    test('lets the stop through when it has already blocked this turn', () {
      expect(_run([_user('you should have done that'), _reply('Not a correction.')], active: true), isEmpty);
    });

    test('says nothing for an empty transcript', () {
      expect(_run([]), isEmpty);
    });
  }, skip: skip);
}
