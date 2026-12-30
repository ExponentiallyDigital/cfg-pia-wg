// test/unit/release_drive_stops_test.dart - what stops scripts/drive-release.sh, and what it tries again (ID-982).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../release_scripts_harness.dart';

void main() {
  releaseTests('drive-release.sh', () {
    test('a second failure after the one re-run stops it', () async {
      await mergeRelease();
      setState('status_900', 'completed|failure\ncompleted|failure\n');
      setState('failedlog_900', 'HTTP 429\n');
      final out = await drive();
      expect(count('reruns'), 1, reason: out);
      expect(out, contains('after its one re-run'));
      expect(out, contains('exit=1'));
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
    });

    test('a job whose machine lost its connection is re-run once, and the release goes on (ID-1354)', () async {
      await mergeRelease();
      setState('status_900', 'completed|failure\ncompleted|success\n');
      setState('failedlog_900', kLostConnection);
      final out = await drive();
      expect(count('reruns'), 1, reason: out);
      expect(out, contains('RELEASE DONE'));
    });

    test('a fault of ours is not re-run for a lost connection in the clean-up after it, or in another job (ID-1354)', () async {
      await mergeRelease();
      for (final log in [kOurFault, '${kLostConnection}Quality\tFlutter tests\tTest failed: expected 1, got 2\n']) {
        setState('status_900', 'completed|failure\n');
        setState('failedlog_900', log);
        final out = await drive();
        expect(count('reruns'), 0, reason: out);
        expect(out, allOf(contains(log == kOurFault ? 'The signature is not ours' : 'expected 1, got 2'), contains('exit=1')));
        expect(out, isNot(contains('NameResolutionError')), reason: 'the clean-up is not the reason');
      }
    });

    test('a promotion that has not got its title yet is waited for, and the release goes on (ID-1001)', () async {
      await mergeRelease();
      setState('untitled_looks', '3\n');
      final out = await drive();
      expect(out, contains('RELEASE DONE'), reason: out);
      expect(count('approvals'), 1);
    });

    test('a promotion that never gets its title is left alone and never approved (ID-1001)', () async {
      await mergeRelease();
      setState('untitled_looks', '1000\n');
      final out = await drive();
      expect(out, contains("STOP: run 501 is titled 'Promote release'"), reason: out);
      expect(count('approvals'), 0);
      expect(out, contains('exit=1'));
    });

    test('a promotion titled for another build is left alone and never approved', () async {
      await mergeRelease();
      setState('title_force_503', 'Promote build 619 - beta to ** PRODUCTION **\n');
      final out = await drive();
      expect(out, contains("STOP: run 503 is titled 'Promote build 619 - beta to ** PRODUCTION **'"), reason: out);
      expect(count('approvals'), 0);
      expect(out, contains('exit=1'));
    });

    test('an approval the login is refused stops it with the refusal, and the run is not read as done', () async {
      await mergeRelease();
      setState('approve_fail', '1');
      final out = await drive();
      expect(out, contains('STOP: the approval of run 503 was refused'), reason: out);
      expect(out, contains('Resource not accessible by personal access token'));
      expect(out, isNot(contains('RELEASE DONE')));
    });

    test('a production run that passes but whose log has no Apple or Google line is not confirmed', () async {
      await mergeRelease();
      setState('log', 'Promote on Google Play\tGoogle Play: build 2 (0.8.2) promoted from beta to production.\n');
      var out = await drive();
      expect(out, contains("has no 'build 2 sent to App Review' line"), reason: out);
      expect(out, isNot(contains('RELEASE DONE')));
      File(state('calls')).deleteSync();
      File(state('n_promote.yml')).deleteSync();
      setState('log', 'Promote on the App Store\tApp Store: build 2 (0.8.2) sent to App Review.\n');
      out = await drive();
      expect(out, contains("has no 'build 2 promoted from beta to production' line from Google Play"), reason: out);
    });

    test('a build number that is not the one on main stops it before anything is tagged', () async {
      await mergeRelease();
      final out = await drive('9');
      expect(out, contains("STOP: build 9 was given, and pubspec.yaml on origin/main says '0.8.2+2'"), reason: out);
      expect(await originTags(), isNot(contains('v0.8.2')));
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
    });

    test('a release run that is still queued or running stops it before the tag', () async {
      await mergeRelease();
      setState('release_busy', '1\n');
      final out = await drive();
      expect(out, contains("STOP: release.yml has '1' run(s) queued or running"), reason: out);
      expect(await originTags(), isNot(contains('v0.8.2')));
    });

    test('a tag already on origin is not made again, and the release run is still watched', () async {
      await mergeRelease();
      await runSh(shell!, ['-c', 'cd "$r/work" && git fetch -q origin && git tag v0.8.2 origin/main && git push -q origin v0.8.2']);
      final out = await drive();
      expect(out, contains('tag v0.8.2 is already on origin'), reason: out);
      expect(out, contains('RELEASE DONE'));
    });

    test('every read of GitHub that fails once is tried again, and nothing that changes something is repeated (ID-1143)', () async {
      await mergeRelease(pictures: true);
      setState('flaky', '1');
      final checked = await run(preflight, '110 origin/main');
      expect(checked, contains('can read pending deployments'), reason: checked);
      expect(checked, isNot(contains('could not read the release.yml runs')), reason: checked);
      for (final f in Directory(state('')).listSync().where((f) => f.path.contains('seen_'))) {
        f.deleteSync();
      }
      final out = await drive();
      expect(out, contains('RELEASE DONE'), reason: out);
      expect(out, contains('exit=0'));
      expect(count('n_promote.yml'), 3);
      expect(count('n_app_store_listing.yml'), 1);
      expect(count('n_play_listing.yml'), 1);
      expect(count('approvals'), 1);
    });

    test('a run that goes on past the stall limit stops it without cancelling anything', () async {
      await mergeRelease();
      setState('status_900', 'in_progress|\n');
      final res = await run(driver, '2', extraEnv: 'WATCH_INTERVAL=1; STALL_MINUTES=0; export WATCH_INTERVAL STALL_MINUTES');
      expect(res, contains('has run for more than 0 minutes. Nothing was cancelled'), reason: res);
      expect(calls(), isNot(contains('run cancel')));
    });
  });
}
