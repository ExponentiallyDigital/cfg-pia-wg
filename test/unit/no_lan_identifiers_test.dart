// test/unit/no_lan_identifiers_test.dart - the maintainer's real LAN must never reach the repo.
//
// Build 409 committed `.claude/testing/2026-06-09_10-40_e2e_manual_test.md`, a verbatim SSH session
// log carrying a DDNS hostname, a LAN IP, a router login name and a PIA username. It was caught
// before the push, but only by hand. Working agreement in `.claude/CONTEXT.md`.
//
// The real values cannot be listed here - writing them into a test would commit the very thing the
// test exists to prevent. So this checks the two structural properties instead: verbatim hardware
// logs stay out of the working tree, and any MAC address written down is a visibly invented one.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Directories git never sees, plus the build and coverage output.
const _skipDirs = {'.git', '.dart_tool', 'build', 'coverage', '.gradle', '.idea'};

/// `.claude/testing/` is gitignored on purpose - it holds verbatim SSH and app session output,
/// which is full of real hostnames, addresses and MACs. Scrubbing those file by file is what
/// failed in build 409; ignoring the directory wholesale is the fix, and the first test below
/// is what enforces that it stays ignored. So it is exempt from the MAC scan rather than
/// exempt from the rules.
const _ignoredPath = '.claude/testing';

/// MAC addresses that are obviously placeholders: every octet is drawn from a repeating or
/// sequential pattern. A real NIC address will not survive this.
final _inventedMac = RegExp(r'^(([0-9A-F])\2:)|^(00:01:02|05:04:03|0A:0B:0C|FF:F0:E0|DE:AD:BE)');

final _macPattern = RegExp(r'\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b');

Iterable<File> _repoFiles() sync* {
  final stack = <Directory>[Directory('.')];
  while (stack.isNotEmpty) {
    for (final e in stack.removeLast().listSync()) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (e is Directory) {
        if (!_skipDirs.contains(name)) stack.add(e);
      } else if (e is File && const {'.md', '.dart', '.sh', '.py', '.svg', '.yaml', '.txt'}.any(name.endsWith)) {
        // Uri.path normalises Windows separators to '/', so this matches on both platforms.
        if (e.uri.path.contains(_ignoredPath)) continue;
        yield e;
      }
    }
  }
}

/// The maintainer's own list of words that must not appear anywhere (ID-967): router login names, a DDNS
/// name, device names in any case. It lives on his machine only, in the ignored `.claude/testing/`, so
/// the words never enter the repo, and a machine without it (CI, a clone) skips the check.
const _privateNamesFile = '.claude/testing/private-names.txt';

/// The words in [text]: one a line, blank lines and `#` lines left out, lower-cased for a case-blind match.
List<String> privateWords(String text) => [
      for (final l in const LineSplitter().convert(text))
        if (l.trim().isNotEmpty && !l.trim().startsWith('#')) l.trim().toLowerCase(),
    ];

/// Where any of [words] appears in [files] (path to text), as `path:line  entry N`. The word itself is
/// never printed, so a failing run does not copy a private name into a log.
List<String> privateNameOffenders(Map<String, String> files, List<String> words) {
  final offenders = <String>[];
  files.forEach((path, text) {
    final lines = const LineSplitter().convert(text);
    for (var i = 0; i < lines.length; i++) {
      final lower = lines[i].toLowerCase();
      for (var w = 0; w < words.length; w++) {
        if (lower.contains(words[w])) offenders.add('$path:${i + 1}  entry ${w + 1}');
      }
    }
  });
  return offenders;
}

/// Every file git tracks, plus any new one not yet added and not ignored, so a name is caught before `git add`.
/// A file with a zero byte early on is binary and left out.
Map<String, String> _trackedTexts() {
  final listed = Process.runSync('git', ['ls-files', '--cached', '--others', '--exclude-standard']).stdout.toString();
  final texts = <String, String>{};
  for (final path in const LineSplitter().convert(listed)) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    if (bytes.take(8000).contains(0)) continue;
    texts[path] = utf8.decode(bytes, allowMalformed: true);
  }
  return texts;
}

