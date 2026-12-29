// test/unit/guard_lock_test.dart - one run of guard.sh at a time, however long the first takes (ID-929), and what a run says
// about a device it couldn't hold (ID-931). The real script, against the stand-ins in guard_harness.dart.
//
// The lock used to be broken after 10 seconds, on the reasoning that a run never takes that long. One that changes the
// Network Services Filter waits for the firewall, so two runs could overlap and add the same rule twice.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import 'guard_harness.dart';

void main() {
  final g = GuardRouter();
  final skip = g.shell == null ? 'no POSIX shell on the PATH' : null;

  setUp(() {
    g.setUp();
    g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9>');
  });
  tearDown(g.tearDown);

  Directory lock() => Directory('${g.state.path}/lock');

  /// Another run of the guard, [seconds] long: it takes the lock as the script does, and says when it let go. Returned once
  /// it has the lock.
  Future<Future<ProcessResult>> holder(int seconds) async {
    final f = File('${g.dir.path}/held-guard.sh')
      ..writeAsStringSync('mkdir "\$STATE/lock"\necho \$\$ > "\$STATE/lock/pid"\nsleep $seconds\n'
          'cp "\$STATE/rules" "\$STATE/rules_at_release" 2>/dev/null\necho released > "\$STATE/released"\nrm -rf "\$STATE/lock"\n');
    final done = runSh(g.shell!, [f.path], environment: {'STATE': g.state.path});
    while (!File('${lock().path}/pid').existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return done;
  }

  test('a run waits for a live one, however long it takes, and changes nothing meanwhile', () async {
    final other = await holder(13);
    final r = await g.run();
    expect(File('${g.state.path}/released').existsSync(), isTrue, reason: 'it did not go ahead before the other let go');
    await other;
    expect(File('${g.state.path}/rules_at_release').existsSync(), isFalse, reason: 'no rule was added while the other ran');
    expect(r.stdout, contains('guarded 1 of 1'));
    expect(lock().existsSync(), isFalse);
  }, skip: skip);

  // ID-1181: a run stuck in a command that never returns held the lock until a restart, so no later run put rules back.
  test('a run that has held the lock for longer than any run takes is ended, and the lock taken', () async {
    final other = await holder(60);
    File('${lock().path}/since').writeAsStringSync('0\n');
    final t = Stopwatch()..start();
    expect((await g.run()).stdout, contains('guarded 1 of 1'));
    expect(t.elapsed.inSeconds, lessThan(30), reason: 'not the minute a live run is waited for');
    await other;
    expect(File('${g.state.path}/released').existsSync(), isFalse, reason: 'the stuck run was ended, not waited out');
  }, skip: skip);

  test("a dead run's lock is taken at once", () async {
    lock().createSync();
    File('${lock().path}/pid').writeAsStringSync('999999\n');
    final t = Stopwatch()..start();
    expect((await g.run()).stdout, contains('guarded 1 of 1'));
    expect(t.elapsed.inSeconds, lessThan(8), reason: 'not the 10 seconds an old lock gets');
    expect(lock().existsSync(), isFalse);
  }, skip: skip);

  test('a number that is now some other program is a dead run too', () async {
    final f = File('${g.dir.path}/other.sh')..writeAsStringSync('echo \$\$ > "\$STATE/otherpid"\nsleep 15\n');
    final other = runSh(g.shell!, [f.path], environment: {'STATE': g.state.path});
    while (!File('${g.state.path}/otherpid').existsSync() || File('${g.state.path}/otherpid').readAsStringSync().trim().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    lock().createSync();
    File('${g.state.path}/otherpid').copySync('${lock().path}/pid');
    final t = Stopwatch()..start();
    expect((await g.run()).stdout, contains('guarded 1 of 1'));
    expect(t.elapsed.inSeconds, lessThan(8));
    await other;
  }, skip: skip);

  test("an older version's lock, with no number in it, is taken after 10 seconds", () async {
    lock().createSync();
    final t = Stopwatch()..start();
    expect((await g.run()).stdout, contains('guarded 1 of 1'));
    expect(t.elapsed.inSeconds, greaterThanOrEqualTo(10));
  }, skip: skip);

  test('a run that has waited too long on a live one asks for another and stops, changing nothing', () async {
    g.soonSeconds = 6;
    // The script is run by one that stays until the later run is done: the test's shell takes what it started with it.
    final real = g.script.copySync('${g.dir.path}/real-guard.sh');
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', real.path]);
    g.script.writeAsStringSync('sh "${shPath(real.path)}" > "\$STATE/answer"\ncp "\$STATE/rules" "\$STATE/rules_then" 2>/dev/null\n'
        '[ -d "\$STATE/lock" ] && echo yes > "\$STATE/lock_then"\nsleep 11\n');
    final other = await holder(5);
    final r = await g.run(const [], {'GUARD_LOCK_WAIT': '2'});
    expect(File('${g.state.path}/answer').readAsStringSync().trim(), 'busy', reason: '${r.stderr}');
    expect(File('${g.state.path}/rules_then').existsSync(), isFalse, reason: 'it added no rule');
    expect(File('${g.state.path}/lock_then').existsSync(), isTrue, reason: "the live run's lock is left alone");
    await other;
    expect(g.last(), contains('soon: guarded 1 of 1'), reason: 'the one it asked for ran once things were quiet');
  }, skip: skip);

  group('a device it could not hold is named (ID-931)', () {
    test('as DEVICES names it, and the run still says what it holds', () async {
      g.set('vpnc_dev_policy_list', '1>192.0.2.50>>9><1>192.0.2.51>>7>');
      g.set('dhcp_staticlist', '<AA:BB:CC:DD:EE:FF>192.0.2.50>>');
      g.set('custom_clientlist', '<Study PC>AA:BB:CC:DD:EE:FF>0>0>>');
      File('${g.state.path}/fail_add_90').writeAsStringSync('');
      final r = await g.run();
      expect(r.exitCode, 1);
      final held = GuardResult.parse('${r.stdout}');
      expect((held.held, held.total, held.complete), (1, 2, false));
      expect(held.unheld, ['Study PC 192.0.2.50']);
    }, skip: skip);

    test('and none is when every one is held', () async {
      expect(GuardResult.parse('${(await g.run()).stdout}').unheld, isEmpty);
    }, skip: skip);
  });

  group('GuardResult', () {
    test('is complete only for a count that is known and whole, or with nothing pinned', () {
      expect(GuardResult.parse('guarded 2 of 2').complete, isTrue);
      expect(GuardResult.parse('guarded 0 of 0').complete, isTrue);
      expect(GuardResult.parse('guarded 1').complete, isTrue, reason: 'an older script');
      expect(GuardResult.parse('guarded 1 of 2').complete, isFalse);
      expect(GuardResult.parse('busy').complete, isFalse);
      expect(const GuardResult.notRun(0).complete, isTrue);
      expect(const GuardResult.notRun(1).complete, isFalse);
      expect(const GuardResult.notRun(null).complete, isFalse);
    });

    test('says why not', () {
      expect(GuardResult.parse('guarded 1 of 2').shortfall, 'the guard holds 1 of 2 assigned devices');
      expect(const GuardResult.notRun(1).shortfall, "the guard couldn't be run or read, with 1 device assigned");
      expect(const GuardResult.notRun(null).shortfall, "the guard couldn't be run or read");
    });
  });
}
