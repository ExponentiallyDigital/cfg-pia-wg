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
      final result = await Process.run(python, ['scripts/ci-job-times.py', '--out', record, ...more]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}'.trim();
    }

    expect(await run(['--from', source.path]), '1 jobs added, 1 recorded');
    expect(await run(['--from', source.path]), '0 jobs added, 1 recorded', reason: 'a run already recorded is not added again');
    expect(File(record).readAsStringSync().replaceAll('\r\n', '\n'),
        'run_id,started_utc,workflow,event,job,conclusion,minutes\n7,2026-12-22T01:00:00Z,Build,push,ios,success,25.5\n');
    expect(await run(['--summary']), 'Build | ios | 1 runs | median 25.5 | longest 25.5');
  });
}
