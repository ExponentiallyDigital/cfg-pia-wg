// test/unit/no_stray_root_file_test.dart - no unexplained file sits in the repository root (ID-1128).
//
// On 2026-12-24 a file named after the store key, holding the key file's path, sat in the root unnoticed. A file git
// neither tracks nor ignores fails here: add it if it belongs, or delete it. Its name is never added to .gitignore.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The files in the root of [repo] that git neither tracks nor ignores.
List<String> strayRootFiles(String repo) {
  final r = Process.runSync('git', ['-C', repo, 'ls-files', '--others', '--exclude-standard', '-z']);
  if (r.exitCode != 0) throw StateError('git ls-files failed: ${r.stderr}');
  return [for (final f in (r.stdout as String).split('\u0000')) if (f.isNotEmpty && !f.contains('/')) f];
}

void main() {
  // ID-1163: the weekly workflow tee'd its upgrade's output into the checkout and then ran the tests, so this test failed
  // there and every packages pull request was opened as a draft.
  test('the weekly workflow, which runs the tests afterwards, tees nothing into the checkout', () {
    final run = File('.github/workflows/weekly_updates.yml').readAsLinesSync().where((l) => !l.trimLeft().startsWith('#'));
    final targets = [
      for (final l in run)
        for (final m in RegExp(r'\|\s*tee\s+(?:-a\s+)?("[^"]*"|\S+)').allMatches(l)) m[1]!.replaceAll('"', ''),
    ];
    expect(targets, isNotEmpty);
    expect(targets.where((t) => !t.startsWith(r'$') && !t.startsWith('/')), isEmpty);
  });

  test('the repository root holds no file git does not know about', () {
    expect(strayRootFiles('.'), isEmpty, reason: 'git add it if it belongs in the project, or delete it');
  });

  test('control: a planted file is found, and an ignored one, a tracked one and one in a folder are not', () {
    final repo = Directory.systemTemp.createTempSync('stray_root_');
    addTearDown(() => repo.deleteSync(recursive: true));
    Process.runSync('git', ['init', '-q'], workingDirectory: repo.path);
    File('${repo.path}/.gitignore').writeAsStringSync('ignored.txt\n');
    File('${repo.path}/ignored.txt').writeAsStringSync('x');
    File('${repo.path}/sub/new.txt').createSync(recursive: true);
    Process.runSync('git', ['add', '.gitignore'], workingDirectory: repo.path);
    expect(strayRootFiles(repo.path), isEmpty);

    File('${repo.path}/goog_KEY_like name').writeAsStringSync('x');
    expect(strayRootFiles(repo.path), ['goog_KEY_like name']);
  });
}
