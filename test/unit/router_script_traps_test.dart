// Every router test script that changes the router puts it back when the SSH session drops (ID-1181). BusyBox's shell
// runs no EXIT trap for a signal it doesn't trap, so a script that traps only EXIT, INT and TERM is left mid-test by a
// hangup, with tunnels stopped or guard rules removed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The scripts that change the router and put it back.
const _scripts = [
  'check-claims.sh',
  'probe-claims.sh',
  'pktrunner-order.sh',
  'runner-host-table.sh',
  'runner-tunnel-speed.sh',
  'check-reboot.sh',
  'verify-device-assignment.sh',
];

/// Whether [script] traps a hangup, and turns it into a restore.
bool restoresOnHangup(String script) =>
    RegExp(r'^\s*trap\b[^#\n]*\bEXIT\b', multiLine: true).hasMatch(script) &&
    RegExp(r'^\s*trap\b[^#\n]*\bHUP\b', multiLine: true).hasMatch(script);

void main() {
  test('every router test script that puts the router back does so on a hangup too', () {
    expect([for (final s in _scripts) if (!restoresOnHangup(File('scripts/$s').readAsStringSync())) s], isEmpty);
  });

  test('control: a script that traps only EXIT, INT and TERM is named', () {
    expect(restoresOnHangup('trap restore EXIT INT TERM\n'), isFalse);
    expect(restoresOnHangup("trap restore EXIT\ntrap 'exit 1' INT TERM HUP\n"), isTrue);
  });

  // The restore file is what the person runs by hand after a run that was killed.
  test('check-claims writes the PIA certificate and the key file into the hand restore', () {
    final script = File('scripts/check-claims.sh').readAsStringSync();
    final restore = script.substring(script.indexOf(r': > "$RESTORE"'), script.indexOf('# The tunnels up at the start'));
    expect(restore, contains('/tmp/check-claims-ca'));
    expect(restore, contains('/tmp/check-claims-ak.bak'));
  });
}
