// test/unit/release_drive_restart_test.dart - scripts/drive-release.sh started again part way through a release (ID-1294).
//
// On 2026-12-28 the watch that ran it stopped at its 30 minutes, and started again it refused: it took its own tag's run for
// another release. Read in the script, it would also have promoted again whatever had passed. Each test here sets what GitHub
// already has and starts the script with the same command.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runSh;
import '../release_scripts_harness.dart';

const _alpha = 'Promote build 2 - internal to alpha';
const _beta = 'Promote build 2 - alpha to beta';
const _production = 'Promote build 2 - beta to ** PRODUCTION **';

/// The release merged and tagged, as it is when the script is started again.
Future<void> _tagged({bool pictures = false}) async {
  await mergeRelease(pictures: pictures);
  final res = await runSh(shell!, ['-c', 'cd "$r/work" && git fetch -q origin && git tag v0.8.2 origin/main && git push -q origin v0.8.2']);
  expect(res.exitCode, 0, reason: '${res.stdout}${res.stderr}');
}

/// What each look at the promotions finds, newest first in each.
void _promotions(List<List<String>> looks) => setState('promote_runs', '${looks.map((l) => l.join('~')).join('\n')}\n');

String _passed(int id, String title) => '$id|completed|success|$title';

void main() {
  releaseTests('drive-release.sh, started again', () {
    test("with its own release run going, it watches it and finishes the release", () async {
      await _tagged();
      setState('release_runs', '900 in_progress v0.8.2\n890 completed v0.8.1\n');
      setState('status_900', 'in_progress|\ncompleted|success\n');
      final out = await drive();
      expect(out, contains('RELEASE DONE'), reason: out);
      expect(count('n_promote.yml'), 3);
    });

    test('a trial build made after its release run does not hide that run', () async {
      await _tagged();
      setState('release_runs', '910 completed dev\n900 completed v0.8.2\n');
      expect(await drive('2 auto tag'), allOf(contains('(run 900)'), contains('STAGE DONE: tag')));
    });

    test("another tag's run, or a trial build, still going stops it", () async {
      await _tagged();
      for (final other in ['v0.8.3', 'dev']) {
        setState('release_runs', '910 queued $other\n900 completed v0.8.2\n');
        expect(await drive(), contains("STOP: release.yml has '1' run(s) queued or running that are not v0.8.2's"), reason: other);
      }
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
    });

    test('a promotion that has passed is not made again, and the next one is', () async {
      await _tagged();
      _promotions([
        [_passed(480, _alpha), _passed(470, 'Promote build 1 - alpha to beta'), _passed(471, '$_beta (dry run)')],
      ]);
      final out = await drive();
      expect(out, contains('build 2 was already promoted from internal to alpha (run 480)'), reason: out);
      expect(out, contains('RELEASE DONE'), reason: out);
      expect(calls(), isNot(contains('source_track=internal')));
      expect(calls(), contains('source_track=alpha -f target_track=beta'));
      expect(count('n_promote.yml'), 2);
    });

    test('with a promotion going, that one is watched and no second one is started', () async {
      await _tagged();
      _promotions([
        [_passed(481, _beta), '480|in_progress||$_alpha'],
        [_passed(481, _beta), _passed(480, _alpha)],
      ]);
      setState('status_480', 'in_progress|\ncompleted|success\n');
      final out = await drive();
      expect(out, contains('already being promoted from internal to alpha by run 480'), reason: out);
      expect(out, contains('RELEASE DONE'));
      expect(count('n_promote.yml'), 1, reason: 'production only');
      expect(count('approvals'), 1);
    });

    test('with production waiting for its approval, it is approved once and watched', () async {
      await _tagged();
      final before = [_passed(481, _beta), _passed(480, _alpha)];
      _promotions([
        for (var i = 0; i < 3; i++) ['482|waiting||$_production', ...before],
        [_passed(482, _production), ...before],
      ]);
      final out = await drive();
      expect(out, contains('RELEASE DONE'), reason: out);
      expect(count('n_promote.yml'), 0);
      expect(count('approvals'), 1);
      expect(calls(), contains('actions/runs/482/pending_deployments'));
    });

    test('a promotion that has no title of its own yet is waited for, and one that never gets it stops the script', () async {
      await _tagged();
      _promotions([
        ['480|queued||Promote release'],
        ['480|in_progress||$_alpha'],
        [_passed(480, _alpha)],
      ]);
      var out = await drive('2 auto alpha');
      expect(out, contains('STAGE DONE: alpha'), reason: out);
      _promotions([
        ['490|queued||Promote release'],
      ]);
      out = await drive('2 auto alpha');
      expect(out, contains("STOP: run 490 is titled 'Promote release'"), reason: out);
      expect(count('n_promote.yml'), 0);
    });

    test('a promotion that failed is started again', () async {
      await _tagged();
      _promotions([
        ['480|completed|failure|$_alpha'],
      ]);
      expect(await drive('2 auto alpha'), contains('STAGE DONE: alpha'));
      expect(count('n_promote.yml'), 1);
    });

    test('one promoted on one store only stops it, naming the other', () async {
      await _tagged();
      for (final (done, left) in [('Google Play', 'the App Store'), ('App Store', 'Google Play')]) {
        _promotions([
          [_passed(480, '$_alpha ($done only)')],
        ]);
        expect(await drive(), allOf(contains('STOP: '), contains('and $left is left')), reason: done);
      }
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
    });

    test('listings published since the release run are not published again, and one still going is watched', () async {
      await _tagged(pictures: true);
      setState('listed_app_store_listing.yml', '2026-12-20T10:30:00Z\n');
      setState('going_play_listing.yml', '410\n');
      final out = await drive('2 auto listings');
      expect(out, contains('the App Store listing was already published'), reason: out);
      expect(out, contains('the Google Play listing is already being published by run 410'), reason: out);
      expect(out, contains('STAGE DONE: listings'));
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
    });

    test('a listing run that publishes nothing is never taken for one that does (ID-1350)', () {
      final script = File('scripts/drive-release.sh').readAsStringSync();
      final leftOut = RegExp(r'displayTitle \| test\("([^"]+)"\) \| not').firstMatch(script)!.group(1)!.split('|');
      expect(script, contains('endswith("publish")'));
      final titles = {
        for (final f in ['play_listing', 'app_store_listing'])
          for (final line in File('.github/workflows/$f.yml').readAsLinesSync().where((l) => l.startsWith('run-name:')))
            for (final m in RegExp("(?:&&|\\|\\|) '([^']+)'").allMatches(line)) m.group(1)!
      };
      expect(titles, {'publish', ...leftOut});
    });

    test('after everything has passed it only reads both stores back, from one production run or from one for each', () async {
      await _tagged(pictures: true);
      setState('listed_at', '2026-12-20T10:30:00Z\n');
      final before = [_passed(481, _beta), _passed(480, _alpha)];
      _promotions([
        [_passed(482, _production), ...before],
      ]);
      expect(await drive(), contains('RELEASE DONE'));
      _promotions([
        [_passed(484, '$_production (App Store only)'), _passed(483, '$_production (Google Play only)'), ...before],
      ]);
      setState('log_483', 'Google Play: build 2 (0.8.2) promoted from beta to production.\n');
      setState('log_484', '  App Store: build 2 (0.8.2) sent to App Review.\n');
      final out = await drive();
      expect(out, contains('RELEASE DONE'), reason: out);
      expect(calls(), isNot(contains(RegExp('workflow run (?!release_report)'))));
      expect(count('approvals'), 0);
    });

    test('run twice from start to finish, the second run changes nothing', () async {
      await mergeRelease(pictures: true);
      expect(await drive(), contains('RELEASE DONE'));
      final changes = [for (final f in ['n_promote.yml', 'n_play_listing.yml', 'n_app_store_listing.yml', 'approvals']) count(f)];
      expect(changes, [3, 1, 1, 1]);
      expect(await drive(), contains('RELEASE DONE'));
      expect([for (final f in ['n_promote.yml', 'n_play_listing.yml', 'n_app_store_listing.yml', 'approvals']) count(f)], changes);
    });
  });
}
