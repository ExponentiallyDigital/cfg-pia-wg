// test/unit/release_drive_test.dart - scripts/drive-release.sh, a whole release (ID-982).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../release_scripts_harness.dart';

void main() {
  releaseTests('the email of its times (ID-1340)', () {
    test('is started once, for this build and tag, with what GitHub does not know', () async {
      await mergeRelease();
      expect(await drive(), allOf(contains('RELEASE DONE'), contains("the email of this release's times is on its way"), contains('exit=0')));
      final sent = calls().split('\n').where((l) => l.contains('workflow run release_report.yml')).toList();
      expect(sent, hasLength(1));
      expect(sent.single, allOf(contains('-f build=2 -f tag=v0.8.2 -f local={"starts": 1'), contains('"finished": "'), isNot(contains('stopped'))));
      expect(await drive(), contains('RELEASE DONE'), reason: 'started again after it had finished');
      expect(calls().split('release_report.yml'), hasLength(2), reason: 'and no second email');
    });

    test('says why a release stopped', () async {
      await mergeRelease();
      setState('status_900', 'completed|failure\n');
      setState('failedlog_900', 'Quality\tFlutter tests\tTest failed\n');
      expect(await drive(), allOf(contains('STOP: '), contains('exit=1')));
      expect(calls(), matches(RegExp(r'workflow run release_report\.yml .*"stopped": "the release run ended')));
    });

    test('that cannot be started changes nothing about the release', () async {
      await mergeRelease();
      setState('no_report', '1');
      expect(await drive(), allOf(contains('RELEASE DONE'), contains('note: the email of this release'), contains('exit=0')));
    });

    test('is not made for a call that never reached a release', () async {
      await mergeRelease();
      expect(await drive('3 no'), contains('STOP: '));
      expect(calls(), isNot(contains('release_report')));
    });
  });

  releaseTests('drive-release.sh', () {
    test('a step of the release run well past its recorded times is named once, and the release goes on (ID-1241)', () async {
      await mergeRelease();
      setState('status_900', 'in_progress|\nin_progress|\ncompleted|success\n');
      setState('steps_900', running(DateTime.now().toUtc().subtract(const Duration(hours: 3))));
      final out = await drive('2 no tag');
      expect('SLOW STEP in run 900, left running: '.allMatches(out), hasLength(1), reason: out);
      expect(out, contains('STAGE DONE: tag'));
      expect(count('cancels') + count('reruns'), 0);
    });

    test('a release with new pictures is tagged, watched, listed, promoted, approved once and read back, in that order', () async {
      await mergeRelease(pictures: true);
      final out = await drive();
      expect(out, contains('RELEASE DONE: v0.8.2 (build 2)'), reason: out);
      expect(out, contains('exit=0'));
      expect(await originTags(), contains('v0.8.2'));
      final order = [
        'run list --repo owner/repo --workflow release.yml',
        'workflow run app_store_listing.yml',
        'workflow run play_listing.yml',
        'build=2 -f source_track=internal -f target_track=alpha',
        'build=2 -f source_track=alpha -f target_track=beta',
        'build=2 -f source_track=beta -f target_track=** PRODUCTION **',
        'api -X POST repos/owner/repo/actions/runs/503/pending_deployments',
      ];
      final positions = [for (final c in order) at(c)];
      expect(positions, everyElement(greaterThanOrEqualTo(0)), reason: calls());
      expect(positions, orderedEquals([...positions]..sort()), reason: 'in this order: ${calls()}');
      expect(count('approvals'), 1);
      expect(out, contains('Google Play: build 2 (0.8.2) promoted from beta to production'));
      expect(out, contains('App Store: build 2 (0.8.2) sent to App Review'));
    });

    test('no call to gh sees GITHUB_TOKEN or GH_TOKEN', () async {
      await mergeRelease();
      await drive();
      for (final l in calls().trim().split('\n')) {
        expect(l, endsWith('[GITHUB_TOKEN=unset GH_TOKEN=unset]'), reason: l);
      }
    });

    test('with no new picture the listings are left alone, and "yes" forces them and "no" suppresses them', () async {
      await mergeRelease();
      var out = await drive();
      expect(out, contains('no store listing changed since v0.8.1'), reason: out);
      expect(calls(), isNot(contains('listing.yml')));
      File(state('calls')).deleteSync();
      File(state('n_promote.yml')).deleteSync();
      out = await drive('2 yes');
      expect(calls(), contains('workflow run app_store_listing.yml'));
      expect(calls(), contains('workflow run play_listing.yml'));
    });

    // ID-1064: the Spanish listing text changed with no new picture, and no release would have published it.
    test('changed listing text alone publishes both listings', () async {
      Directory('${root.path}/work/play-store/es').createSync(recursive: true);
      File('${root.path}/work/play-store/es/description.md').writeAsStringSync('texto\n');
      await mergeRelease();
      final out = await drive();
      expect(out, contains('the store listings changed since v0.8.1'), reason: out);
      expect(calls(), contains('workflow run app_store_listing.yml'));
      expect(calls(), contains('workflow run play_listing.yml'));
    });

    test('"no" keeps the listings back even when a picture changed', () async {
      await mergeRelease(pictures: true);
      await drive('2 no');
      expect(calls(), isNot(contains('listing.yml')));
      expect(calls(), contains('workflow run promote.yml'));
    });

    test('a release run that fails on a 429 is re-run once and the release goes on', () async {
      await mergeRelease();
      setState('status_900', 'in_progress|\ncompleted|failure\ncompleted|success\n');
      setState('failedlog_900', 'Build the Android release\tFAILED: HTTP 429 from Maven Central\n');
      final out = await drive();
      expect(count('reruns'), 1, reason: out);
      expect(out, contains('worth one re-run'));
      expect(out, contains('RELEASE DONE'));
    });

    test('a release run with a job no runner took is re-run and the release goes on (ID-1083)', () async {
      await mergeRelease();
      setState('status_900', 'completed|failure\ncompleted|failure\ncompleted|success\n');
      setState('annotations_900', 'X The job was not acquired by Runner of type hosted even after multiple attempts\n');
      setState('attempt_900', '1\n2\n');
      final out = await drive();
      expect(count('reruns'), 2, reason: out);
      expect(out, contains('RELEASE DONE'));
    });

    test('a release run whose re-run GitHub has already started is watched on (ID-1098)', () async {
      await mergeRelease();
      setState('status_900', 'completed|failure\ncompleted|success\n');
      setState('now_900', 'queued\n');
      final out = await drive();
      expect(count('reruns'), 0, reason: out);
      expect(out, contains('RELEASE DONE'), reason: out);
    });

    test('a release run that fails on anything else stops the script with the log, and nothing more is started', () async {
      await mergeRelease(pictures: true);
      setState('status_900', 'completed|failure\n');
      setState('failedlog_900', 'Android build\terror: the Dart compiler exited unexpectedly\n');
      final out = await drive();
      expect(out, contains('STOP: the release run ended \'failure\''), reason: out);
      expect(out, contains('the Dart compiler exited unexpectedly'), reason: 'the log tail is printed');
      expect(out, contains('exit=1'));
      expect(count('reruns'), 0);
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
      expect(calls(), isNot(contains('--cancel')));
      expect(calls(), isNot(contains('run cancel')), reason: 'a release run is never cancelled');
    });
  });
}
