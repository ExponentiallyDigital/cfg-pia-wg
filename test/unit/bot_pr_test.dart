// test/unit/bot_pr_test.dart - the weekly workflow's pull requests say what they change, how it was checked and what
// to do, in plain words (ID-828). Andrew found them hard to understand on 2026-12-11: they opened with the workflow's
// reasoning and work-item numbers, put the action last, and the packages one pasted `flutter pub outdated` whole.
import 'package:flutter_test/flutter_test.dart';

import '../../tool/android_tools.dart';
import '../../tool/bot_pr.dart';

// PR #96's `flutter pub upgrade` lines, 2026-11-30, with an unchanged one and an added and a removed one.
const String _upgrade = '''
Resolving dependencies...
Downloading packages...
> asn1lib 1.6.9 (was 1.6.8)
> coverage 1.16.2 (was 1.16.1)
> dartssh2 4.3.0 (was 4.1.0)
> material_ui 1.12.0 (was 1.11.1)
> purchases_flutter 11.0.7 (was 11.0.4) (12.1.0 available)
  cross_file 0.3.5+5 (0.4.0 available)
+ newthing 1.0.0
- oldthing 0.2.0
! cli_util 0.6.2 (overridden)
Changed 7 dependencies!
''';

const String _pubspec = '''
name: cfg_pia_wg
dependencies:
  flutter:
    sdk: flutter
  dartssh2: ^4.1.0
  material_ui: ^1.11.1
  purchases_flutter: ^11.0.0
dev_dependencies:
  coverage: ^1.16.0
dependency_overrides:
  cli_util: ^0.6.0
''';

const _passed = [Check('analyze', 'success'), Check('tests', 'success'), Check('debug build', 'success')];

