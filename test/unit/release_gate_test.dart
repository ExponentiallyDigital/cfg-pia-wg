// What the redesigned pipeline must keep doing, read from the YAML (ID-630).
//
// A release builds and signs beside the quality and security checks instead of after them, which is what
// makes it fast, and is only as safe as before while nothing is published until every check has passed.
// So these are the protections to hold in place: each release job waits for the checks before its first
// publishing step; a release run leaves out only the builds the signed builds replace; the iOS simulator
// build runs only when the iOS side changed; and the watcher re-runs a job that never got a runner once, and
// nothing else. Each check is also run against the workflow with the protection taken out, to show the test
// can tell. The real evidence is a run: see CHANGELOG's ID-630 for the throwaway-branch runs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The text of top-level job [name] in [yml], from its two-space header to the next job's.
String jobBlock(String yml, String name) {
  final start = yml.indexOf(RegExp('^  $name:\$', multiLine: true));
  if (start < 0) return '';
  final rest = yml.substring(start + 1);
  final next = RegExp(r'^  [a-z][a-z0-9-]*:$', multiLine: true).firstMatch(rest);
  return next == null ? rest : rest.substring(0, next.start);
}

/// Whether the job at [name] runs `scripts/wait-for-checks.sh` before every one of [publishing], each a
/// fragment of the step that publishes (an `uses:` line, a command). A missing step fails it, so a step that is
/// renamed is noticed rather than skipped.
bool waitsBeforePublishing(String yml, String name, List<String> publishing) {
  final job = jobBlock(yml, name);
  final wait = job.indexOf('sh scripts/wait-for-checks.sh');
  if (wait < 0) return false;
  for (final step in publishing) {
    final at = job.indexOf(step);
    if (at < 0 || at < wait) return false;
  }
  return true;
}

/// Whether the release jobs no longer need the checks job, which would put the checks back in front of the builds.
bool buildsBesideTheChecks(String yml) => [for (final job in ['android-build', 'ios-release']) jobBlock(yml, job)]
    .every((j) => RegExp(r'needs: \[version-check, find-verified(, send-iphone)?\]').hasMatch(j) && !j.contains('needs: quality-and-security'));

/// What leaves the Android job: the attestation that this project released the bundle (ID-921), the Play upload and the GitHub release.
const List<String> androidPublishes = [
  'uses: actions/attest-build-provenance@',
  'uses: r0adkll/upload-google-play@',
  'uses: softprops/action-gh-release@',
];

/// The permissions [job] is granted, as `name: level`.
List<String> permissionsOf(String job) {
  final m = RegExp(r'^    permissions:\n((?:      .*\n)+)', multiLine: true).firstMatch(job);
  return [for (final l in (m?.group(1) ?? '').split('\n')) if (RegExp(r'^      ([a-z-]+: [a-z]+)').firstMatch(l) case final p?) p.group(1)!];
}

/// What leaves the iOS job: the check of what Apple has, the upload, the notes and testers, the SBOM on the release.
const List<String> iosPublishes = [
  'scripts/app_store_connect.py has-build',
  '- name: Upload to TestFlight',
  '- name: TestFlight notes and testers',
  'gh release upload',
];

/// Whether the check that GitHub requires fails when a share of the tests does. GitHub skips a job whose `needs` failed, and
/// takes a skipped check for a passed one, so the job has to run and say so itself (ID-1338).
bool requiredCheckSeesTheTests(String yml) {
  final job = jobBlock(yml, 'quality');
  final first = job.indexOf('      - name: ');
  return job.contains('name: Quality & static analysis') &&
      job.contains('needs: [osv-scan, tests]') &&
      job.contains(r"if: ${{ !cancelled() && needs.osv-scan.result == 'success' }}") &&
      job.startsWith('      - name: Every share of the tests passed', first) &&
      job.contains(r'TESTS: ${{ needs.tests.result }}') &&
      job.contains(r'[ "$TESTS" = "success" ] || {');
}

