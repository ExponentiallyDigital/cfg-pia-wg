// test/unit/release_drive_stages_test.dart - scripts/drive-release.sh one stage at a time (ID-1211).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import '../release_scripts_harness.dart';

void main() {
  releaseTests('drive-release.sh', () {
    // ID-1211: Andrew looks at the test builds before production, so each stage can be run alone and checks the one before.
    group('one stage at a time', () {
      const alpha = 'Promote build 2 - internal to alpha';
      const beta = 'Promote build 2 - alpha to beta';

      test('tag stops after the release run, and promotes and lists nothing', () async {
        await mergeRelease(pictures: true);
        final out = await drive('2 auto tag');
        expect(out, allOf(contains('STAGE DONE: tag'), contains('2 auto listings'), contains('exit=0')), reason: out);
        expect(await originTags(), contains('v0.8.2'));
        expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
      });

      test('no later stage makes the tag', () async {
        await mergeRelease();
        for (final stage in ['listings', 'alpha', 'beta', 'production']) {
          final out = await drive('2 auto $stage');
          expect(out, allOf(contains('STOP: there is no tag v0.8.2'), contains('exit=1')), reason: stage);
        }
        expect(await originTags(), isNot(contains('v0.8.2')));
        expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
      });

      test('listings publishes both and stops there', () async {
        await mergeRelease(pictures: true);
        await drive('2 auto tag');
        final out = await drive('2 auto listings');
        expect(out, contains('STAGE DONE: listings'), reason: out);
        expect(count('n_app_store_listing.yml'), 1);
        expect(count('n_play_listing.yml'), 1);
        expect(calls(), isNot(contains('workflow run promote.yml')));
      });

      test('alpha waits for changed listings to be published after the release run started', () async {
        await mergeRelease(pictures: true);
        await drive('2 auto tag');
        for (final at in ['null', '2026-12-20T09:59:59Z']) {
          setState('listed_at', '$at\n');
          expect(await drive('2 auto alpha'), contains('has not been published since the release run'), reason: at);
        }
        expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
        setState('listed_at', '2026-12-20T10:30:00Z\n');
        final out = await drive('2 auto alpha');
        expect(out, contains('STAGE DONE: alpha'), reason: out);
        expect(count('n_promote.yml'), 1);
        expect(calls(), contains('source_track=internal -f target_track=alpha'));
      });

      test('beta waits for alpha on both stores, and production for beta', () async {
        await mergeRelease();
        await drive('2 auto tag');
        const wrong = [
          '',
          'Promote build 1 - internal to alpha\nPromote build 1 - alpha to beta',
          '$alpha (dry run)\n$beta (dry run)',
          '$alpha (Google Play only)\n$beta (App Store only)',
        ];
        for (final titles in wrong) {
          setState('promoted', '$titles\n');
          expect(await drive('2 auto beta'), contains('no successful promotion from internal to alpha'), reason: titles);
          expect(await drive('2 auto production'), contains('no successful promotion from alpha to beta'), reason: titles);
        }
        expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
        expect(count('approvals'), 0);
      });

      test('beta and production each promote once, and only production is approved and read back', () async {
        await mergeRelease();
        await drive('2 auto tag');
        setState('promoted', '$alpha (App Store only)\n$alpha (Google Play only)\n');
        var out = await drive('2 auto beta');
        expect(out, contains('STAGE DONE: beta'), reason: out);
        expect(count('n_promote.yml'), 1);
        expect(count('approvals'), 0);
        setState('promoted', '$beta\n$alpha\n');
        out = await drive('2 auto production');
        expect(out, contains('RELEASE DONE: v0.8.2 (build 2)'), reason: out);
        expect(count('n_promote.yml'), 2);
        expect(count('approvals'), 1);
        expect(calls(), isNot(contains('source_track=internal')));
      });

      test('a stage it does not know is refused', () async {
        await mergeRelease();
        expect(await drive('2 auto everything'), contains('exit=2'));
        expect(calls(), isEmpty);
      });
    });
  });
}
