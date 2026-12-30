// test/unit/workflow_names_test.dart - the names on GitHub's Actions page, and that a step shows what it does as it does it
// (ID-1339).
//
// On 2026-12-30 the App Store listing's step showed nothing for 15 minutes and then everything at once, and the two stores'
// workflows had drifted apart in what they call the same thing. Andrew approved the names below. Some must not change at all:
// GitHub and our own scripts look for them, and a renamed one would stop a merge or a release instead of a test here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final Map<String, String> _workflows = {
  for (final f in Directory('.github/workflows').listSync().whereType<File>())
    f.uri.pathSegments.last: f.readAsStringSync().replaceAll('\r\n', '\n'),
};

/// Whether [yml] runs Python and lets it hold back what it prints.
bool holdsBack(String yml) => RegExp(r'^[^#\n]*python3?\b', multiLine: true).hasMatch(yml) && !RegExp(r'^env:\n(?:  .*\n)*  PYTHONUNBUFFERED: "1"$', multiLine: true).hasMatch(yml);

/// The value of the first line of [yml] that starts with [key].
String? _top(String yml, String key) => RegExp('^$key: "(.*)"\$', multiLine: true).firstMatch(yml)?.group(1);

List<String> _names(String yml, String indent) =>
    [for (final m in RegExp('^$indent' r'name: "?(.*?)"?$', multiLine: true).allMatches(yml)) m.group(1)!];

void main() {
  test('every workflow that runs Python shows its output as it comes', () {
    expect(_workflows.length, 12);
    expect([for (final e in _workflows.entries) if (holdsBack(e.value)) e.key], isEmpty);
    expect(holdsBack('jobs:\n  a:\n    steps:\n      - run: python3 x.py\n'), isTrue, reason: 'the check itself');
    expect(holdsBack('jobs:\n  a:\n    env:\n      PYTHONUNBUFFERED: "1"\n    steps:\n      - run: python3 x.py\n'), isTrue, reason: 'one job of several');
  });

  test('the two stores have the same names, but for the store', () {
    String same(String s) => s.replaceAll('Google Play', 'STORE').replaceAll('the App Store', 'STORE').replaceAll('App Store', 'STORE').replaceAll('the STORE', 'STORE');
    final apple = _workflows['app_store_listing.yml']!, google = _workflows['play_listing.yml']!;
    expect(same(_top(google, 'name')!), same(_top(apple, 'name')!));
    expect(same(_names(google, '    ').single), same(_names(apple, '    ').single));
    // "TestFlight testers" and "What is waiting at Apple" have no twin, and a Dart tool checks Google's text.
    const own = {'TestFlight testers', 'What is waiting at Apple', 'Set up Flutter'};
    List<String> steps(String yml) => [for (final n in _names(yml, '      - ')) if (!own.contains(n)) n]..sort();
    expect(steps(google), steps(apple));
    final promote = _workflows['promote.yml']!;
    expect(_names(promote, '    '), ['Check the inputs', 'Promote on Google Play', 'Promote on the App Store']);
    final both = _names(promote, '      - ').skip(1).map(same).toList();
    expect(both.sublist(0, 3), both.sublist(3));
  });

  test('a store is named in full, and one thing has one name', () {
    for (final MapEntry(key: file, value: yml) in _workflows.entries) {
      for (final name in [?_top(yml, 'name'), ?_top(yml, 'run-name'), ..._names(yml, '    '), ..._names(yml, '      - ')]) {
        expect(name.replaceAll('Google Play', ''), isNot(contains(RegExp(r'\bPlay\b(?! already)'))), reason: '$file: $name');
        expect(name, isNot(contains(RegExp(r'\bTrack\b|google-auth|the store listing'))), reason: '$file: $name');
        expect(['Analyze', 'Test', 'Debug build'], isNot(contains(name)), reason: file);
      }
    }
  });

  test("each run's title says what it is and what for, and never in GitHub's own words alone", () {
    for (final MapEntry(key: file, value: yml) in _workflows.entries) {
      final title = _top(yml, 'run-name');
      expect(title, isNotNull, reason: '$file has none, so GitHub shows a commit message');
      if (title!.contains('github.event_name }}')) expect(title, contains("'scheduled'"), reason: file);
    }
    for (final file in ['app_store_listing.yml', 'play_listing.yml']) {
      expect(_workflows[file], contains("inputs.build && format('build {0} - ', inputs.build)"), reason: file);
    }
    expect(File('scripts/drive-release.sh').readAsStringSync(), contains(r'--ref main -f build="$BUILD"'));
  });

  test('the names that GitHub and our scripts look for are there', () {
    final checks = _workflows['quality_and_security.yml']!;
    // The checks GitHub requires before a merge to main (its rule set, read 2026-12-31).
    for (final job in ['Quality & static analysis', 'OSV dependency scan', 'Build debug APK', 'Build release bundle', 'MobSF security scan']) {
      expect(_names(checks, '    '), contains(job));
    }
    expect(_names(checks, '    '), contains(r'CodeQL (${{ matrix.language }})'));
    for (final language in ['actions', 'java-kotlin']) {
      expect(checks, contains('- language: $language\n'));
    }
    final release = _workflows['release.yml']!;
    expect(_names(release, '    '), containsAll(['Publish the Android release', 'Quality & security checks', 'Signed iOS build']));
    expect(_top(_workflows['promote.yml']!, 'name'), 'Promote release');
    expect(_workflows['rerun_unacquired.yml'], contains('workflows: ["${_top(release, 'name')}", "${_top(checks, 'name')}"]'));
  });

  test("Dependabot's titles start as the weekly updates' own do", () {
    final prefix = RegExp(r'^      prefix: "(.*)"$', multiLine: true).firstMatch(File('.github/dependabot.yml').readAsStringSync())!.group(1)!;
    expect(prefix, 'Weekly GitHub actions');
    expect(RegExp(r"BotPr\('Weekly ").allMatches(File('tool/bot_pr.dart').readAsStringSync()).length +
        RegExp("'Weekly packages: ").allMatches(File('tool/bot_pr.dart').readAsStringSync()).length, 5);
  });

  test('a wait on GitHub says what it waits for', () {
    expect(File('scripts/wait-for-checks.sh').readAsStringSync(), contains('min: still running: '));
    expect(File('scripts/wait-for-release.sh').readAsStringSync(), contains('min: waiting for the release'));
  });
}