void main() {
  final release = File('.github/workflows/release.yml').readAsStringSync().replaceAll('\r\n', '\n');
  final checks = File('.github/workflows/quality_and_security.yml').readAsStringSync();
  final watcher = File('.github/workflows/rerun_unacquired.yml').readAsStringSync();

  group('ID-630: the release builds beside the checks and publishes only after them', () {
    test('neither release job waits for the checks job, so the builds start with the checks', () {
      expect(buildsBesideTheChecks(release), isTrue);
    });

    test('the Android job waits for the checks before the Play upload and the GitHub release', () {
      expect(waitsBeforePublishing(release, 'release', androidPublishes), isTrue);
    });

    test('the iOS job waits for the checks before anything goes to Apple or the release', () {
      expect(waitsBeforePublishing(release, 'ios-release', iosPublishes), isTrue);
      expect(waitsBeforePublishing(release, 'send-iphone', iosPublishes), isTrue, reason: 'ID-1345: the job that sends an early build');
    });

    test('the wait is a step of its own, and gives the script a token that can read the run', () {
      for (final name in ['release', 'ios-release', 'send-iphone']) {
        final job = jobBlock(release, name);
        expect(job, contains('- name: Wait for the quality and security checks'), reason: name);
        expect(job, contains('actions: read'), reason: '$name needs it to read the run\'s jobs');
      }
    });

    // ID-921 and ID-922: the job that runs the app's code holds no right to publish, and the one that can publish runs none of it.
    test('the Android build can publish nothing, and the publishing job runs none of the code it publishes', () {
      final build = jobBlock(release, 'android-build'), publish = jobBlock(release, 'release');
      expect(permissionsOf(build), ['contents: read']);
      for (final step in [...androidPublishes, 'secrets.PLAY_CONSOLE_JSON_KEY', 'secrets.GITHUB_TOKEN']) {
        expect(build, isNot(contains(step)), reason: step);
      }
      expect(permissionsOf(publish), containsAll(['contents: write', 'attestations: write', 'id-token: write']));
      expect(publish, isNot(matches(RegExp(r'^\s+(run: )?(flutter|dart) ', multiLine: true))));
      for (final secret in ['KEYSTORE_BASE64', 'KEY_PASSWORD']) {
        expect(publish, isNot(contains(secret)), reason: secret);
      }
      expect(publish, contains('needs: [find-verified, android-build]'));
      expect(publish.indexOf('sha256sum -c -'), inExclusiveRange(0, publish.indexOf('uses: actions/attest-build-provenance@')));
      expect(RegExp(r"if: \$\{\{ inputs\.dry_run != true \}\}\n        uses: actions/attest-build").hasMatch(publish), isTrue,
          reason: 'a trial build releases nothing, so it attests nothing');
    });

    // ID-920.
    test('the signing files are removed straight after the build, whatever its result, and read back', () {
      final job = jobBlock(release, 'android-build');
      final names = RegExp(r'^      - name: (.*)$', multiLine: true).allMatches(job).map((m) => m.group(1)!).toList();
      final at = names.indexOf('Build release assets');
      // ID-1184: written after the build, not before it, and removed straight after the signing.
      expect(names[at + 1], 'Sign the release');
      expect(names[at + 2], 'Remove the signing files');
      final step = job.substring(job.indexOf('- name: Remove the signing files'));
      expect(step.split('\n')[1].trim(), 'if: always()');
      expect(step, contains('rm -f android/release.jks android/key.properties'));
      expect(step, contains('is still there"; exit 1'));
      expect(job, contains('persist-credentials: false'));
    });

    // ID-919: the store keys reach a job only through a GitHub environment, and production waits for Andrew.
    test('every job that uses a store or signing secret names its environment', () {
      final secret = RegExp(r'secrets\.(KEY|PLAY_CONSOLE|APP_STORE_CONNECT|REVENUECAT|APP_REVIEW)');
      for (final f in ['release', 'promote', 'play_listing', 'app_store_listing']) {
        final yml = File('.github/workflows/$f.yml').readAsStringSync().replaceAll('\r\n', '\n');
        final jobs = yml.substring(yml.indexOf('\njobs:'));
        for (final id in RegExp(r'^  ([a-z][a-z0-9-]*):$', multiLine: true).allMatches(jobs).map((m) => m.group(1)!)) {
          final job = jobBlock(jobs, id);
          if (secret.hasMatch(job)) expect(job, matches(RegExp(r'^    environment: ', multiLine: true)), reason: '$f.yml $id');
        }
      }
    });

    test('a promotion to production uses the environment that waits for approval, on both stores, and nothing else does', () {
      final promote = File('.github/workflows/promote.yml').readAsStringSync().replaceAll('\r\n', '\n');
      const gate = "environment: \${{ inputs.target_track == '** PRODUCTION **' && inputs.dry_run != true && 'store-production' || 'store-upload' }}";
      expect(jobBlock(promote, 'promote'), contains(gate));
      expect(jobBlock(promote, 'app-store'), contains(gate));
      expect(release, isNot(contains('store-production')));
    });

    test('the checks still need the version check, and a release run asks for the lighter set', () {
      final call = jobBlock(release, 'quality-and-security');
      expect(call, contains('needs: [version-check, find-verified]'));
      expect(call, contains("release_run: \${{ inputs.build_apk != 'release-apk' }}"));
    });

    test('the debug APK a manual run asked for is fetched after the wait, since the checks build it beside the job', () {
      final job = jobBlock(release, 'release');
      expect(job.indexOf('sh scripts/wait-for-checks.sh'), lessThan(job.indexOf('- name: Download debug APK from quality checks')));
    });

    test('control: without the wait, with it after a publishing step, or with the old need, the checks fail', () {
      expect(waitsBeforePublishing(release.replaceAll('sh scripts/wait-for-checks.sh', 'true'), 'release', androidPublishes), isFalse);
      expect(waitsBeforePublishing(release.replaceAll('sh scripts/wait-for-checks.sh', 'true'), 'ios-release', iosPublishes), isFalse);
      // The wait taken out of its place and put after the Play upload is no gate.
      final moved = release
          .replaceFirst('run: sh scripts/wait-for-checks.sh', 'run: true')
          .replaceFirst('- name: Trial build notice', '- name: Wait late\n        run: sh scripts/wait-for-checks.sh\n\n      - name: Trial build notice');
      expect(waitsBeforePublishing(moved, 'release', androidPublishes), isFalse);
      for (final need in ['needs: [version-check, find-verified]\n    if: \${{ (starts', 'needs: [version-check, find-verified, send-iphone]\n    if: ']) {
        expect(need.allMatches(release), hasLength(1), reason: need);
        final old = release.replaceFirst(need, need.replaceFirst(RegExp(r'\[.*?\]'), 'quality-and-security'));
        expect(buildsBesideTheChecks(old), isFalse, reason: need);
      }
    });
  });

  group('ID-1338: the check that GitHub requires fails when a share of the tests does', () {
    test('it runs after them whatever became of them, and its first step fails unless they passed', () {
      expect(requiredCheckSeesTheTests(checks.replaceAll('\r\n', '\n')), isTrue);
    });

    test('the check tells when any part of that is taken out', () {
      final yml = checks.replaceAll('\r\n', '\n');
      for (final (what, without) in [
        (r"    if: ${{ !cancelled() && needs.osv-scan.result == 'success' }}", ''),
        ('needs: [osv-scan, tests]', 'needs: osv-scan'),
        (r'[ "$TESTS" = "success" ] || {', 'true || {'),
      ]) {
        expect(yml, contains(what));
        expect(requiredCheckSeesTheTests(yml.replaceFirst(what, without)), isFalse, reason: what);
      }
    });

    test('every share there is runs, and its coverage is joined', () {
      final job = jobBlock(checks.replaceAll('\r\n', '\n'), 'tests');
      final shares = RegExp(r'share: \[([\d, ]+)\]').firstMatch(job)!.group(1)!.split(', ');
      expect(shares, [for (var i = 1; i <= shares.length; i++) '$i']);
      expect(job, contains('files "\$SHARE" ${shares.length} >'));
      expect(job, contains('of ${shares.length})'));
      expect(checks, contains('coverage-share-[${shares.join()}]/lcov.info'));
    });
  });

  group('ID-685: a tag run reuses what a release run on dev recorded for the same source tree', () {
    test('only a tag run looks for a recorded pass, and the checks are skipped only when one is found', () {
      final find = jobBlock(release, 'find-verified');
      expect(find, contains("IS_TAG: \${{ startsWith(github.ref, 'refs/tags/v') }}"));
      expect(find, contains('sh scripts/find-recorded-build.sh verified'));
      expect(jobBlock(release, 'quality-and-security'), contains("if: \${{ needs.find-verified.outputs.verified != 'true' && inputs.iphone_only != true }}"));
    });

    test('a pass is recorded only after the checks passed, and only from dev, main or a tag', () {
      final job = jobBlock(release, 'record-verified');
      expect(job, contains('needs: quality-and-security'));
      expect(job, contains("needs.quality-and-security.result == 'success'"));
      for (final ref in ['refs/heads/dev', 'refs/heads/main', 'refs/tags/v']) {
        expect(job, contains(ref), reason: ref);
      }
      expect(job, contains('name: \${{ env.RECORD_NAME }}'));
    });

    test('both release jobs tell the wait whether the checks were recorded as passed', () {
      for (final name in ['release', 'ios-release']) {
        expect(jobBlock(release, name), contains('VERIFIED: \${{ needs.find-verified.outputs.verified }}'), reason: name);
      }
    });

    test('Apple checks the recorded .ipa before anything is published, and any failure leaves the build to run', () {
      final job = jobBlock(release, 'ios-release');
      final reuse = job.substring(job.indexOf('- name: Check Apple accepts the recorded signed build'));
      expect(reuse.split('\n').take(5).join('\n'), allOf(contains('id: reuse'), contains('continue-on-error: true')));
      expect(reuse, contains('xcrun altool --validate-app'));
      expect(job.indexOf('--validate-app'), lessThan(job.indexOf('sh scripts/wait-for-checks.sh')));
    });

    test('the build steps run unless the recorded build was accepted', () {
      final job = jobBlock(release, 'ios-release');
      for (final step in [
        '- name: Prepare the Xcode project',
        "- name: Archive, signed with the team's own certificate",
        '- name: Generate the iOS SBOM',
        '- name: Export the .ipa for App Store Connect',
        '- name: Check the .ipa is signed for the App Store by the team',
      ]) {
        final at = job.indexOf(step);
        expect(at, greaterThan(0), reason: step);
        expect(job.substring(at).split('\n').take(3).join('\n'), contains("if: \${{ steps.reuse.outputs.ok != 'true' }}"), reason: step);
      }
    });

    test('the recorded .ipa is uploaded only after the wait, and only when it was accepted and Apple does not have the build', () {
      final job = jobBlock(release, 'ios-release');
      final upload = job.substring(job.indexOf('- name: Upload the recorded build to TestFlight'));
      final head = upload.split('\n').take(3).join('\n');
      expect(head, contains("steps.reuse.outputs.ok == 'true'"));
      expect(head, contains("steps.asc.outputs.uploaded == 'false'"));
      expect(upload, contains('xcrun altool --upload-app'));
      expect(job.indexOf('--upload-app'), greaterThan(job.indexOf('sh scripts/wait-for-checks.sh')));
    });

    test('a build is kept for the tree only when Apple accepted it, and its key copy is removed at the end', () {
      final job = jobBlock(release, 'ios-release');
      expect(job, contains("steps.validate.outcome == 'success'"));
      expect(job, contains('name: cfg-pia-wg-ios-signed-\${{ steps.recorded.outputs.tree }}'));
      expect(job, contains('rm -f "\$HOME"/.appstoreconnect/private_keys/AuthKey_*.p8'));
    });
  });

  group('ID-630: what a release run and a pull request leave out', () {
    test('the debug APK, the release bundle and MobSF are left out of a release run', () {
      for (final name in ['build-debug', 'build-release', 'security']) {
        expect(jobBlock(checks, name), contains('inputs.release_run != true'), reason: name);
      }
    });

    test('what decides is not left out: tests, analysis, Sonar, OSV and CodeQL take no release_run condition', () {
      for (final name in ['quality', 'osv-scan', 'codeql']) {
        expect(jobBlock(checks, name), isNot(contains('release_run')), reason: name);
      }
    });

    test('the weekly scan leaves out the release bundle and keeps everything that looks for a new vulnerability', () {
      expect(jobBlock(checks, 'build-release'), contains("github.event_name != 'schedule'"));
      expect(checks, contains('cron: "25 17 * * 1"'));
      expect(jobBlock(checks, 'codeql'), isNot(contains('schedule')));
      expect(jobBlock(checks, 'osv-scan'), isNot(contains('schedule')));
    });

    test('control: a job without its release_run condition fails the check', () {
      // build-debug is the job with the 20-minute limit (ID-906), so its condition is found by that and not by the steps after it.
      expect(jobBlock(checks.replaceFirst("if: \${{ inputs.release_run != true }}\n    runs-on: ubuntu-latest\n    timeout-minutes: 20\n", "runs-on: ubuntu-latest\n    timeout-minutes: 20\n"), 'build-debug'),
          isNot(contains('release_run')));
    });
  });

  group('ID-630, ID-1076: the watcher re-runs a job that never got a runner, up to four times', () {
    test('it watches the two workflows that build for iOS, under the names they have', () {
      expect(release, contains('name: "Build and release"'));
      expect(checks, contains('name: "Quality & security"'));
      expect(watcher, contains('workflows: ["Build and release", "Quality & security"]'));
      expect(watcher, contains('types: [completed]'));
    });

    test('it acts only on a run that did not succeed, on attempts 1 to 4, so it cannot loop', () {
      expect(watcher, contains("github.event.workflow_run.conclusion != 'success'"));
      expect(watcher, contains('github.event.workflow_run.run_attempt <= 4'));
    });

    test('it re-runs only the failed jobs, and only when one says it was not acquired by a runner', () {
      expect(watcher, contains("grep -q 'was not acquired by Runner'"));
      expect(watcher, contains('gh run rerun "\$RUN_ID" --failed'));
      expect(RegExp(r'gh run rerun').allMatches(watcher).length, 1);
    });

    test('its only secret is the run\'s own token, and it checks out nothing', () {
      final named = RegExp(r'secrets\.[A-Z_]+').allMatches(watcher).map((m) => m.group(0)).toSet();
      expect(named, {'secrets.GITHUB_TOKEN'});
      expect(watcher, isNot(contains('actions/checkout')));
      expect(watcher, contains('contents: read'));
      expect(watcher, contains('actions: write'));
    });

    test('control: without the attempt check, or re-running everything, the check fails', () {
      expect(watcher.replaceFirst('github.event.workflow_run.run_attempt <= 4', 'true'), isNot(contains('run_attempt <= 4')));
      expect(watcher.replaceFirst('--failed', ''), isNot(contains('--failed')));
    });
  });
}
