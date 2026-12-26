// Fixes from the second security review (ID-1181) that no other file covers.
import 'dart:io';

import 'package:cfg_pia_wg/issue_report.dart';
import 'package:cfg_pia_wg/pia_service.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/third_party_notices.dart' show NoticeRow, renderNotices;
import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

void main() {
  test('changes staged for one router don\'t outlive FORGET ROUTER IP', () async {
    final dir = Directory.systemTemp.createTempSync('forget_staged_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final c = SessionController(routerPrefs: RouterPrefs(directory: () async => dir), clipboardWriter: (_) async {});
    c.stagedAssignments['11:22:33:44:55:66'] = 1;
    c.stagedBlocks['11:22:33:44:55:66'] = true;
    await c.forgetRouterIp();
    expect(c.stagedAssignments, isEmpty);
    expect(c.stagedBlocks, isEmpty);
    c.dispose();
  });

  test('a registration reply that would add a line to the config is refused', () {
    for (final json in [
      {'server_key': 'AAAA\nPostUp = x', 'peer_ip': '10.0.0.2'},
      {'server_key': 'AAAA', 'peer_ip': '10.0.0.2\nDNS = 9.9.9.9'},
    ]) {
      expect(() => RegResponse.fromJson(json), throwsFormatException, reason: '$json');
    }
    expect(RegResponse.fromJson({'server_key': 'AAAA', 'peer_ip': '10.0.0.2/32'}).serverKey, 'AAAA');
  });

  test('a package\'s licence text can add no line, link or tag to the notices', () {
    final out = renderNotices(
      dart: const [NoticeRow('pkg', '1.0.0', 'MIT\n\n<script>[x](y)', null)],
      android: const [],
      dev: const [],
      sdkComponents: const [],
      flutterVersion: null,
    );
    final row = out.split('\n').firstWhere((l) => l.contains('pkg'));
    expect(row, contains('MIT'));
    expect(row, isNot(anyOf(contains('<script>'), contains('[x]'))));
  });

  // ID-1181: a device or secret named like a word of the mark that splits the redacted report emptied its logs.
  test('a device named report or cut leaves the report\'s parts whole', () {
    final parts = redactReport(
        details: 'Version 1', appLog: 'app line', routerLog: 'router line', names: (devices: {'report', 'cut', 'cfg'}, hosts: {}));
    expect(parts.appLog, 'app line');
    expect(parts.routerLog, 'router line');
  });

  final shell = findShell();
  test('a line break in a PIA value never reaches curl\'s configuration', () async {
    final source = File('lib/router_watchdog.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final start = source.indexOf('\ncfgesc() {') + 1;
    final function = source.substring(start, source.indexOf('\n}', start) + 2);
    final out = await runSh(shell!, ['-c', '$function\ncfgesc "\$(printf \'a"b\\\\c\\nsecond = x\')"']);
    expect('${out.stdout}'.trimRight(), r'a\"b\\csecond = x', reason: '${out.stderr}');
  }, skip: shell == null ? 'no POSIX shell on the PATH' : null);
}
