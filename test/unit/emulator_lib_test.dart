// scripts/emulator-lib.sh reads the emulator's screen as text and waits for a label rather than a fixed time (ID-857).
//
// Three runs of BRK-12 failed on 2026-12-12 from how the screen was read. These run the script's reading functions on a
// recorded dump, and wait_for with adb replaced, so the parts that decided those runs are checked without a device.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kLib = 'scripts/emulator-lib.sh';

/// A dump as uiautomator writes it: Flutter's text in content-desc, REFRESH busy (no label) or ready.
String _dump({bool refreshReady = true}) => '<?xml version="1.0"?><hierarchy rotation="0">'
    '<node index="0" text="" content-desc="NETWORK" bounds="[100,200][300,260]" />'
    '<node index="1" text="" content-desc="${refreshReady ? 'REFRESH' : ''}" bounds="[40,1800][520,1900]" />'
    '<node index="2" text="State: up, not answering" content-desc="" bounds="[0,400][1080,440]" />'
    '</hierarchy>';

bool _shPresent() {
  try {
    return Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  final skip = _shPresent() ? null : 'sh is needed';
  late Directory dir;
  late String ui;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('emulator_lib_');
    ui = '${dir.path}/ui.xml'.replaceAll(r'\', '/');
    File(ui).writeAsStringSync(_dump());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Runs [body] in sh with the library sourced and UI set to the recorded dump: (exit code, stdout).
  (int, String) run(String body) {
    final lib = File(kLib).absolute.path.replaceAll(r'\', '/');
    final r = Process.runSync('sh', ['-c', '. "$lib"; UI="$ui"; $body']);
    return (r.exitCode, '${r.stdout}'.trim());
  }

  test('center_of gives the middle of the node labelled exactly so, from content-desc or text', () {
    expect(run('center_of NETWORK'), (0, '200 230'));
    expect(run("center_of 'State: up, not answering'"), (0, '540 420'));
  }, skip: skip);

  test('center_of fails for a label that is not on screen, or only part of one', () {
    expect(run('center_of HELP').$1, 1);
    expect(run('center_of NET').$1, 1);
  }, skip: skip);

  test('texts lists every label and drops the empty ones', () {
    final (code, out) = run('texts');
    expect(code, 0);
    expect(out.split('\n'), ['content-desc="NETWORK"', 'content-desc="REFRESH"', 'text="State: up, not answering"']);
  }, skip: skip);

  // ID-1004: a line the reader did not list was reported to Andrew as missing from the screen.
  test('texts says with its output that a line it does not list may still be on the screen', () {
    final lib = File(kLib).absolute.path.replaceAll(r'\', '/');
    final r = Process.runSync('sh', ['-c', '. "$lib"; UI="$ui"; texts']);
    expect('${r.stderr}', contains('not listed here may still be on the screen'));
    expect('${r.stdout}', isNot(contains('may still be')), reason: 'the list itself stays as it was');
  }, skip: skip);

  test('wait_for returns once the label shows, and fails when it never does', () {
    // dump is replaced: the first read has REFRESH busy, the next ready, as NETWORK's lookup does.
    final busy = '${dir.path}/busy.xml'.replaceAll(r'\', '/');
    File(busy).writeAsStringSync(_dump(refreshReady: false));
    final stub = 'n=0; dump() { n=\$((n+1)); if [ \$n -lt 2 ]; then cp "$busy" "\$UI"; else cp "$ui.ready" "\$UI"; fi; }; sleep() { :; }';
    File('$ui.ready').writeAsStringSync(_dump());
    expect(run('$stub; wait_for REFRESH 10 && echo n=\$n').$2, 'n=2');
    expect(run('dump() { cp "$busy" "\$UI"; }; sleep() { :; }; wait_for REFRESH 4').$1, 1);
  }, skip: skip);
}
