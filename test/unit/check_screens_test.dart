// test/unit/check_screens_test.dart - the check of only the screens that changed, and when full-test.sh leaves the check of
// every screen out (ID-1311). Both scripts run in a throwaway repository with a stand-in `flutter`, which notes each call.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../bash_rules_harness.dart';
import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

void main() {
  final skip = scriptToolsPresent(const ['git']) ? false : 'needs git and sh';
  late Directory repo;

  void write(String path, String text) => (File('${repo.path}/$path')..createSync(recursive: true)).writeAsStringSync(text);

  setUp(() {
    if (skip != false) return;
    repo = hookRepo();
    write('lib/l10n/app_en.arb', '{}');
    write('lib/l10n/app_de.arb', '{}');
    write('pubspec.yaml', 'name: x\nversion: 0.0.1+1\n');
    write('test/release/readme_screenshots_test.dart', "  testWidgets('04.6-dns.png', x);\n  testWidgets('06.0-app-log.png', x);\n");
    write('test/widgets/confirm_popups_fit_test.dart', '');
  });
  tearDown(() {
    if (skip == false) repo.deleteSync(recursive: true);
  });

  /// The calls the stand-in `flutter` noted for the picture test and the pop-ups' tests, each in a file of its own: runs side
  /// by side that add to one file lose lines on Windows.
  List<String> calls() {
    final noted = Directory('${repo.path}/calls');
    if (!noted.existsSync()) return const [];
    final lines = [for (final f in noted.listSync().whereType<File>()) f.readAsStringSync().trim()];
    noted.deleteSync(recursive: true);
    return [for (final l in lines) if (l.contains('README_SHOT') || l.contains('popups')) l];
  }

  group('check-screens.sh', () {
    /// A stand-in whose picture test knows the names in the file, and cuts text off in [cut].
    ProcessResult check(List<String> names, {String cut = 'none'}) {
      final bin = Directory.systemTemp.createTempSync('stand_in_flutter_');
      try {
        File('${bin.path}/flutter').writeAsStringSync('''#!/bin/sh
mkdir -p calls; echo "\$*" > "\$(mktemp calls/XXXXXX)"
case "\$*" in
  *README_SHOT*)
    name=\$(echo "\$*" | sed 's/.*?name=//')
    grep -Fq "\$name" test/release/readme_screenshots_test.dart || { echo 'No tests ran.'; exit 79; } ;;
esac
case "\$*" in *"FIT_LANGUAGE=$cut"*) echo '00:01 +0 -1: 04.6-dns.png [E]'; echo 'clipped: "Zu lang"'; exit 1 ;; esac
echo '00:01 +1: All tests passed!'
''');
        return runScript([
          '-c',
          r'chmod +x "$1/flutter"; d=$(cd "$1" && pwd); s=$2; shift 2; PATH="$d:$PATH" sh "$s" "$@"',
          'x',
          scriptPath(bin.path),
          scriptPath(File('scripts/check-screens.sh').absolute.path),
          ...names,
        ], workingDirectory: repo.path);
      } finally {
        bin.deleteSync(recursive: true);
      }
    }

    test('checks only the screen named, in every language at the three widths', () {
      final r = check(['04.6']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}', contains('04.6 passed, 6 runs'));
      final made = calls();
      for (final code in ['en', 'de']) {
        for (final width in [320, 360, 412]) {
          expect(made.where((c) => c.contains('FIT_LANGUAGE=$code ') && c.contains('MOCK_WIDTH=$width ')), isNotEmpty, reason: '$code $width');
        }
      }
      expect(made, everyElement(endsWith('readme_screenshots_test.dart?name=04.6')));
      expect(check(['04.6', '06.0']).exitCode, 0);
      final both = calls().where((c) => c.contains('dart?name=04.6 ') && c.contains('dart?name=06.0'));
      expect(both, hasLength(6), reason: 'two names cost no more runs than one');
    }, skip: skip);

    test('a name that matches nothing stops it before any other is checked, and lists the names there are', () {
      final r = check(['04.6', '04.7-dsn']);
      expect(r.exitCode, 2);
      expect('${r.stderr}', allOf(contains("called '04.7-dsn', so nothing was checked"), contains('06.0-app-log.png'), contains('confirm_popups')));
      expect(calls().where((c) => c.contains('FIT_LANGUAGE=de')), isEmpty);
    }, skip: skip);

    test('a set of pop-ups runs its own test, and no screen', () {
      final r = check(['confirm_popups']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(calls(), [contains('test/widgets/confirm_popups_fit_test.dart')]);
    }, skip: skip);

    test('text cut off in one language fails, naming it, and no name at all is refused', () {
      final r = check(['04.6'], cut: 'de');
      expect(r.exitCode, 1);
      expect('${r.stdout}', allOf(contains('In de.320'), contains('clipped: "Zu lang"'), isNot(contains('In en.'))));
      expect(check([]).exitCode, 2);
    }, skip: skip);
  });

  group('full-test.sh and the check of every screen', () {
    const note = 'the screens were not checked again';
    ProcessResult full({String output = '00:12 +2600: All tests passed!'}) =>
        fullTest(repo, output: output, during: r'mkdir -p calls; echo "$*" > "$(mktemp calls/XXXXXX)"');

    test('is made once, and left out, saying so, until something that draws a screen changes', () {
      final first = full();
      expect(first.exitCode, 0, reason: '${first.stdout}${first.stderr}');
      expect(calls(), hasLength(8), reason: 'two languages at four widths');
      expect('${first.stdout}', isNot(contains(note)));

      write('README.md', 'words');
      write('scripts/a.sh', ':');
      write('pubspec.yaml', 'name: x\nversion: 0.0.2+2\n');
      final second = full();
      expect(second.exitCode, 0, reason: '${second.stdout}${second.stderr}');
      expect('${second.stdout}', contains(note));
      expect(calls(), isEmpty);
      expect(File('${repo.path}/.claude/full-test-passed').existsSync(), isTrue);

      for (final (path, text) in [
        ('lib/a.dart', '// b'),
        ('lib/l10n/app_de.arb', '{"a": "b"}'),
        ('lib/new.dart', ''),
        ('pubspec.yaml', 'name: x\nversion: 0.0.2+2\ndependencies:\n'),
        ('pubspec.lock', 'x'),
        ('assets/icon/a.png', 'x'),
        ('test/release/readme_screenshots_test.dart', 'x'),
        ('test/screen_checks.dart', 'x'),
      ]) {
        write(path, text);
        expect('${full().stdout}', isNot(contains(note)), reason: path);
        expect(calls(), hasLength(8), reason: path);
      }
      File('${repo.path}/lib/new.dart').deleteSync();
      full();
      expect(calls(), hasLength(8), reason: 'a file taken away is a change too');
    }, skip: skip);

    test('a machine without the fonts records nothing, so the next one still makes it', () {
      final r = full(output: '00:12 +2600 ~40: All tests passed!\nAll tests skipped.');
      expect('${r.stdout}', contains('the fonts the picture test needs are not on this machine'));
      calls();
      full();
      expect(calls(), hasLength(8));
    }, skip: skip);
  });
}
