// test/unit/release_driven_hook_test.dart - the Stop hook that keeps a release from being left at the tag (ID-905).
//
// Rule (CONTEXT.md section 1): a release Andrew asks for is driven to the end. A tag push only uploads to Play's internal
// track and TestFlight. scripts/check-release-driven.sh blocks the end of a turn that pushed a version tag and started no
// promote.yml run after it. It was a sentence in CONTEXT.md from 2026-11-17 and was broken again on 2026-12-18 (build 613),
// which is why it is a hook. The tests give it transcripts in the shape Claude Code writes and run it in a throwaway
// repository, as the hook runs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/check-release-driven.sh';
const String kBlock = '"decision":"block"';
const String kTag = 'v0.8.250';

bool _toolsPresent() {
  try {
    return Process.runSync('git', ['--version']).exitCode == 0 &&
        Process.runSync('jq', ['--version']).exitCode == 0 &&
        Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// A repository with one commit and the tag [kTag], so the hook can tell a pushed tag from a mention of one.
Directory _repo() {
  final dir = Directory(Directory.systemTemp.createTempSync('release_hook_').resolveSymbolicLinksSync());
  void git(List<String> args) {
    final r = Process.runSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', ...args], workingDirectory: dir.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  git(['init', '-q']);
  File('${dir.path}/a.txt').writeAsStringSync('a\n');
  git(['add', 'a.txt']);
  git(['commit', '-q', '-m', 'one']);
  git(['tag', kTag]);
  return dir;
}

String _prompt() => jsonEncode({
  'type': 'user',
  'message': {'role': 'user', 'content': 'release it'},
});

String _toolResult() => jsonEncode({
  'type': 'user',
  'message': {
    'role': 'user',
    'content': [
      {'type': 'tool_result', 'content': 'ok'},
    ],
  },
});

String _call(String command, {String tool = 'Bash'}) => jsonEncode({
  'type': 'assistant',
  'message': {
    'content': [
      {
        'type': 'tool_use',
        'name': tool,
        'input': {'command': command},
      },
    ],
  },
});

/// What the hook prints for a transcript of [lines], at the end of a turn.
String _stop(Directory repo, List<String> lines, {bool again = false}) {
  final t = File('${repo.path}/transcript.jsonl')..writeAsStringSync('${lines.join('\n')}\n');
  // The hook reads its JSON on stdin, which Process.runSync cannot feed, so go through a shell pipe.
  final input = jsonEncode({'transcript_path': t.path.replaceAll(r'\', '/'), 'stop_hook_active': again});
  final r = Process.runSync(
    'sh',
    ['-c', 'printf %s "\$1" | sh "\$2"', 'sh', input, File(kScript).absolute.path.replaceAll(r'\', '/')],
    workingDirectory: repo.path,
    stdoutEncoding: utf8,
  );
  expect(r.exitCode, 0);
  return r.stdout as String;
}

void main() {
  final skip = _toolsPresent() ? null : 'needs git, jq and sh';
  late Directory repo;
  late String push;
  late String promote;

  setUp(() {
    repo = _repo();
    // Joined here so this file's own text is never read as a tag push by anything that scans for one.
    push = _call(['git pu', 'sh origin $kTag'].join());
    promote = _call(['gh work', 'flow run promote.yml -f build=650 -f stores=both -f dry_run=false'].join());
  });
  tearDown(() => repo.deleteSync(recursive: true));

  test('a tag pushed this turn with no promote run after it blocks the stop, and names the tag', () {
    final out = _stop(repo, [_prompt(), push, _toolResult()]);
    expect(out, contains(kBlock));
    expect(out, contains(kTag));
    expect(out, contains('promote.yml'));
  }, skip: skip);

  test('a real promote run after the tag lets the stop through', () {
    expect(_stop(repo, [_prompt(), push, _toolResult(), promote]), isEmpty);
  }, skip: skip);

  test('a dry run does not count as the promotion', () {
    final dry = _call(['gh work', 'flow run promote.yml -f build=650 -f dry_run=true'].join());
    expect(_stop(repo, [_prompt(), push, dry]), contains(kBlock));
  }, skip: skip);

  test('a promote run from before the tag does not count either', () {
    expect(_stop(repo, [_prompt(), promote, push]), contains(kBlock));
  }, skip: skip);

  test('a tag pushed in an earlier turn is left alone', () {
    expect(_stop(repo, [_prompt(), push, _toolResult(), _prompt()]), isEmpty);
  }, skip: skip);

  test('a stop the hook has already blocked this turn is let through, so "do not promote" is never argued twice', () {
    expect(_stop(repo, [_prompt(), push], again: true), isEmpty);
  }, skip: skip);

  test('a branch push, and a push naming a tag that does not exist, are not a release', () {
    final branch = _call(['git pu', 'sh origin dev'].join());
    final mention = _call(['git pu', 'sh origin v9.9.999'].join());
    expect(_stop(repo, [_prompt(), branch]), isEmpty);
    expect(_stop(repo, [_prompt(), mention]), isEmpty, reason: 'a test or an echo that only mentions a tag');
  }, skip: skip);

  test('a tag push written into a file beside a command is not one that was run (ID-956)', () {
    final text = ['git pu', 'sh origin $kTag'].join();
    Map<String, Object> use(String name, Map<String, String> input) => {'type': 'tool_use', 'name': name, 'input': input};
    String line(List<Map<String, Object>> content) => jsonEncode({
          'type': 'assistant',
          'message': {'content': content},
        });
    final write = use('Write', {'file_path': 'a_test.dart', 'content': "const tag = '$text';\n$text\n"});
    expect(_stop(repo, [_prompt(), line([write, use('Bash', {'command': 'git status; git push origin dev'})])]), isEmpty);
    expect(_stop(repo, [_prompt(), _call("echo '$text'")]), isEmpty, reason: 'printed, not run');
    expect(_stop(repo, [_prompt(), line([write, use('Bash', {'command': 'git fetch && $text'})])]), contains(kBlock),
        reason: 'the control: one that was run, on the same line');
  }, skip: skip);

  test('a PowerShell call counts as a push, as a Bash call does', () {
    final ps = _call(['git pu', 'sh origin $kTag'].join(), tool: 'PowerShell');
    expect(_stop(repo, [_prompt(), ps]), contains(kBlock));
  }, skip: skip);

  test('a transcript with no tag push, or one that cannot be read, passes', () {
    expect(_stop(repo, [_prompt(), _toolResult()]), isEmpty);
    final r = Process.runSync(
      'sh',
      ['-c', 'printf %s "\$1" | sh "\$2"', 'sh', '{"transcript_path":"/nonexistent/x.jsonl"}', File(kScript).absolute.path.replaceAll(r'\', '/')],
      workingDirectory: repo.path,
      stdoutEncoding: utf8,
    );
    expect(r.stdout, isEmpty);
    expect(r.exitCode, 0);
  }, skip: skip);

  test('the hook is wired as a Stop hook in .claude/settings.json', () {
    final settings = jsonDecode(File('.claude/settings.json').readAsStringSync()) as Map<String, dynamic>;
    final stop = (settings['hooks'] as Map<String, dynamic>)['Stop'] as List<dynamic>;
    final commands = [
      for (final group in stop)
        for (final h in (group as Map<String, dynamic>)['hooks'] as List<dynamic>) (h as Map<String, dynamic>)['command'] as String,
    ];
    expect(commands.where((c) => c.contains('check-release-driven.sh')), hasLength(1));
  });
}
