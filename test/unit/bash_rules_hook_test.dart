// test/unit/bash_rules_hook_test.dart - the hooks that make CLAUDE.md's working rules impossible to skip (ID-691).
//
// scripts/check-bash-rules.sh is what three Claude Code hooks run: `pre` before a Bash command, `post` after one,
// and `prompt` with each request. Andrew's review of 2026-11-23 found rules that were in files and still broken:
// code in bash heredocs, a push to CI before the full tests had run, a release commit without its play block.
// These run the script in a throwaway git repository, as the hooks do, and each denial is also run with the
// protection taken out, so the test can tell.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bash_rules_harness.dart';
import '../posix_shell.dart';

void main() {
  final skip = scriptToolsPresent(const ['git', 'jq']) ? null : 'git, jq and sh are needed';
  late Directory repo;

  setUp(() {
    if (skip == null) repo = hookRepo();
  });
  tearDown(() {
    if (skip == null) repo.deleteSync(recursive: true);
  });

  group('code in a heredoc', () {
    test('Python and Dart in a heredoc are denied, whichever way they are run', () {
      expect(pre(repo, "python - <<'EOF'\nprint('x')\nEOF"), contains(kDeny));
      expect(pre(repo, "python3 <<EOF\nprint(1)\nEOF"), contains(kDeny));
      expect(pre(repo, "cat > test/unit/x_test.dart <<'EOF'\nvoid main() {}\nEOF"), contains(kDeny));
      expect(pre(repo, "cat > tool/x.py <<'EOF'\nprint(1)\nEOF"), contains(kDeny));
      expect(pre(repo, "node <<'JS'\nconsole.log(1)\nJS"), contains(kDeny));
    }, skip: skip);

    test('the denial says to use the Write tool', () {
      expect(pre(repo, "python - <<'EOF'\nprint(1)\nEOF"), contains('Write tool'));
    }, skip: skip);

    test('a commit message in a heredoc, a shell heredoc and python without a heredoc are allowed', () {
      expect(pre(repo, "echo hi <<'EOF'\nplain text\nEOF"), isEmpty);
      expect(pre(repo, "cat > notes.txt <<'EOF'\nplain text\nEOF"), isEmpty);
      expect(pre(repo, 'python -c "print(1)"'), isEmpty);
      expect(pre(repo, 'dart run tool/release_notes.dart --tag v1.0.0'), isEmpty);
    }, skip: skip);
  });

  // ID-863: on 2026-12-12 dart format relaid four whole files, about 1,200 lines of layout-only diff in build 610.
  group('the formatter', () {
    test('on a file git already has, or on a folder, it is denied', () {
      for (final cmd in [
        'dart format lib/a.dart',
        'dart format --line-length 130 lib/a.dart',
        'dart format -l 130 "lib/a.dart" && git diff --stat',
        'dart format lib',
        'flutter format .',
      ]) {
        expect(pre(repo, cmd), allOf(contains(kDeny), contains('ID-863')), reason: cmd);
      }
    }, skip: skip);

    test('on a new file, or as a check that writes nothing, it is allowed', () {
      File('${repo.path}/lib/new.dart').writeAsStringSync('// new\n');
      expect(pre(repo, 'dart format -l 130 lib/new.dart'), isEmpty);
      expect(pre(repo, 'dart format --output=none --set-exit-if-changed lib'), isEmpty);
      expect(pre(repo, 'dart format -o none lib/a.dart'), isEmpty);
      expect(pre(repo, 'grep -n "dart format" BUILDING.md'), isEmpty);
    }, skip: skip);
  });

  // ID-1059: scripted edits broke three things on 2026-12-23.
  group('sed rewriting code in place', () {
    test('is denied under lib/ and test/', () {
      for (final cmd in [
        "sed -i 's/a/b/' lib/a.dart",
        'sed -i "s/a/b/" test/unit/x_test.dart',
        "cd x && sed --in-place 's/a/b/' ./lib/a.dart",
        "sed -e 's/a/b/' -i lib/a.dart",
        // The command that broke firmware_notice.dart, and one with a separator in a double-quoted script.
        r"sed -i '77s/\burl)/target)/; 77s/url: url\b/url: target/' lib/widgets/firmware_notice.dart",
        'sed -i "s/a|b/c&d/" "lib/a.dart"',
      ]) {
        expect(pre(repo, cmd), allOf(contains(kDeny), contains('sed -i')), reason: cmd);
      }
    }, skip: skip);

    test('reading with sed, and editing elsewhere, are allowed', () {
      for (final cmd in ["sed -n 1,20p lib/a.dart", "sed -i 's/a/b/' README.md", "sed 's/a/b/' lib/a.dart > /tmp/x"]) {
        expect(pre(repo, cmd), isEmpty, reason: cmd);
      }
    }, skip: skip);
  });

  // ID-1252: on 26 and 27 December 2026 Andrew saw a failed step and a stuck one before Claude did.
  group('a release watcher is run where its lines are read', () {
    String pre(String command, {bool background = false}) => runHook(repo, 'pre',
        stdin: jsonEncode({
          'tool_input': {'command': command, 'run_in_background': background}
        }));

    test('in the background or into a file it is refused, and pointed at the Monitor tool', () {
      for (final script in ['sh scripts/watch-pr.sh 123', 'sh scripts/drive-release.sh 633 auto tag']) {
        expect(pre(script, background: true), allOf(contains(kDeny), contains('Monitor')), reason: script);
        for (final cmd in ['$script > a.log 2>&1', '$script >> a.log', '$script &', 'nohup $script', 'cd x && $script 2>&1 > /dev/null; echo done']) {
          expect(pre(cmd), allOf(contains(kDeny), contains('ID-1252')), reason: cmd);
        }
      }
    }, skip: skip);

    test('in the foreground, and any command that only names it, is let through', () {
      for (final cmd in [
        'sh scripts/watch-pr.sh 123',
        'sh scripts/watch-pr.sh 123 2>&1',
        'sh scripts/drive-release.sh 633 auto tag && echo done',
        'grep -n STOP scripts/watch-pr.sh > a.txt',
        'cat scripts/drive-release.sh',
      ]) {
        expect(pre(cmd), isEmpty, reason: cmd);
      }
      expect(pre('sleep 1; echo ok', background: true), isEmpty);
    }, skip: skip);
  });

  // ID-1333: on 2026-12-29 a redraw of the pictures stopped part way, a `tail` after it made the command succeed, and Andrew
  // was told it was done.
  group("a background command's result is its job's", () {
    String pre(String command, {bool background = true}) => runHook(repo, 'pre',
        stdin: jsonEncode({
          'tool_input': {'command': command, 'run_in_background': background}
        }));

    test('a job with something after it that hides its failure is refused, and named', () {
      for (final cmd in [
        r'cd x; export A=1; date; python scripts/redraw-pictures.py > a.log 2>&1; echo "exit $?"; date; tail -5 a.log',
        'python a.py | tail -5',
        'flutter test\ntail a.log',
        'python a.py || true',
        'python a.py & python b.py & wait',
        'python a.py; python b.py',
        'cd x && python a.py && echo ok; date',
        'for l in en de; do python a.py; done',
        "A='x y' python a.py; echo done",
        'set -e; python a.py | tail -5',
      ]) {
        expect(pre(cmd), allOf(contains(kDeny), contains('ID-1333'), contains(cmd.contains('flutter') ? 'flutter test' : 'python')), reason: cmd);
      }
    }, skip: skip);

    test('a job that ends the command, or whose failure still comes through, is let through', () {
      for (final cmd in [
        'cd x; export A=1; python a.py > a.log 2>&1',
        'python a.py > a.log 2>&1\n',
        'mkdir -p out && python a.py && echo done',
        'python a.py || exit 1',
        r'python a.py; code=$?; tail a.log; exit $code',
        'set -e; python a.py; python b.py; echo done',
        'set -eo pipefail; python a.py | tail -5',
        "python a.py 'one; two | three'",
        'python a.py # then; tail',
        'until [ -f done ]; do sleep 5; done',
        'tail -5 a.log; date',
      ]) {
        expect(pre(cmd), isEmpty, reason: cmd);
      }
    }, skip: skip);

    test('in the foreground, where its output is read, nothing is refused', () {
      expect(pre('python a.py; tail -5 a.log', background: false), isEmpty);
    }, skip: skip);
  });

  group('the rules no machine can see', () {
    test('each request carries them: restate, root cause first, look before asking, follow the rules', () {
      final out = runHook(repo, 'prompt');
      // ID-843: guesses stated as readings, twice on 2026-12-11 hours after ID-822 wrote the rule against them.
      for (final phrase in [
        'restate the outcome',
        'root cause first',
        'before asking',
        'Follow every documented rule',
        'finish all the work',
        'quotes the line it rests on',
        // ID-856: "nothing needed" was said on 2026-12-12 while a step waited on Andrew's login.
        'name who must act',
        // ID-1100: Merlin emails were spoken of as his on 2026-12-23, with the rule already in CONTEXT.md.
        'The test router runs stock',
        // ID-1101 and ID-1102: held only by private memory notes until build 628.
        'English only',
        'without evidence',
        'what it is, why, and that what he relies on still works',
        // ID-1271: refused 59 times in nine days, some of them empty ones.
        'not even an empty one',
      ]) {
        expect(out, contains(phrase), reason: phrase);
      }
    }, skip: skip);
  });

  // ID-855: on 2026-12-12 the router was sent `sh` (its memory tool), `diff` and curl to an address, each found once
  // before and kept only in Claude's memory.
  group('commands for the router', () {
    const ssh = "ssh -i ~/.ssh/k -o BatchMode=yes root@router.test /bin/sh";
    String viaWsl(String body) => "wsl.exe -e sh -c '$ssh' <<'EOF'\n$body\nEOF";

    test('a tool BusyBox lacks is denied, and the denial names what to use', () {
      for (final tool in ['seq', 'tee', 'uniq', 'logread', 'timeout', 'diff']) {
        final out = pre(repo, viaWsl('echo x | $tool /tmp/a'));
        expect(out, contains(kDeny), reason: tool);
        expect(out, contains('no $tool'), reason: tool);
      }
    }, skip: skip);

    test('sh is denied for /bin/sh, command -v and curl to an address are denied', () {
      expect(pre(repo, viaWsl('sh /tmp/x.sh')), allOf(contains(kDeny), contains('/bin/sh')));
      expect(pre(repo, viaWsl('command -v jq')), contains(kDeny));
      expect(pre(repo, viaWsl('curl -s https://1.1.1.1/cdn-cgi/trace')), allOf(contains(kDeny), contains('--resolve')));
    }, skip: skip);

    test('the R helper is checked too', () {
      expect(pre(repo, "source lib.sh\necho 'diff /tmp/a /tmp/b' | R"), contains(kDeny));
      expect(pre(repo, "R <<'EOF'\nseq 1 3\nEOF"), contains(kDeny));
    }, skip: skip);

    // ID-1216: a command built by hand is denied even when the router could run it, and sent to the script instead.
    test('what the router has is not called missing, and is sent to the router script', () {
      for (final body in [
        'cmp /tmp/a /tmp/b && /bin/sh /tmp/x.sh; i=0; while [ \$i -lt 3 ]; do i=\$((i+1)); done',
        'curl -s --resolve www.example.com:443:1.2.3.4 https://www.example.com/',
      ]) {
        final out = pre(repo, viaWsl(body));
        expect(out, allOf(contains(kDeny), contains('ID-1216'), contains('scripts/router.sh')), reason: body);
        expect(out, isNot(contains('ID-855')), reason: body);
      }
    }, skip: skip);

    test('any ssh to the login the router script reads is denied, and nothing else is', () {
      expect(pre(repo, 'ssh someone@router.test uptime'), isEmpty, reason: 'control: the login is not known yet');
      File('${repo.path}/.claude/testing/router-login')
        ..createSync(recursive: true)
        ..writeAsStringSync('ROUTER_LOGIN=someone@router.test\n');
      expect(pre(repo, 'ssh someone@router.test uptime'), contains('ID-1216'));
      expect(pre(repo, "wsl.exe -e sh -c 'ssh -i k other@router.test uptime'"), contains('ID-1216'));
      expect(pre(repo, 'sh scripts/router.sh run /tmp/x.sh'), isEmpty);
      expect(pre(repo, "ROUTER_SSH='ssh someone@router.test' sh scripts/check-reboot.sh"), isEmpty, reason: 'the project check takes the way in');
      expect(pre(repo, 'ping router.test'), isEmpty);
      expect(pre(repo, 'ssh macbook uptime'), isEmpty);
    }, skip: skip);

    test('other ssh hosts and local commands are allowed', () {
      expect(pre(repo, 'ssh macbook "diff a b; sh x.sh"'), isEmpty, reason: 'not the router');
      expect(pre(repo, 'diff a b; timeout 5 ls'), isEmpty, reason: 'local');
    }, skip: skip);
  });

  // ID-1210: on 2026-12-26 watchers of Claude's own missed a failed step that scripts/watch-pr.sh acts on.
  group('watching a run', () {
    test('gh run watch and gh pr checks --watch are denied, and the script is named', () {
      for (final c in ['gh run watch 123', 'cd x && gh run watch', 'GH_TOKEN= gh pr checks 122 --watch', 'gh pr checks 122 --interval 30 --watch | tail']) {
        expect(pre(repo, c), allOf(contains(kDeny), contains('scripts/watch-pr.sh')), reason: c);
      }
    }, skip: skip);

    test('a single look, the script, and the words in a search are allowed', () {
      for (final c in ['gh pr checks 122', 'gh run view 123 --json status', 'sh scripts/watch-pr.sh 122', 'grep -rn "gh run watch" scripts']) {
        expect(pre(repo, c), isEmpty, reason: c);
      }
    }, skip: skip);
  });

  // ID-1310: a command that only searches for these words was judged as if it ran them.
  group('words a command only names', () {
    const named = [
      'grep -rn "then git commit now" scripts',
      "grep -n 'a git push here' CLAUDE.md | head -3",
      'echo "next: gh workflow run release.yml"',
      'git log --grep "x dart format lib" --oneline',
      'grep -n "use sed -i lib/a.dart" CLAUDE.md',
    ];
    test('are let through', () {
      for (final c in named) {
        expect(pre(repo, c), isEmpty, reason: c);
      }
    }, skip: skip);

    // Not a form with nothing before the word but a quote or a bracket, as in "$(git push)": the rules look for a space
    // or a separator there, and did before ID-1310.
    test('still count when the command runs them, after another command, in a pipe or in an if', () {
      for (final c in [
        'grep x a.txt; git push origin dev',
        'cat a.txt && git commit -m "v0.0.1 build 1 - x"',
        "echo it # don't\ngit push origin dev",
        'echo now git push origin dev | sh',
        'echo "\$( git push origin dev )"',
        "cat a.txt; echo 'open\ngit push origin dev",
        'if true; then git push origin dev; fi',
      ]) {
        expect(pre(repo, c), contains(kDeny), reason: c);
      }
    }, skip: skip);
  });

  // ID-1249: GitHub starts such a run and then refuses each job, as on 2026-12-22 and 2026-12-26.
  group('a store workflow from a branch without the store keys', () {
    test('is denied, naming the branch', () {
      for (final c in [
        'gh workflow run promote.yml --ref try/build-632 -f build=632',
        'ls; gh workflow run play_listing.yml -f check_only=true --ref=try/spanish',
        'env -u GH_TOKEN gh workflow run app_store_listing.yml -r "try/x"',
      ]) {
        expect(pre(repo, c), allOf(contains(kDeny), contains('ID-1249'), contains('try/')), reason: c);
      }
    }, skip: skip);

    test('from main, dev or a tag, or of another workflow, it is allowed', () {
      for (final c in [
        'gh workflow run promote.yml -f build=632',
        'gh workflow run play_listing.yml --ref main',
        'gh workflow run app_store_listing.yml --ref dev',
        'gh workflow run promote.yml --ref v0.8.263',
        'gh workflow run quality_and_security.yml --ref try/mac',
        'gh workflow run quality_and_security.yml --ref try/mac; gh workflow run promote.yml --ref main',
      ]) {
        expect(pre(repo, c), isNot(contains('ID-1249')), reason: c);
      }
    }, skip: skip);
  });

  // ID-1218: seen twice on 2026-12-25. Git Bash turns /c/Users into C:/Users for a program's arguments, except with
  // MSYS_NO_PATHCONV set, and never inside code.
  group('a Git Bash path given to Python', () {
    test('is denied where nothing converts it', () {
      for (final c in [
        'MSYS_NO_PATHCONV=1 python /c/Users/a/x.py',
        'export MSYS_NO_PATHCONV=1; ls; python3 x.py --in=/c/Users/a',
        'python -c "print(open(\'/c/Users/a/x\').read())"',
      ]) {
        expect(pre(repo, c), allOf(contains(kDeny), contains('ID-1218')), reason: c);
      }
    }, skip: skip);

    test('is allowed where Git Bash converts it, and a drive path always is', () {
      for (final c in [
        'python /c/Users/a/x.py',
        'MSYS_NO_PATHCONV=1 python C:/Users/a/x.py',
        'MSYS_NO_PATHCONV=1 wsl.exe -e ls /c/x; python x.py',
        'python -c "print(1)"',
      ]) {
        expect(pre(repo, c), isEmpty, reason: c);
      }
    }, skip: skip);
  });

  test('the hooks are wired in .claude/settings.json', () {
    final settings = File('.claude/settings.json').readAsStringSync();
    for (final mode in ['pre', 'post', 'prompt']) {
      expect(settings, contains('check-bash-rules.sh\\" $mode'), reason: mode);
    }
    expect(settings, contains('"PreToolUse"'));
    expect(settings, contains('"UserPromptSubmit"'));
  });

  test('the marker the hook writes is not committed', () {
    expect(File('.gitignore').readAsStringSync(), contains('.claude/full-test-passed'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/analyze-passed'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/full-test-started.*'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/testing/'), reason: 'the log is in .claude/testing/logs/');
    expect(File('.gitignore').readAsStringSync(), contains('.claude/ios-tests-passed'));
    expect(File('.gitignore').readAsStringSync(), contains('.claude/ios-simulator-passed'));
  });
}