void main() {
  // ID-967: the patterns below catch shapes (a MAC, an Arc name, a model); a login name or a DDNS name has
  // no shape, so the maintainer lists those words in an ignored file and this fails when one is written down.
  group('private names the maintainer lists', () {
    test('the check finds a listed word in any case, and prints the entry, not the word', () {
      final words = privateWords('# a comment\n\n  Invented-Login_9  \nsecond-word\n');
      expect(words, ['invented-login_9', 'second-word']);
      final offenders = privateNameOffenders({
        'a.md': 'nothing here\nlogin as INVENTED-login_9 today',
        'b.md': 'clean',
      }, words);
      expect(offenders, ['a.md:2  entry 1']);
      expect(offenders.join(), isNot(contains('invented')));
    });

    test('no tracked file holds a word from the maintainer\'s private list', () {
      final list = File(_privateNamesFile);
      if (!list.existsSync()) {
        markTestSkipped('$_privateNamesFile is absent: it is the maintainer\'s own list and is never committed');
        return;
      }
      final offenders = privateNameOffenders(_trackedTexts(), privateWords(list.readAsStringSync()));
      expect(offenders, isEmpty,
          reason: 'a word from $_privateNamesFile is written in a tracked file (the entry number is its line in '
              'that list); use an invented value:\n${offenders.join('\n')}');
    });
  });

  test('verbatim hardware session logs are not tracked by git', () {
    // `.claude/testing/` holds raw SSH and app output, so it is ignored wholesale rather than
    // scrubbed file by file - scrubbing relies on spotting every identifier, which failed once.
    final ignored = File('.gitignore').readAsLinesSync().map((l) => l.trim());
    expect(ignored, contains('.claude/testing/'), reason: '.claude/testing/ must stay in .gitignore - see .claude/CONTEXT.md');

    final tracked = Process.runSync('git', ['ls-files', '.claude/testing']).stdout.toString().trim();
    expect(tracked, isEmpty, reason: 'these files are verbatim hardware logs and must not be tracked:\n$tracked');
  });

  // ID-119: the voice guide is covered by the rule above, and named on its own because tracking it
  // would do something worse than leak an address.
  test('the voice guide is not tracked by git', () {
    const guide = '.claude/testing/voice-guide.md';
    final tracked = Process.runSync('git', ['ls-files', guide]).stdout.toString().trim();
    expect(tracked, isEmpty,
        reason: '$guide is the one document that connects Andrew to a pseudonymous site. Committing it publishes '
            'that link, and deleting it later does not take it out of git history. Take it out of the index with '
            '`git rm --cached $guide`, leaving the file on disk: .claude/testing/ is already in .gitignore.');
  });

  test('every MAC address written down is a visibly invented one', () {
    final offenders = <String>[];
    for (final file in _repoFiles()) {
      final lines = file.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in _macPattern.allMatches(lines[i])) {
          final mac = m.group(0)!.toUpperCase();
          if (mac == 'AA:BB:CC:DD:EE:FF') continue;
          if (_inventedMac.hasMatch(mac)) continue;
          offenders.add('${file.path}:${i + 1}  $mac');
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'use an invented MAC such as AA:BB:CC:DD:EE:FF - see .claude/CONTEXT.md:\n${offenders.join('\n')}');
  });

  // MACs have been guarded since 2026-09-07. Hostnames and addresses were not, and both leaked
  // into ARCHITECTURE.md and a plan on 2026-09-08 while a screen mock-up was written up - the
  // sweep caught them, but only because it was run by hand. The rule covers all three, so now so
  // does the guard.
  test('no device hostname from the maintainer network is written down', () {
    // Every device on that network is named Arc<Something>. Nothing in this repo needs to be.
    final pattern = RegExp(r'\bArc[A-Z][A-Za-z0-9]');
    final offenders = <String>[];
    for (final file in _repoFiles()) {
      final lines = file.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (pattern.hasMatch(lines[i])) offenders.add('${file.path}:${i + 1}  ${lines[i].trim()}');
      }
    }
    expect(offenders, isEmpty,
        reason: 'use a generic device name - Laptop, Console, NAS:\n${offenders.join('\n')}');
  });

  test('no address from the maintainer LAN subnet is written down', () {
    // That LAN sits on the 192.168.0 prefix - written without a fourth octet here, because this
    // comment is inside the range the test scans and the first draft flagged itself. Examples
    // belong in 192.168.1.x, and 192.168.50.1 is the ASUS factory default, a documented constant
    // rather than anybody's address.
    final pattern = RegExp(r'\b192\.168\.0\.\d{1,3}\b');
    final offenders = <String>[];
    for (final file in _repoFiles()) {
      final lines = file.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in pattern.allMatches(lines[i])) {
          // .1 is the gateway address everyone writes; it is not a device on that network.
          if (m.group(0) == '192.168.0.1') continue;
          offenders.add('${file.path}:${i + 1}  ${m.group(0)}');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'use 192.168.1.x for examples:\n${offenders.join('\n')}');
  });

  // A PIA username is half a credential: it names the account the watchdog asks for tokens with,
  // and it reaches the repo the way the LAN addresses did - inside a router log pasted into a work
  // item. Guarded from 2026-09-21, after one turned up twice in BACKLOG.md.
  test('no PIA username is written down', () {
    // Shape, not values, for the same reason no MAC is named here. A PIA username is a letter and
    // a run of digits; `p123456789` is this repo's invented one. A `$user` in a log template has no
    // digits of its own, so it does not match.
    final pattern = RegExp(r'\bfor user ([A-Za-z]\d{4,})\b');
    final offenders = <String>[];
    for (final file in _repoFiles()) {
      final lines = file.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in pattern.allMatches(lines[i])) {
          if (m.group(1) == 'p123456789') continue;
          offenders.add('${file.path}:${i + 1}  ${m.group(1)}');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'use the invented username p123456789:\n${offenders.join('\n')}');
  });

  // A router MODEL is not an identifier the way a MAC or a hostname is, but it is usable intel:
  // it names the exact hardware, its firmware family and its published vulnerabilities. Guarded
  // from 2026-09-11, after a sweep found the maintainer's model in the README, TESTING, three
  // ARCHITECTURE samples, four test fixtures and two source comments.
  test('no router model from the maintainer network is written down', () {
    // Every real ASUS model carries digits in the part after the hyphen; none are named here,
    // because this comment is inside the range the test scans and the first draft flagged itself.
    // The invented placeholders this repo uses carry none: RT-ABCD for a router, RT-EFGH for a node.
    // So the rule is simply "no model token with a number in it", which needs no real model
    // written down here - the same reason the MAC check tests for shape rather than for values.
    final pattern = RegExp(r'\b(?:RT|GT|DSL|TUF|BRT|EBA|XT|XD)-[A-Z]{1,3}\d{2,6}[A-Z]?\b');
    final offenders = <String>[];
    for (final file in _repoFiles()) {
      final lines = file.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in pattern.allMatches(lines[i])) {
          // The one real model the repo may name: the EXAMPLE answer in the bug-report template,
          // and the same string in the issue body the About screen prefills. It tells a reporter
          // what shape of answer is wanted, it is not the maintainer's hardware, and a separate
          // test already pins those two copies to each other.
          if (m.group(0) == 'RT-AX86U') continue;
          offenders.add('${file.path}:${i + 1}  ${m.group(0)}');
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'use RT-ABCD for a router and RT-EFGH for a mesh node:\n${offenders.join('\n')}');
  });
}
