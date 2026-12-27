// test/unit/ios_sim_tests_script_test.dart - scripts/ios-sim-tests.sh stops a stalled simulator and tries once more (ID-1204).
//
// From 18 to 26 December 2026 the iPhone test step stalled in 4 of 28 runs on GitHub, each time until its 20-minute limit.
// These run the script with stand-ins for `xcrun` and `xcodebuild`, whose lines are those of the kept logs of 2026-12-26.
// That GitHub's simulator stalls less is not shown here: only the ordinary pull request checks can show it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kScript = 'scripts/ios-sim-tests.sh';

const String kPass = r'''
echo "Test Suite 'All tests' started at 2026-12-26 10:24:46.724."
for t in One Two Three Four; do
  echo "Test Case '-[RunnerTests.RunnerTests test$t]' started."
  echo "Test Case '-[RunnerTests.RunnerTests test$t]' passed (0.041 seconds)."
done
echo "** TEST EXECUTE SUCCEEDED **"
''';
const String kStall = 'echo "iOSSimulator: unable to connect to com.apple.instruments.deviceservice.lockdown - timed out after 120 seconds"\nexec sleep 12\n';

bool _toolsPresent() {
  try {
    return Process.runSync('sh', ['-c', 'command -v tail && command -v ps']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  final skip = _toolsPresent() ? false : 'needs sh and ps';
  late Directory dir;

  File at(String name) => File('${dir.path}/$name');
  String calls() => at('calls').existsSync() ? at('calls').readAsStringSync() : '';

  /// Runs the script. [tests] is what each run of the tests does, in order, and [boots] each wait for the boot.
  Future<ProcessResult> run({required List<String> tests, List<String> boots = const ['echo "Finished"', 'echo "Finished"'], String build = 'true', String limits = ''}) {
    String each(List<String> bodies) => [for (final (i, b) in bodies.indexed) '${i + 1}) :\n$b\n;;'].join('\n');
    const count = r'''n=$(cat "$D/$k" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$D/$k"''';
    at('xcodebuild').writeAsStringSync('#!/bin/sh\necho "xcodebuild \$*" >> "\$D/calls"\n'
        'case "\$1" in\nbuild-for-testing) $build; exit ;;\nesac\nk=tests; $count\ncase "\$n" in\n${each(tests)}\nesac\n');
    at('xcrun').writeAsStringSync('#!/bin/sh\necho "xcrun \$*" >> "\$D/calls"\n'
        'case "\$*" in\n*bootstatus*) k=boots; $count\ncase "\$n" in\n${each(boots)}\nesac ;;\n*"log show"*) echo "a line of the simulator log" ;;\nesac\n');
    const wrap = r'D=$(cd "$1" && pwd); export D HOME="$D"; chmod +x "$D/xcrun" "$D/xcodebuild"; cd "$D" || exit 9; PATH="$D:$PATH"; export PATH; '
        r'BOOT_LIMIT=3 START_LIMIT=3 RUN_LIMIT=3 POLL=1; export BOOT_LIMIT START_LIMIT RUN_LIMIT POLL; eval "$3"; sh "$2" SIM-1';
    return Process.run('sh', ['-c', wrap, 'x', dir.path.replaceAll(r'\', '/'), File(kScript).absolute.path.replaceAll(r'\', '/'), limits],
        stdoutEncoding: utf8, stderrEncoding: utf8);
  }

  setUp(() => dir = Directory(Directory.systemTemp.createTempSync('ios_sim_').resolveSymbolicLinksSync()));
  tearDown(() async {
    // A stalled stand-in can outlive the script by a few seconds where there is no pkill, and Windows keeps its folder.
    for (var i = 0; i < 20; i++) {
      try {
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  });

  test('it builds, waits for the boot, then tests, in that order, and counts the tests', () async {
    final r = await run(tests: [kPass]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('Tests passed: 4'));
    expect(r.stdout, isNot(contains('STALL')));
    final order = [for (final c in ['build-for-testing', 'bootstatus SIM-1 -b', 'test-without-building']) calls().indexOf(c)];
    expect(order, everyElement(greaterThanOrEqualTo(0)), reason: calls());
    expect(order, orderedEquals([...order]..sort()));
    expect(Directory('${dir.path}/ios-sim-logs').existsSync(), isFalse, reason: 'logs are kept for a stall only');
  }, skip: skip);

  test('when no test starts, it stops, keeps the logs, boots again and passes on the second try', () async {
    final r = await run(tests: [kStall, kPass]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, allOf(contains('STALL: no test had started'), contains('passed on the second try'), contains('Tests passed: 4')));
    expect(at('ios-sim-logs/stall-1-simulator.log').readAsStringSync(), contains('a line of the simulator log'));
    expect(at('ios-sim-logs/stall-1-processes.txt').existsSync(), isTrue);
    expect('bootstatus'.allMatches(calls()).length, 2);
    expect(calls().indexOf('simctl shutdown SIM-1'), lessThan(calls().lastIndexOf('bootstatus')));
    expect('build-for-testing'.allMatches(calls()).length, 1, reason: 'the tests are not built again');
    expect(at('xcodebuild-test.log').readAsStringSync(), contains('unable to connect'), reason: 'the first try stays in the log');
  }, skip: skip);

  test('a second stall fails, and there is no third try', () async {
    final r = await run(tests: [kStall, kStall, kPass]);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('stalled twice'));
    expect('test-without-building'.allMatches(calls()).length, 2);
    expect(at('ios-sim-logs/stall-2-simulator.log').existsSync(), isTrue);
  }, skip: skip);

  test('a boot that never finishes is a stall too', () async {
    final r = await run(tests: [kPass], boots: ['exec sleep 12', 'echo "Finished"']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('STALL: the simulator had not finished booting'));
    expect('test-without-building'.allMatches(calls()).length, 1, reason: 'nothing is tested on a simulator that has not booted');
  }, skip: skip);

  test('tests that start and never end are a stall', () async {
    final r = await run(tests: ['echo "Test Case \'x\' started."\nexec sleep 12', kPass]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('STALL: the tests had not ended'));
  }, skip: skip);

  test('a test that fails is never tried again, nor is a build that fails', () async {
    var r = await run(tests: ['echo "Test Case \'x\' failed (0.1 seconds)."\nexit 65', kPass]);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, allOf(contains('FAILED: xcodebuild test'), isNot(contains('STALL'))));
    expect('test-without-building'.allMatches(calls()).length, 1);
    at('calls').deleteSync();
    r = await run(tests: [kPass], build: 'echo "error: no such module"; false');
    expect(r.exitCode, 1);
    expect(r.stdout, allOf(contains('did not build'), contains('no such module')));
    expect(calls(), isNot(contains('bootstatus')));
  }, skip: skip);

  test('a run that ends well with fewer than four tests fails', () async {
    final r = await run(tests: ['echo "** TEST EXECUTE SUCCEEDED **"']);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('expected 4 iPhone tests to pass'));
  }, skip: skip);

  test('the MacBook runs this script, and git ignores what it leaves', () {
    expect(File('scripts/ios-tests-mac.sh').readAsStringSync(), contains('sh scripts/ios-sim-tests.sh "\$udid"'));
    expect(File('.gitignore').readAsStringSync(), contains('ios-sim-logs/'));
  });

  // ID-1251: GitHub's simulator check read these back, and it was removed. ios_build_info_test.dart ties the names to the app.
  test('the MacBook run reads back every build detail the stamp writes, and checks the Flutter version', () {
    final mac = File('scripts/ios-tests-mac.sh').readAsStringSync();
    final written = RegExp(r'^stamp (Cfg\w+) ', multiLine: true).allMatches(File('ios/stamp_build_info.sh').readAsStringSync()).map((m) => m[1]!);
    expect(written, hasLength(6));
    final read = RegExp(r'^for key in (.*); do$', multiLine: true).firstMatch(mac)![1]!.split(' ');
    expect(read, containsAll(written));
    expect(mac, contains('flutter pub get --enforce-lockfile'));
    expect(mac, contains(r'[ "$have" = "$want" ] || fail'));
  });
}
