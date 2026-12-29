// ID-1032: scripts/ci-job-times.py records how long each CI job took, once, so decisions about job limits rest on data.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a job is recorded once with its minutes, a skipped one is left out, and the summary counts successes', () async {
    final dir = Directory.systemTemp.createTempSync('job_times_');
    addTearDown(() => dir.deleteSync(recursive: true));
    Map<String, Object> job(String name, String conclusion, String from, String to) =>
        {'name': name, 'conclusion': conclusion, 'startedAt': '2026-12-22T$from', 'completedAt': '2026-12-22T$to'};
    final source = File('${dir.path}/runs.json')
      ..writeAsStringSync(jsonEncode([
        {
          'databaseId': 7,
          'workflowName': 'Build',
          'event': 'push',
          'jobs': [job('ios', 'success', '01:00:00Z', '01:25:30Z'), job('notes', 'skipped', '01:00:00Z', '01:00:00Z')],
        }
      ]));
    final record = '${dir.path}/times.csv';

    final python = Platform.isWindows ? 'python' : 'python3';
    Future<String> run(List<String> more) async {
      final result = await Process.run(python, ['scripts/ci-job-times.py', '--out', record, '--steps', '${dir.path}/steps.csv', ...more]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}'.trim();
    }

    expect(await run(['--from', source.path]), '1 jobs added, 1 recorded');
    expect(await run(['--from', source.path]), '0 jobs added, 1 recorded', reason: 'a run already recorded is not added again');
    expect(File(record).readAsStringSync().replaceAll('\r\n', '\n'),
        'run_id,started_utc,workflow,event,job,conclusion,minutes\n7,2026-12-22T01:00:00Z,Build,push,ios,success,25.5\n');
    expect(await run(['--summary']), 'Build | ios | 1 runs | median 25.5 | longest 25.5');
  });

  // ID-1241: a step that took 2 to 83 seconds in ten runs ran for 17 minutes on 2026-12-27, and nothing said so.
  group('step times', () {
    late Directory dir;
    late String steps;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('step_times_');
      steps = '${dir.path}/steps.csv';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<String> run(List<String> args) async {
      final result = await Process.run(
          Platform.isWindows ? 'python' : 'python3', ['scripts/ci-job-times.py', '--out', '${dir.path}/times.csv', '--steps', steps, ...args]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}'.trim();
    }

    /// Run [id], started on day [id] of the month, whose one step took [seconds] and ended as [conclusion].
    Map<String, Object> finished(int id, int seconds, String conclusion) {
      final from = DateTime.utc(2026, 12, id, 1);
      final to = from.add(Duration(seconds: seconds)).toIso8601String();
      final step = {'name': 'Save', 'status': 'completed', 'conclusion': conclusion, 'startedAt': from.toIso8601String(), 'completedAt': to};
      return {
        'databaseId': id,
        'workflowName': 'Build',
        'event': 'push',
        'jobs': [
          {'name': 'ios', 'conclusion': conclusion, 'startedAt': from.toIso8601String(), 'completedAt': to, 'steps': [step]}
        ],
      };
    }

    test('each successful time of a step is kept once, the oldest run first, and only the last twenty', () async {
      final source = File('${dir.path}/runs.json')
        ..writeAsStringSync(jsonEncode([finished(3, 83, 'success'), finished(2, 900, 'failure'), finished(1, 57, 'success')]));
      await run(['--from', source.path]);
      await run(['--from', source.path]);
      expect(File(steps).readAsStringSync(), 'workflow,job,step,seconds\nBuild,ios,Save,57 83\n');
      source.writeAsStringSync(jsonEncode([for (var id = 4; id <= 25; id++) finished(id, id, 'success')]));
      await run(['--from', source.path]);
      expect(File(steps).readAsStringSync(), 'workflow,job,step,seconds\nBuild,ios,Save,${[for (var s = 6; s <= 25; s++) s].join(' ')}\n');
    });

    test('a running step is named only when it is well past its longest time, and its times are known', () async {
      File(steps).writeAsStringSync('workflow,job,step,seconds\nBuild,ios,Save,2 57 83\nBuild,ios,New,5 5\n');
      Future<String> slow(String step, String status, String from) {
        final file = File('${dir.path}/run.json')
          ..writeAsStringSync(jsonEncode({
            'workflowName': 'Build',
            'jobs': [
              {
                'name': 'ios',
                'steps': [
                  {'name': step, 'status': status, 'conclusion': '', 'startedAt': from}
                ]
              }
            ]
          }));
        return run(['--slow', file.path, '--now', '2026-12-27T01:22:13Z']);
      }

      expect(await slow('Save', 'in_progress', '2026-12-27T01:05:13Z'),
          "ios: 'Save' has run 17 minutes; it usually takes 0.9, and 1.4 at the longest of its last 3");
      expect(await slow('Save', 'in_progress', '2026-12-27T01:19:00Z'), isEmpty, reason: '193 seconds is inside 83 and two minutes more');
      expect(await slow('Save', 'pending', '0001-01-01T00:00:00Z'), isEmpty, reason: 'it has not started');
      expect(await slow('Save', 'in_progress', '0001-01-01T00:00:00Z'), isEmpty, reason: 'its start is not known yet');
      expect(await slow('New', 'in_progress', '2026-12-27T01:05:13Z'), isEmpty, reason: 'two times say nothing about what is usual');
    });

    test('the tracked record holds the steps of the pull request checks and of the release', () {
      final lines = File('scripts/ci-data/ci-step-times.csv').readAsLinesSync();
      expect(lines.first, 'workflow,job,step,seconds');
      expect(lines.where((l) => l.startsWith('Quality & security,iOS simulator build,Run the iOS tests on a simulator,')), hasLength(1));
      expect(lines.where((l) => l.startsWith('Build and release,')), isNotEmpty);
      expect(lines.where((l) => l.startsWith('Promote release,')), isNotEmpty);
    });
  });

  // ID-1248: a run shows only its last attempt, so the record had a job failing 4 times in 44 when it was 25 in 48.
  group('how each attempt ended', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('job_outcomes_'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// [outcomes] of one job, oldest first, on [machine] or, from attempt [movedAt], on xcode-27.
    Future<String> ask(String flag, List<String> outcomes, {int movedAt = 1000}) async {
      final file = File('${dir.path}/outcomes.csv')
        ..writeAsStringSync([
          'run_id,attempt,started_utc,workflow,job,machine,outcome\n',
          for (final (i, o) in outcomes.indexed) '$i,1,2026-12-01T${'$i'.padLeft(5, '0')},Checks,ios,${i < movedAt ? 'macos-latest' : 'xcode-27'},$o\n'
        ].join());
      final result = await Process.run(Platform.isWindows ? 'python' : 'python3', ['scripts/ci-job-times.py', flag, '--outcomes', file.path]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}'.replaceAll('\r', '').trim();
    }

    List<String> times(int n, String outcome) => List.filled(n, outcome);

    test('a job that begins to fail is named, with how, and the machine it moved to', () async {
      final got = await ask('--trend', [...times(29, 'passed'), 'failed', ...times(5, 'passed'), ...times(4, 'no machine'), 'ran out of time'], movedAt: 30);
      expect(got, 'ios (Checks): 5 of its last 10 attempts did not pass (4 no machine, 1 ran out of time), against 1 of the 30 before; '
          'its machine changed from macos-latest to xcode-27');
    });

    test('three failures, a job that always failed as often, and too short a record are left alone', () async {
      expect(await ask('--trend', [...times(37, 'passed'), ...times(3, 'failed')]), isEmpty);
      expect(await ask('--trend', [for (var i = 0; i < 40; i++) i.isEven ? 'passed' : 'failed']), isEmpty);
      expect(await ask('--trend', [...times(9, 'passed'), ...times(10, 'failed')]), isEmpty);
    });

    test('each kind of machine is counted by itself', () async {
      expect(await ask('--machines', ['passed', 'passed', 'no machine', 'passed'], movedAt: 2),
          'Checks | ios | macos-latest | 2 of 2 passed\nChecks | ios | xcode-27 | 1 of 2 passed | 1 no machine');
    });

    test("GitHub's own messages decide how an attempt ended, and a stopped or refused one says nothing", () async {
      final code = File('${dir.path}/ask.py')
        ..writeAsStringSync('import importlib.util, os, sys\n'
            'sys.path.insert(0, os.path.dirname(sys.argv[1]))\n'
            's = importlib.util.spec_from_file_location("t", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)\n'
            'for c, said in [("success", ""), ("skipped", ""), ("cancelled", "The job was not acquired by Runner of type hosted even after multiple attempts"),\n'
            '    ("cancelled", "The job has exceeded the maximum execution time of 45m0s"), ("cancelled", "The run was canceled by @someone."),\n'
            '    ("failure", "Branch \\"try/x\\" is not allowed to deploy to store-upload"), ("failure", "Process completed with exit code 1.")]:\n'
            '    print(m.ended({"conclusion": c}, [said]))\n'
            'jobs = [{"conclusion": "success", "run_attempt": n, "started_at": "x", "name": "Checks / ios", "labels": ["mac"]} for n in (1, 2)]\n'
            'print([r["job"] for r in m.outcome_rows({"databaseId": 7, "workflowName": "W"}, 2, jobs, lambda job: [])])\n');
      final result = await Process.run(Platform.isWindows ? 'python' : 'python3', [code.path, File('scripts/ci-job-times.py').absolute.path]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect('${result.stdout}'.replaceAll('\r', '').trim().split('\n'),
          ['passed', 'None', 'no machine', 'ran out of time', 'None', 'None', 'failed', "['ios']"]);
    });

    test('the tracked record holds the two machines that were compared', () async {
      final result = await Process.run(Platform.isWindows ? 'python' : 'python3', ['scripts/ci-job-times.py', '--machines']);
      expect('${result.stdout}', allOf(contains('iOS simulator build | macos-latest | '), contains('iOS simulator build | xcode-27 | ')));
    });
  });
}
