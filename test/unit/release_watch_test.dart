// test/unit/release_watch_test.dart - scripts/watch-pr.sh, a pull request's checks (ID-982).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../release_scripts_harness.dart';

void main() {
  releaseTests('the pull request watcher', () {
    // ID-1241: named once, and nothing is cancelled for it.
    test('the watcher names a step running well past its recorded times, once, and leave it running', () async {
      final now = DateTime.now().toUtc();
      setState('status_700', 'in_progress|\nin_progress|\nin_progress|\ncompleted|success\n');
      setState('steps_700', running(now.subtract(const Duration(hours: 3))));
      final pr = await run(watchPr, '110');
      expect('SLOW STEP in run 700, left running: iOS simulator build: '.allMatches(pr), hasLength(1), reason: pr);
      expect(pr, contains('every check passed'));

      File(state('status_700.n')).deleteSync();
      setState('steps_700', running(now.subtract(const Duration(minutes: 1))));
      final normal = await run(watchPr, '110');
      expect(normal, isNot(contains('SLOW STEP')), reason: normal);
      expect(normal, contains('every check passed'));

      expect(count('cancels') + count('reruns'), 0);
    });

    group('watch-pr.sh', () {
      Future<String> watch() => run(watchPr, '110');

      test('checks that pass, with every other check of the pull request passing, end it at once with exit 0', () async {
        setState('status_700', 'in_progress|\ncompleted|success\n');
        final out = await watch();
        expect(out, contains('pull request 110: every check passed'), reason: out);
        expect(out, contains('exit=0'));
        expect(count('cancels'), 0);
        expect(count('reruns'), 0);
      });

      test('a read of GitHub that fails is tried again, and the watch stops only when five in a row fail', () async {
        setState('status_700', 'completed|success\n');
        setState('status_down', '4');
        var out = await watch();
        expect(out, contains('pull request 110: every check passed'), reason: out);
        File(state('status_down_done')).deleteSync();
        setState('status_down', '5');
        out = await watch();
        expect(out, contains('STOP: cannot read run 700'), reason: out);
      });

      test('a step that has failed in a job still running cancels the run and re-runs its failed jobs once, then the checks pass', () async {
        setState('status_700', 'in_progress|\nin_progress|\ncompleted|cancelled\nin_progress|\ncompleted|success\n');
        setState('stuck_700', '=\niOS simulator build\n=\n=\n');
        final out = await watch();
        expect(out, contains('a step has failed in a job still running: iOS simulator build'), reason: out);
        expect(out, contains('cancelling run 700 and re-running its failed jobs once'));
        expect(count('cancels'), 1);
        expect(count('reruns'), 1);
        expect(out, contains('every check passed'));
        expect(out, contains('exit=0'));
        expect(calls().indexOf('run cancel'), lessThan(calls().indexOf('run rerun')), reason: 'cancelled first, then re-run');
      });

      test('the same failure after the one re-run stops it, and nothing is cancelled a second time', () async {
        setState('status_700', 'in_progress|\ncompleted|cancelled\nin_progress|\nin_progress|\n');
        setState('stuck_700', 'iOS simulator build\n=\niOS simulator build\n');
        final out = await watch();
        expect(out, contains('STOP: a step failed again in iOS simulator build after the one re-run'), reason: out);
        expect(count('cancels'), 1);
        expect(count('reruns'), 1);
        expect(out, contains('exit=1'));
      });

      // ID-1345: the iPhone app is built beside the checks, for a release's own pull request.
      test("a release's pull request has its iPhone app built early, once, and no other pull request does", () async {
        setState('status_700', 'completed|success\n');
        int asked() => 'workflow run release.yml'.allMatches(calls()).length;
        for (final other in ['dev>main Temporary: a look (not to be merged)', 'weekly/flutter>dev v0.8.2 build 2 - a title', '']) {
          setState('pr_about', '$other\n');
          expect(await watch(), contains('every check passed'));
          expect(asked(), 0, reason: other);
        }
        setState('pr_about', 'dev>main v0.8.2 build 2 - a title\n');
        expect(await watch(), allOf(contains('the iPhone app of v0.8.2 is being built early'), contains('every check passed')));
        expect(calls(), contains('workflow run release.yml --repo owner/repo --ref dev -f iphone_only=true -f dry_run=true -f tag_name=v0.8.2'));
        expect(asked(), 1);
        setState('early', '901\n');
        expect(await watch(), contains('the early iPhone build of v0.8.2 is run 901'));
        expect(asked(), 1, reason: 'the watch was started again, and the build was not');
      });

      test('a run whose machine lost its connection is re-run once, and a fault of ours before it is not (ID-1354)', () async {
        setState('status_700', 'completed|failure\ncompleted|success\n');
        setState('failedlog_700', kLostConnection);
        var out = await watch();
        expect(count('reruns'), 1, reason: out);
        expect(out, contains('every check passed'));
        for (final f in ['reruns', 'status_700.n']) {
          File(state(f)).deleteSync();
        }
        setState('status_700', 'completed|failure\n');
        setState('failedlog_700', kOurFault);
        out = await watch();
        expect(count('reruns'), 0, reason: out);
        expect(out, contains('The signature is not ours'));
      });

      test('a run that ends in failure on a 429 is re-run once, and one that ends on anything else stops with the log', () async {
        setState('status_700', 'completed|failure\ncompleted|success\n');
        setState('failedlog_700', 'Build debug APK\tHTTP 429 from Maven Central\n');
        var out = await watch();
        expect(count('reruns'), 1, reason: out);
        expect(out, contains('every check passed'));
        File(state('calls')).deleteSync();
        File(state('reruns')).deleteSync();
        File(state('status_700.n')).deleteSync();
        setState('status_700', 'completed|failure\n');
        setState('failedlog_700', 'Quality\tTest failed: expected 1, got 2\n');
        out = await watch();
        expect(out, contains('Test failed: expected 1, got 2'), reason: out);
        expect(out, contains("STOP: run 700 ended 'failure'"));
        expect(count('reruns'), 0);
        expect(out, contains('exit=1'));
      });

      // ID-1083: the job never started, so only the annotation says why.
      const noRunner = 'X The job was not acquired by Runner of type hosted even after multiple attempts\n';

      test('a job no runner took is re-run up to four times, and the checks then pass', () async {
        setState('status_700', 'completed|failure\ncompleted|failure\ncompleted|failure\ncompleted|failure\ncompleted|success\n');
        setState('annotations_700', noRunner);
        setState('attempt_700', '1\n2\n3\n4\n');
        final out = await watch();
        expect(count('reruns'), 4, reason: out);
        expect(out, contains('every check passed'));
      });

      test('on its fifth attempt it stops', () async {
        setState('status_700', 'completed|failure\n');
        setState('annotations_700', noRunner);
        setState('attempt_700', '5\n');
        final out = await watch();
        expect(count('reruns'), 0, reason: out);
        expect(out, contains("STOP: run 700 ended 'failure'"));
      });

      // ID-1098, as GitHub answered on 2026-12-24: the run read as failed, its own re-run had started by the next look, and that
      // look had no log and no annotation.
      test('a re-run GitHub has already started is watched on, not stopped on', () async {
        for (final now in ['queued\n', 'completed\nqueued\n']) {
          for (final f in ['status_700', 'status_700.n', 'now_700', 'now_700.n']) {
            if (File(state(f)).existsSync()) File(state(f)).deleteSync();
          }
          setState('status_700', 'completed|failure\ncompleted|success\n');
          setState('now_700', now);
          final out = await watch();
          expect(out, contains('a re-run has already started'), reason: out);
          expect(out, contains('every check passed'), reason: out);
          expect(count('reruns'), 0, reason: 'no second re-run is asked for');
        }
      });

      test('a run that passed while another check of the pull request has not does not end it as passed', () async {
        setState('status_700', 'completed|success\n');
        setState('pr_checks_bad', '1\n');
        final res = await run(watchPr, '110', extraEnv: 'WATCH_INTERVAL=1; STALL_MINUTES=0; export WATCH_INTERVAL STALL_MINUTES');
        expect(res, isNot(contains('every check passed')), reason: res);
        expect(res, contains('STOP: the checks of pull request 110 have run for more than 0 minutes'));
      });

      test('no call to gh sees GITHUB_TOKEN or GH_TOKEN', () async {
        setState('status_700', 'completed|success\n');
        await watch();
        for (final l in calls().trim().split('\n')) {
          expect(l, endsWith('[GITHUB_TOKEN=unset GH_TOKEN=unset]'), reason: l);
        }
      });
    });
  });
}
