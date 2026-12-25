// test/unit/emulator_app_script_test.dart - an emulator build carries the store key, or there is none (ID-1127).
//
// Runs scripts/emulator-app.sh in a throwaway repository with a stand-in flutter and adb, each writing down how it was
// called. Without the key file nothing is built or installed; with it the build gets the key and it is never printed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

bool _toolsPresent() {
  try {
    return Process.runSync('git', ['--version']).exitCode == 0 && Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

const String kKey = 'goog_InventedKeyForTheTest';

void main() {
  final skip = _toolsPresent() ? false : 'needs git and sh';

  ({ProcessResult run, String calls}) build({String? key}) {
    final repo = Directory.systemTemp.createTempSync('emulator_app_');
    addTearDown(() => repo.deleteSync(recursive: true));
    Process.runSync('git', ['init', '-q'], workingDirectory: repo.path);
    if (key != null) File('${repo.path}/secrets/revenuecat_android_key')..createSync(recursive: true)..writeAsStringSync(key);
    final bin = Directory('${repo.path}/bin')..createSync();
    for (final tool in ['flutter', 'adb']) {
      File('${bin.path}/$tool').writeAsStringSync('#!/bin/sh\necho "$tool \$*" >> calls\n');
    }
    final script = File('scripts/emulator-app.sh').absolute.path.replaceAll(r'\', '/');
    const run = r'chmod +x bin/*; PATH="$PWD/bin:$PATH" sh "$1"';
    final r = Process.runSync('sh', ['-c', run, 'x', script], workingDirectory: repo.path);
    final calls = File('${repo.path}/calls');
    return (run: r, calls: calls.existsSync() ? calls.readAsStringSync() : '');
  }

  test('with no key file, or an empty one, nothing is built or installed, and it says so', () {
    for (final key in [null, ' \n']) {
      final r = build(key: key);
      expect(r.run.exitCode, 1, reason: '$key');
      expect('${r.run.stderr}', contains('nothing was built or installed'));
      expect(r.calls, isEmpty);
    }
  }, skip: skip);

  test('with the key the build carries it, the app is installed, and the key is not printed', () {
    final r = build(key: '$kKey\n');
    expect(r.run.exitCode, 0, reason: '${r.run.stderr}');
    expect(r.calls, contains('--dart-define=REVENUECAT_ANDROID_KEY=$kKey'));
    expect(r.calls, contains('install -r'));
    expect('${r.run.stdout}${r.run.stderr}', isNot(contains(kKey)));
  }, skip: skip);
}
