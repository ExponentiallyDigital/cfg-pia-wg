// Router reads and writes from the second security review (ID-1181): the widget's key read every profile's login, an
// empty read of the key list could remove the user's own keys, a failed firmware read counted as stock, the boot hooks
// were left world-writable, and a failed write of the profile list put a password in the logs.
import 'dart:io';

import 'package:cfg_pia_wg/router_command.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:cfg_pia_wg/widget_status_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

void main() {
  final shell = findShell();

  test('the widget\'s read blanks each profile\'s login, and keeps every field in its place', () async {
    final line = RegExp(r"echo '[^']+'; (nvram get vpnc_clientlist[^\n]*?); echo '[^']+'; nvram get vpnc_dev_policy_list")
        .firstMatch(kWidgetStatusCommand)!
        .group(1)!;
    final out = await runSh(shell!, [
      '-c',
      "nvram() { echo 'pia-nz>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg<Work>PPTP>1>someone>hunter2>1>3>>>0>0>'; }\n$line",
    ]);
    expect('${out.stdout}'.trim(), 'pia-nz>WireGuard>1>>>1>9>>>0>0>cfg-pia-wg<Work>PPTP>1>>>1>3>>>0>0>');
  }, skip: shell == null ? 'no POSIX shell on the PATH' : null);

  test('a failed write of the profile list shows no password', () {
    final shown = redactCommand("nvram set vpnc_clientlist='Work>PPTP>1>someone>hunter2>1>3>>>0>0>'");
    expect(shown, isNot(contains('hunter2')));
  });

  test('every boot hook the app writes is left to root alone', () {
    for (final path in ['lib/merlin_guard.dart', 'lib/router_ops.dart']) {
      expect(File(path).readAsStringSync(), isNot(contains('chmod +x')), reason: path);
    }
  });

  test('an address that would read as an option is not an email address', () {
    expect(isValidEmail('-oQ/tmp@example.com'), isFalse);
    expect(isValidEmail('someone@example.com'), isTrue);
  });
}
