// The pinned list read back empty (ID-1172): the guard removes every block for an empty list, which is right once the
// last pin has gone and wrong when the read failed. With blocks still in place it reads again first.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'guard_harness.dart';

void main() {
  final g = GuardRouter();
  final skip = g.shell == null ? 'no POSIX shell on the PATH' : null;
  const held = ['90: from 192.0.2.50 lookup 201', '91: from 192.0.2.50 blackhole'];

  setUp(g.setUp);
  tearDown(g.tearDown);

  test('a list that reads empty once or twice leaves the blocks in place', () async {
    g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
    await g.run();
    File('${g.state.path}/empty_reads_vpnc_dev_policy_list').writeAsStringSync('2\n');
    final r = await g.run();
    expect('${r.stdout}', contains('guarded 1 of 1'));
    expect(g.rules(), unorderedEquals(held));
  }, skip: skip);

  test('a list that stays empty takes them away, as unpinning the last device must', () async {
    g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
    await g.run();
    g.set('vpnc_dev_policy_list', '');
    final r = await g.run();
    expect('${r.stdout}', contains('guarded 0 of 0'));
    expect(g.rules(), isEmpty);
  }, skip: skip);
}