void main() {
  test('a move is patch, minor or major, and below 1.0.0 a minor move is major, as Dart reads it', () {
    expect(bumpKind('3.50.1', '3.50.2'), 'patch');
    expect(bumpKind('4.1.0', '4.3.0'), 'minor');
    expect(bumpKind('11.0.7', '12.1.0'), 'major');
    expect(bumpKind('0.3.5+5', '0.4.0'), 'major');
    expect(bumpKind('0.3.5', '0.3.6'), 'patch');
    expect(bumpKind('9.9', '9.9.3'), 'patch');
  });

  test('the checks read as ticks and crosses, and a failure says the PR is a draft and which failed', () {
    final checks = parseChecks('analyze=success;tests=failure;debug build=skipped');
    expect(checks.map((c) => c.passed), [true, false, false]);
    final body = flutterPr(pinned: '3.50.1', latest: '3.50.2', checks: checks).body;
    expect(body, contains('**Checked in this run:** analyze ✅ · tests ❌ · debug build ❌'));
    expect(body, contains('this PR is a draft: tests (failure), debug build (skipped)'));
    expect(flutterPr(pinned: '3.50.1', latest: '3.50.2', checks: _passed).body, isNot(contains('draft')));
  });

  group('Flutter', () {
    test('the title names both versions and the kind, and the body says what to do, in order', () {
      final pr = flutterPr(pinned: '3.50.1', latest: '3.50.2', checks: _passed, replaces: [95]);
      expect(pr.title, 'Weekly Flutter: 3.50.1 → 3.50.2 (patch)');
      final body = pr.body;
      expect(body.indexOf('**What this does:**'), 0, reason: 'it opens with what it does');
      expect(body, contains('| Flutter | 3.50.1 | 3.50.2 |'));
      expect(body, contains('`flutter upgrade`'));
      expect(body, contains('github.com/flutter/flutter/blob/stable/CHANGELOG.md'), reason: "a patch's fixes are in the changelog");
      expect(body, contains('builds the release bundle'), reason: 'where an R8 failure shows (ID-623)');
      expect(body, contains('**Replaces** #95, now closed.'));
      expect(body, isNot(contains('ID-410')), reason: "the workflow's work items aren't Andrew's business here");
    });

    test("a minor or major move points to the release notes, where breaking changes are", () {
      expect(flutterPr(pinned: '3.50.2', latest: '3.51.0', checks: _passed).body, contains('docs.flutter.dev/release/release-notes'));
    });
  });

  group('Android build tools', () {
    const tools = [
      ToolMove('Gradle', '9.9.2', '9.9.3', '9.5.0'),
      ToolMove('Android Gradle plugin', '9.5.2', '9.5.3', '9.4'),
      ToolMove('Kotlin', '2.4.21', '2.5.0', '2.4.20'),
    ];

    test('the title names each tool that moves, with its new version (PR #100)', () {
      final pr = androidPr(tools: tools, flutter: '3.50.1', checks: _passed, replaces: [97]);
      expect(pr.title, 'Weekly Android build tools: Gradle 9.9.3, Android Gradle plugin 9.5.3, Kotlin 2.5.0');
      expect(pr.body, contains('| Kotlin | 2.4.21 | **2.5.0** | 2.4.20 |'));
      expect(pr.body, contains('Gradle, Android Gradle plugin and Kotlin are newer than Flutter 3.50.1 has been tested with'));
      expect(pr.body, isNot(contains('ID-')), reason: "the workflow's work items aren't Andrew's business here");
      expect(pr.body, contains('**Replaces** #97, now closed.'));
      expect(pr.body, contains('builds the release bundle'));
    });

    test("a tool that doesn't move is in the table and not the title, and no limit passed means no warning", () {
      const within = [ToolMove('Gradle', '9.3.0', '9.3.1', '9.5.0'), ToolMove('Kotlin', '2.4.0', '2.4.0', '2.4.20')];
      final pr = androidPr(tools: within, flutter: '3.50.1', checks: _passed);
      expect(pr.title, 'Weekly Android build tools: Gradle 9.3.1');
      expect(pr.body, contains('| Kotlin | 2.4.0 | 2.4.0 (latest) | 2.4.20 |'));
      expect(pr.body, isNot(contains('Worth knowing')));
      expect(pr.body, isNot(contains('Replaces')));
    });

    // ID-842: Kotlin held to what the CodeQL security check supports, and the PR says why.
    test('a tool held below its newest release says so, with what holds it', () {
      const held = [
        ToolMove('Gradle', '9.9.2', '9.9.3', '9.5.0'),
        ToolMove('Kotlin', '2.4.21', '2.4.21', '2.4.20', newest: '2.5.0', ceiling: '2.4.29'),
      ];
      final pr = androidPr(tools: held, flutter: '3.50.1', checks: _passed);
      expect(pr.title, 'Weekly Android build tools: Gradle 9.9.3');
      expect(pr.body, contains('| Kotlin | 2.4.21 | 2.4.21 (held) | 2.4.20 |'));
      expect(pr.body, contains('**Held back:** Kotlin 2.5.0 is out, but the CodeQL security check builds with Kotlin up to 2.4.29 only'));
      expect(pr.body, contains('This PR takes 2.4.21'));
      expect(androidPr(tools: tools, flutter: '3.50.1', checks: _passed).body, isNot(contains('Held back')));
      final read = readTools(toolsJson(held, '3.50.1'));
      expect(read.last.held, isTrue);
      expect('${read.last.newest} ${read.last.ceiling}', '2.5.0 2.4.29');
    });

    test('reads what android_tools.dart --check wrote', () {
      final read = readTools(toolsJson(tools, '3.50.1'));
      expect(read.map((t) => '${t.name} ${t.latest} ${t.limit}'), ['Gradle 9.9.3 9.5.0', 'Android Gradle plugin 9.5.3 9.4', 'Kotlin 2.5.0 2.4.20']);
    });
  });

  // ID-834: the weekly helper check's PR, for jq and mailsend-go on stock routers.
  group('router helpers', () {
    final helpers = [
      {'name': 'jq', 'current': '1.8.2', 'latest': '1.8.2', 'notes': 'https://github.com/jqlang/jq/releases/tag/jq-1.8.2'},
      {'name': 'mailsend-go', 'current': 'v1.0.15', 'latest': 'v1.0.16', 'notes': 'https://github.com/muquit/mailsend-go/releases/tag/v1.0.16'},
    ];
    const checks = [Check('checksums', 'success'), Check('options the app uses', 'success'), Check('tests', 'success')];

    test('the title names each helper that moves, and the table every helper, with its release notes', () {
      final pr = helpersPr(helpers: helpers, checks: checks, replaces: [102]);
      expect(pr.title, 'Weekly router helpers: mailsend-go v1.0.16');
      expect(pr.body, contains('| mailsend-go | v1.0.15 | **v1.0.16** | https://github.com/muquit/mailsend-go/releases/tag/v1.0.16 |'));
      expect(pr.body, contains('| jq | 1.8.2 | 1.8.2 (latest) |'));
      expect(pr.body, contains('**Checked in this run:** checksums ✅ · options the app uses ✅ · tests ✅'));
      expect(pr.body, contains('send a test email'));
      expect(pr.body, contains('**Replaces** #102, now closed.'));
      expect(pr.body, isNot(contains('ID-')));
    });

    test('a checksum that fails makes it a draft and says so', () {
      final pr = helpersPr(helpers: helpers, checks: const [Check('checksums', 'failure')]);
      expect(pr.body, contains('this PR is a draft: checksums (failure)'));
    });
  });

  group('packages', () {
    test('the upgrade lines are read: moved, added, removed and held back, and nothing else', () {
      final moves = parseUpgrade(_upgrade);
      expect(moves.map((p) => '${p.name} ${p.from}>${p.to} ${p.available}'), [
        'asn1lib 1.6.8>1.6.9 null',
        'coverage 1.16.1>1.16.2 null',
        'dartssh2 4.1.0>4.3.0 null',
        'material_ui 1.11.1>1.12.0 null',
        'purchases_flutter 11.0.4>11.0.7 12.1.0',
        'cross_file 0.3.5+5>0.3.5+5 0.4.0',
        'newthing null>1.0.0 null',
        'oldthing 0.2.0>null null',
      ]);
    });

    test("who uses a package comes from pubspec.yaml's sections", () {
      expect(packageUsers(_pubspec), {
        'flutter': 'the app',
        'dartssh2': 'the app',
        'material_ui': 'the app',
        'purchases_flutter': 'the app',
        'coverage': 'dev tools',
      });
    });

    test('the title counts what moved and what is held back, and the table puts the app first (PR #96)', () {
      final pr = packagesPr(upgrade: _upgrade, pubspec: _pubspec, lockfilesChanged: true, checks: _passed);
      expect(pr.title, 'Weekly packages: 7 updated, 1 held back');
      final body = pr.body;
      expect(body, contains('and the Android libraries in the Gradle lockfiles'));
      final rows = [for (final l in body.split('\n')) if (l.startsWith('| ') && !l.startsWith('| Package') && !l.startsWith('| ---')) l];
      expect(rows, [
        '| dartssh2 | 4.1.0 | 4.3.0 | minor | the app |',
        '| material_ui | 1.11.1 | 1.12.0 | minor | the app |',
        '| purchases_flutter | 11.0.4 | 11.0.7 | patch | the app |',
        '| coverage | 1.16.1 | 1.16.2 | patch | dev tools |',
        '| asn1lib | 1.6.8 | 1.6.9 | patch | indirect |',
        '| newthing | - | 1.0.0 | added | indirect |',
        '| oldthing | 0.2.0 | - | removed | indirect |',
      ]);
      expect(body, contains('dartssh2 4.1.0 → 4.3.0 (minor, the SSH library every router call goes through)'));
      expect(body, contains('**Held back:** purchases_flutter 12.1.0 is out (major).'));
      expect(body, isNot(contains('cross_file')), reason: "an indirect package left behind isn't Andrew's decision");
      expect(body, contains('connect to the router'));
      expect(body, isNot(contains('Showing outdated packages')), reason: "pub outdated's own text isn't pasted any more");
    });

    test('a week when only the Android libraries moved says so, and asks for no emulator check', () {
      final pr = packagesPr(upgrade: 'Resolving dependencies...\nNo dependencies changed.\n', pubspec: _pubspec, lockfilesChanged: true, checks: _passed);
      expect(pr.title, 'Weekly packages: Android libraries only');
      expect(pr.body, contains('No Dart package moved'));
      expect(pr.body, isNot(contains('emulator')));
    });
  });
}
