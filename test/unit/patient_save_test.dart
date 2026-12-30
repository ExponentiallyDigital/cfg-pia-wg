// test/unit/patient_save_test.dart - our scripts save over the project's files patiently (ID-1331).
//
// While `git diff` reads a changed file, Windows refuses a save over it. tool/patient_save.dart, scripts/patient_save.py,
// scripts/patient-save.ps1 and scripts/patient-save.sh try again; test_patient_save.py holds a real file as git does. This one tests the Dart helper, and
// fails when a script saves a file any other way without being listed here with what it saves.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/patient_save.dart';
import '../posix_shell.dart';

/// The scripts that save something git doesn't track, which `git diff` never reads: how many saves, and of what.
const Map<String, (int, String)> _untracked = {
  'scripts/app-store-screenshots.py': (1, 'a cropped copy in a temporary folder'),
  'scripts/app_store_connect.py': (3, "GitHub's own output files, and a file asked for by name"),
  'scripts/approval_pack.py': (1, 'the pack, in a folder git ignores'),
  'scripts/arabic_text.py': (1, 'a page in a temporary folder'),
  'scripts/check_pictures.py': (1, 'a list in a temporary folder'),
  'scripts/look_at_diagrams.py': (1, 'a page in a temporary folder'),
  'scripts/play-screenshots.py': (1, 'the new picture beside the old one, before it is moved into place'),
  'scripts/play_pictures.py': (1, "GitHub's summary"),
  'scripts/play_promote.py': (1, "GitHub's summary"),
  'scripts/release_report.py': (2, 'the report and what it is made from, in folders named on the command line'),
  'scripts/test_shares.py': (1, 'the joined coverage, which git ignores'),
  'scripts/build.ps1': (1, "the build's log"),
  'scripts/pin-actions-latest.ps1': (1, 'the cache, which git ignores'),
  'scripts/webui-presence.ps1': (1, 'a log'),
  'tool/android_tools.dart': (2, 'its answer and GitHub\'s output file'),
  'tool/bot_pr.dart': (2, "a pull request's title and text"),
  'tool/check_pia_server_list.dart': (2, "a report and GitHub's output file"),
  'tool/flutter_pin.dart': (1, "GitHub's output file"),
  'tool/helper_pins.dart': (2, "its answer and GitHub's output file"),
  'tool/play_listing.dart': (2, 'what is sent to Google Play, in an output folder'),
  'tool/release_notes.dart': (3, 'the notes for one release run'),
  'test/release/dump_router_scripts_test.dart': (1, 'the scripts, in a folder asked for'),
  'test/release/email_pictures_test.dart': (1, 'pages under build/'),
  'test/release/readme_screenshots_test.dart': (1, 'the crops, under build/'),
};

final RegExp _python = RegExp(r'''(?<!opened)\bopen\([^)]*,\s*(?:mode=)?['"][wa]b?\+?['"]|\.open\(['"][wa]|\.write_text\(|\.write_bytes\(|\.save\(|shutil\.(?:copy\w*|move)\(|\bos\.replace\(''');
final RegExp _dart = RegExp(r'\.writeAs(?:String|Bytes)(?:Sync)?\(|\.openWrite\(');
final RegExp _powershell = RegExp(r'Set-Content|Out-File|Add-Content|::WriteAll');

/// The saves in [text], a script called [name], that no helper makes.
int bareSaves(String name, String text) {
  final (pattern, comment) = switch (name.split('.').last) {
    'py' => (_python, '#'),
    'ps1' => (_powershell, '#'),
    _ => (_dart, '//'),
  };
  return [
    for (final line in text.split('\n'))
      if (!line.trimLeft().startsWith(comment) && !line.contains(RegExp('patiently\\(|Save-Patiently|files\\.save\\('))) ...pattern.allMatches(line),
  ].length;
}

void main() {
  FileSystemException refusal(int number) => FileSystemException('Cannot open file', 'list.json', OSError('in use', number));

  group('the Dart helper', () {
    test('a save refused three times is made at the fourth, for each of Windows\' numbers', () {
      for (final number in kFileInUse) {
        var calls = 0;
        patiently(() {
          if (++calls < 4) throw refusal(number);
        });
        expect(calls, 4, reason: '$number');
      }
    });

    test('it gives up after its time with the refusal itself, and raises another fault at once', () {
      expect(() => patiently(() => throw refusal(1224), wait: const Duration(milliseconds: 200)), throwsA(isA<FileSystemException>()));
      var calls = 0;
      expect(() => patiently(() {
            calls++;
            throw refusal(2);
          }), throwsA(isA<FileSystemException>()));
      expect(calls, 1);
    });

    test('the text is in the file afterwards', () {
      final dir = Directory.systemTemp.createTempSync('patient_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/a.txt')..writeAsStringSync('old');
      savePatiently(file, 'new');
      expect(file.readAsStringSync(), 'new');
    });
  });

  test('the shell helper runs a command until it works, and gives its own answer when it never does', () {
    final dir = Directory.systemTemp.createTempSync('patient_sh_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/run.sh').writeAsStringSync('. "${scriptPath('${Directory.current.path}/scripts/patient-save.sh')}"\n'
        r'''
n=0
busy() { n=$((n + 1)); [ "$n" -ge 4 ]; }
patiently busy && echo "worked at $n"
sleep() { :; }
never() { echo 'in use' >&2; return 7; }
patiently never
echo "answer $?"
''');
    final r = runScript(['run.sh'], workingDirectory: dir.path);
    expect('${r.stdout}'.trim().split('\n'), ['worked at 4', 'answer 7']);
    expect('${r.stderr}'.trim(), 'in use', reason: 'said once, not a hundred times');
  }, skip: scriptToolsPresent(const ['sleep']) ? null : 'needs sh');

  test("no script saves over one of the project's files without it", () {
    final found = <String, int>{};
    for (final (folder, ends) in [('scripts', '.py'), ('scripts', '.ps1'), ('tool', '.dart'), ('test/release', '.dart')]) {
      for (final f in Directory(folder).listSync().whereType<File>().where((f) => f.path.endsWith(ends))) {
        final name = f.path.replaceAll(r'\', '/');
        if (bareSaves(name, f.readAsStringSync()) case final n when n > 0) found[name] = n;
      }
    }
    expect(found, {for (final e in _untracked.entries) e.key: e.value.$1},
        reason: "save one of the project's files with patient_save; list a file git doesn't track here, with what it is");
    // The two shell scripts that do, by the lines that do it.
    expect(File('scripts/pin-actions-latest.sh').readAsStringSync(), contains(r'patiently cp "$WORK/write.tmp" "$file"'));
    expect(File('scripts/build.sh').readAsStringSync(), contains(r'patiently cp "$PLIST_COPY" "$PLIST"'));
  });

  test('control: a bare save of each kind is found, and one through the helper is not', () {
    expect(bareSaves('a.py', "with open(path, 'w', encoding='utf-8') as f:\nimage.save(path)\npath.write_text('x')\n# open(p, 'w')"), 3);
    expect(bareSaves('a.py', "with patient_save.opened(path, 'w') as f:\npatient_save.patiently(lambda: image.save(path))\nopen(path)"), 0);
    expect(bareSaves('a.dart', "file.writeAsStringSync('x');\nsavePatiently(file, 'x');"), 1);
    expect(bareSaves('a.ps1', "Set-Content a b\nSave-Patiently { [IO.File]::WriteAllText(\$p, 'x') }"), 1);
  });
}
