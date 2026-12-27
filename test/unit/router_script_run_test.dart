// test/unit/router_script_run_test.dart - scripts/router.sh, the one way a command is run on the router (ID-1216).
//
// Six commands built by hand were refused for using what the router lacks, and the login had changed twice. These run the
// script with a stand-in `wsl.exe`, which records what it was given and answers as the test says, so nothing reaches a
// router. The login and address are invented.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/router.sh';

bool _toolsPresent() {
  try {
    return Process.runSync('sh', ['-c', 'command -v md5sum && command -v mktemp']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  final ok = _toolsPresent();
  final skip = ok ? false : 'needs sh and md5sum';
  late Directory dir;

  File at(String name) => File('${dir.path}/$name');
  String path(String name) => at(name).path.replaceAll(r'\', '/');

  /// Runs the script with [args], the stand-in running the shell line [answer].
  ProcessResult run(List<String> args, {String answer = 'cat > "\$D/sent"; echo hello'}) {
    at('wsl.exe').writeAsStringSync('#!/bin/sh\nprintf "%s\\n" "\$*" >> "\$D/calls"\n$answer\n');
    const wrap = r'D=$(cd "$1" && pwd); export D; s=$2; export ROUTER_LOGIN_FILE="$D/router-login"; shift 2; chmod +x "$D/wsl.exe"; PATH="$D:$PATH" sh "$s" "$@"';
    return Process.runSync('sh', ['-c', wrap, 'x', dir.path.replaceAll(r'\', '/'), File(kScript).absolute.path.replaceAll(r'\', '/'), ...args],
        stdoutEncoding: utf8, stderrEncoding: utf8);
  }

  int calls() => at('calls').existsSync() ? const LineSplitter().convert(at('calls').readAsStringSync()).length : 0;

  setUp(() {
    dir = Directory(Directory.systemTemp.createTempSync('router_run_').resolveSymbolicLinksSync());
    at('router-login').writeAsStringSync('ROUTER_LOGIN=someone@router.test\n');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the commands in the file are run with /bin/sh as the login in the file', () {
    at('go.sh').writeAsStringSync('uptime\r\nls /tmp\r\n');
    final r = run(['run', path('go.sh')]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('hello'));
    expect(at('calls').readAsStringSync(), allOf(contains("someone@router.test '/bin/sh'"), contains('BatchMode=yes'), contains('.ssh/id_ed25519')));
    expect(at('sent').readAsStringSync(), 'uptime\nls /tmp\n', reason: 'and Windows line endings are gone');
  }, skip: skip);

  test("the remote command's exit code comes back, without the post-quantum notice", () {
    at('go.sh').writeAsStringSync('false\n');
    final r = run(['run', path('go.sh')], answer: 'echo "** WARNING: not post-quantum" >&2; echo "a real error" >&2; exit 3');
    expect(r.exitCode, 3);
    expect(r.stderr, allOf(contains('a real error'), isNot(contains('post-quantum'))));
  }, skip: skip);

  test('what the router lacks is refused before anything is sent', () {
    for (final body in ['diff a b', 'sh /tmp/x.sh', 'command -v jq', 'curl https://1.1.1.1/']) {
      at('go.sh').writeAsStringSync('$body\n');
      final r = run(['run', path('go.sh')]);
      expect(r.exitCode, 2, reason: body);
      expect(r.stderr, contains('ID-855'), reason: body);
    }
    expect(calls(), 0);
  }, skip: skip);

  test('a refused login is tried once, until the login file is changed', () async {
    at('go.sh').writeAsStringSync('uptime\n');
    const refuse = 'echo "someone@router.test: Permission denied (publickey)." >&2; exit 255';
    expect(run(['run', path('go.sh')], answer: refuse).stderr, contains('refused the login'));
    expect(calls(), 1);
    expect(run(['run', path('go.sh')]).stderr, contains('not tried again'));
    expect(calls(), 1, reason: 'the second run sent nothing');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    at('router-login').writeAsStringSync('ROUTER_LOGIN=another@router.test\n');
    expect(run(['run', path('go.sh')]).exitCode, 0);
    expect(calls(), 2);
  }, skip: skip);

  test('a connection that failed for another reason does not count as a refused login', () {
    at('go.sh').writeAsStringSync('uptime\n');
    expect(run(['run', path('go.sh')], answer: 'echo "Connection timed out" >&2; exit 255').exitCode, 255);
    expect(run(['run', path('go.sh')]).exitCode, 0);
  }, skip: skip);

  test('with no login, or one that is not name@address, nothing is sent', () {
    at('go.sh').writeAsStringSync('uptime\n');
    for (final login in ['', 'ROUTER_LOGIN=\n', 'ROUTER_LOGIN=a@b; reboot\n', "ROUTER_LOGIN=a'@b\n"]) {
      at('router-login').writeAsStringSync(login);
      expect(run(['run', path('go.sh')]).exitCode, 2, reason: login);
    }
    at('router-login').deleteSync();
    expect(run(['run', path('go.sh')]).stderr, contains('ROUTER_LOGIN=name@address'));
    expect(calls(), 0);
  }, skip: skip);

  test('a copy is compared with the original, and goes only where our files live', () {
    at('a.sh').writeAsStringSync('echo hi\n');
    // The stand-in keeps the copy, and answers md5sum from it.
    const keep = r'''case "$*" in *md5sum*) md5sum < "$D/copy" ;; *) cat > "$D/copy" ;; esac''';
    final good = run(['put', path('a.sh'), '/jffs/cfg-pia-wg/a.sh'], answer: keep);
    expect(good.exitCode, 0, reason: '${good.stderr}');
    expect(good.stdout, contains('copied and compared'));
    const spoil = r'''case "$*" in *md5sum*) echo "0123  x" ;; *) cat > /dev/null ;; esac''';
    expect(run(['put', path('a.sh'), '/tmp/a.sh'], answer: spoil).stderr, contains('not the same'));
    final before = calls();
    for (final to in ['/jffs/a.sh', '/tmp/../jffs/a.sh', '/tmp/a b', '/tmp/a;reboot']) {
      expect(run(['put', path('a.sh'), to]).exitCode, 2, reason: to);
    }
    expect(calls(), before);
  }, skip: skip);

  test('the login file is one git ignores', () {
    expect(File(kScript).readAsStringSync(), contains('.claude/testing/router-login'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/testing/'));
  });
}
