// test/unit/testing_folder_test.dart - .claude/testing stays sorted, and the live tests write into its logs folder (ID-1276).
//
// On 2026-12-28 the folder held 308 loose files in at least four naming styles, eight of its writers being live tests. Its
// README.md says what goes where. Git ignores the folder, so on GitHub and in a fresh copy there is nothing to check.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../live/live_log.dart';

const String _folder = '.claude/testing';

/// What may sit at the top: the index, and what scripts, tests or rules read there.
const Set<String> _files = {'README.md', 'failures.log', 'router-login', 'private-names.txt', 'voice-guide.md'};
const Set<String> _folders = {'runsheets', 'measurements', 'logs', 'languages', 'reviews', 'notes'};

/// Where scripts/log-failure.sh keeps how far it has read each session.
final RegExp _offset = RegExp(r'^failures-[A-Za-z0-9-]+\.offset$');

/// The names at the top of [folder] that belong in one of its folders.
List<String> looseIn(Directory folder) => [
      for (final e in folder.listSync())
        if (e.uri.pathSegments.lastWhere((s) => s.isNotEmpty) case final name
            when !(e is Directory ? _folders.contains(name) : _files.contains(name) || _offset.hasMatch(name)))
          name,
    ]..sort();

/// The Dart files in [folder] that name a file in .claude/testing themselves instead of asking [liveLogFile].
List<String> ownLogPaths(Directory folder) => [
      for (final f in folder.listSync().whereType<File>())
        if (f.path.endsWith('.dart') && f.readAsStringSync().contains("File('$_folder")) f.uri.pathSegments.last,
    ]..sort();

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('testing_folder_'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('nothing is loose at the top of .claude/testing', () {
    final folder = Directory(_folder);
    if (!folder.existsSync()) {
      markTestSkipped('no $_folder here: git ignores it');
      return;
    }
    expect(looseIn(folder), isEmpty, reason: 'put each in the folder $_folder/README.md gives for it, or delete it if it is yours and done with');
  });

  test('control: a loose file and an unknown folder are found, and what belongs is not', () {
    for (final f in [..._files, 'failures-834efee2-83ce.offset']) {
      File('${temp.path}/$f').writeAsStringSync('x');
    }
    for (final d in _folders) {
      Directory('${temp.path}/$d').createSync();
    }
    File('${temp.path}/logs/run.txt').writeAsStringSync('x');
    expect(looseIn(temp), isEmpty);

    File('${temp.path}/2026-12-28_live_app.log').writeAsStringSync('x');
    Directory('${temp.path}/1111').createSync();
    expect(looseIn(temp), ['1111', '2026-12-28_live_app.log']);
  });

  test('a live test\'s log goes in the logs folder, which is made, under a dated name', () {
    final file = liveLogFile('app', now: DateTime(2026, 12, 28, 14, 30, 5), dir: '${temp.path}/logs');
    expect(file.uri.pathSegments.last, '2026-12-28_143005_live-app.log');
    expect(file.parent.existsSync(), isTrue);
    expect(kLiveLogDir, '$_folder/logs');
  });

  test('no live test names its own log file, and each that writes one asks for it', () {
    final live = Directory('live');
    expect(ownLogPaths(live), isEmpty, reason: 'use liveLogFile (live/live_log.dart)');
    final asking = [
      for (final f in live.listSync().whereType<File>())
        if (f.path.endsWith('_live_test.dart') && f.readAsStringSync().contains('liveLogFile(')) f.uri.pathSegments.last,
    ]..sort();
    expect(asking, [
      'abstraction_live_test.dart',
      'app_live_test.dart',
      'day_of_runs_live_test.dart',
      'devices_live_test.dart',
      'network_live_test.dart',
      'scripts_live_test.dart',
      'slots_live_test.dart',
    ]);
  });

  test('control: a live test that names its own file is found', () {
    File('${temp.path}/x_live_test.dart').writeAsStringSync("final f = File('$_folder/\${stamp}_live_x.log');\n");
    expect(ownLogPaths(temp), ['x_live_test.dart']);
  });
}
