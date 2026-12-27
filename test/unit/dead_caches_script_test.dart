// test/unit/dead_caches_script_test.dart - scripts/dead-caches.sh deletes only the caches nobody can use (ID-1213).
//
// On 2026-12-26 7.3 GB of a closed pull request's and a deleted branch's caches put the repository over GitHub's limit.
// These run the script with a stand-in `gh` that answers as GitHub did on 2026-12-27, a tag's odd ref included. What is
// left alone matters most, so every kind of live or doubtful cache is there beside the dead ones.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/dead-caches.sh';

const String _gh = r'''#!/bin/sh
echo "$*" >> "$D/calls"
case "$*" in
  "api --paginate "*) if [ -f "$D/no_list" ]; then echo "HTTP 500" >&2; exit 1; fi; cat "$D/caches" ;;
  "api -X DELETE "*) if [ -f "$D/no_delete" ]; then cat "$D/no_delete" >&2; exit 1; fi ;;
  *branch=v0.8.262*) echo success ;;
  *branch=v0.8.263*) echo failure ;;
  *branch=v0.8.264*) echo "HTTP 502" >&2; exit 1 ;;
  *pulls/5*) echo closed ;;
  *pulls/6*) echo open ;;
  *pulls/7*) echo "HTTP 502" >&2; exit 1 ;;
  *ref/heads/main*) echo '{"ref":"refs/heads/main"}' ;;
  *ref/heads/try/gone*) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
  *ref/heads/unsure*) echo "gh: Bad Gateway (HTTP 502)" >&2; exit 1 ;;
esac
''';

const Map<String, String> kCaches = {
  '1': 'refs/heads/main',
  '2': 'refs/pull/5/merge',
  '3': 'refs/pull/6/merge',
  '4': 'refs/heads/try/gone',
  '5': 'refs/heads/refs/tags/v0.8.262',
  '6': 'refs/pull/7/merge',
  '7': 'refs/heads/unsure',
  '8': 'refs/pull/5/merge',
  '9': 'refs/something/else',
  '10': 'refs/heads/refs/tags/v0.8.263',
  '11': 'refs/heads/refs/tags/v0.8.264',
};

bool _toolsPresent() {
  try {
    return Process.runSync('sh', ['-c', 'command -v mktemp']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  final skip = _toolsPresent() ? false : 'needs sh';
  late Directory dir;
  File at(String name) => File('${dir.path}/$name');

  ProcessResult run([List<String> args = const []]) {
    const wrap = r'D=$(cd "$1" && pwd); export D GITHUB_REPOSITORY=owner/repo; chmod +x "$D/gh"; s=$2; shift 2; PATH="$D:$PATH" sh "$s" "$@"';
    return Process.runSync('sh', ['-c', wrap, 'x', dir.path.replaceAll(r'\', '/'), File(kScript).absolute.path.replaceAll(r'\', '/'), ...args],
        stdoutEncoding: utf8, stderrEncoding: utf8);
  }

  List<String> deleted() => [
        for (final m in RegExp(r'^api -X DELETE repos/owner/repo/actions/caches/(\d+)$', multiLine: true).allMatches(at('calls').readAsStringSync()))
          m.group(1)!
      ];

  setUp(() {
    dir = Directory(Directory.systemTemp.createTempSync('dead_caches_').resolveSymbolicLinksSync());
    at('gh').writeAsStringSync(_gh);
    at('caches').writeAsStringSync([for (final e in kCaches.entries) '${e.key}\t1048576\t${e.value}\ta key ${e.key}\n'].join());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a closed pull request, a deleted branch and a release that passed lose their caches, and nothing else does', () {
    final r = run(['--delete']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(deleted(), ['2', '4', '5', '8']);
    expect(r.stdout, contains('deleted 4 cache(s), 4 MB, of 11 looked at'));
    for (final kept in ['refs/heads/main', 'refs/pull/6/merge', 'refs/heads/refs/tags/v0.8.263', 'refs/heads/refs/tags/v0.8.264', 'refs/pull/7/merge', 'refs/heads/unsure', 'refs/something/else']) {
      expect(r.stdout, contains('kept: $kept\n'));
    }
  }, skip: skip);

  test('without --delete it only says so', () {
    final r = run();
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('would delete 4 cache(s)'));
    expect(deleted(), isEmpty);
  }, skip: skip);

  test('a list that cannot be read stops it, and an unknown argument is refused', () {
    at('no_list').writeAsStringSync('x');
    expect(run(['--delete']).exitCode, 1);
    expect(deleted(), isEmpty);
    expect(run(['--all']).exitCode, 2);
  }, skip: skip);

  test('a cache that is already gone is passed over, and one it may not delete fails the run', () {
    at('no_delete').writeAsStringSync('gh: Not Found (HTTP 404)');
    var r = run(['--delete']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('deleted 0 cache(s)'));
    at('no_delete').writeAsStringSync('gh: Resource not accessible by integration (HTTP 403)');
    r = run(['--delete']);
    expect(r.exitCode, 1);
    expect(r.stderr, contains('could not delete a key 2 of refs/pull/5/merge'));
  }, skip: skip);

  // A shape test: that GitHub starts it, and that its token may delete, is seen once it is on main.
  test("the workflow runs main's copy, deletes only for a close or a deleted branch, and may write to nothing else", () {
    final yaml = File('.github/workflows/dead_caches.yml').readAsStringSync().replaceAll('\r\n', '\n');
    expect(yaml, contains('  pull_request:\n    types: [closed]\n  delete:\n'));
    expect(yaml, contains(r'ref: ${{ github.event.repository.default_branch }}'));
    expect(yaml, contains('\npermissions: {}\n'));
    expect(RegExp(r'^ +[a-z-]+: write', multiLine: true).allMatches(yaml).map((m) => m[0]!.trim()), ['actions: write']);
    expect(yaml, contains(r"MODE: ${{ (github.event_name != 'workflow_dispatch' || inputs.delete) && '--delete' || '' }}"));
  });
}
