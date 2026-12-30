// test/unit/early_iphone_test.dart - the iPhone app that is built beside the pull request's checks, in release.yml (ID-1345).
//
// GitHub had no Mac free for 15 minutes or more in two releases running. scripts/watch-pr.sh now starts the signed build early, by
// release.yml with iphone_only, and on the tag send-iphone sends it to Apple without a Mac. These hold what makes that safe: the
// early run publishes nothing, nothing goes to Apple before the checks have passed, and the Mac job does it all when it must.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The job [name] of the workflow [yml].
String _job(String yml, String name) {
  final start = yml.indexOf('\n  $name:\n');
  expect(start, greaterThan(0), reason: name);
  final end = RegExp(r'\n  [a-z][a-z-]*:\n').firstMatch(yml.substring(start + 3))?.start;
  return end == null ? yml.substring(start) : yml.substring(start, start + 3 + end);
}

/// The step [name] of [job], up to the next one.
String _step(String job, String name) {
  final start = job.indexOf('      - name: $name\n');
  expect(start, greaterThan(0), reason: name);
  final next = job.indexOf('\n      - name: ', start + 10);
  return next < 0 ? job.substring(start) : job.substring(start, next);
}

/// The condition of a job or a step.
String _when(String block) => RegExp(r'^ +if: (.*)$', multiLine: true).firstMatch(block)?.group(1) ?? '';

void main() {
  final yml = File('.github/workflows/release.yml').readAsStringSync().replaceAll('\r\n', '\n');
  // Read inside the tests, where a job that isn't there is a failure with its name.
  late final mac = _job(yml, 'ios-release'), linux = _job(yml, 'send-iphone');

  test('an early run builds the iPhone app and publishes nothing', () {
    for (final job in ['quality-and-security', 'android-build', 'release']) {
      expect(_when(_job(yml, job)), contains('inputs.iphone_only != true'), reason: job);
    }
    expect(_when(linux), r"${{ startsWith(github.ref, 'refs/tags/v') }}", reason: 'a tag only');
    // What sends something needs a tag, or testflight asked for, which watch-pr.sh doesn't.
    for (final step in ['Upload to TestFlight', 'Upload the recorded build to TestFlight', 'TestFlight notes and testers', 'Attach the iOS SBOM to the release']) {
      expect(_when(_step(mac, step)), contains("startsWith(github.ref, 'refs/tags/v')"), reason: step);
    }
    final watch = File('scripts/watch-pr.sh').readAsStringSync();
    expect(watch, contains('--ref dev -f iphone_only=true -f dry_run=true -f tag_name="\$tag"'));
    expect(watch, isNot(contains('testflight')));
    expect(_when(_step(mac, 'Wait for the quality and security checks')), r'${{ inputs.iphone_only != true }}');
  });

  test('an early run fails when its app is not kept, and a release does not', () {
    for (final step in ['Have Apple check the .ipa, and keep it for this source tree', 'Keep the signed build for this source tree']) {
      expect(_step(mac, step), contains(r'continue-on-error: ${{ inputs.iphone_only != true }}'), reason: step);
    }
  });

  test('the early app goes to Apple only once every check has passed', () {
    final order = [
      for (final step in ['Wait for the early iPhone build, if one is going', 'Find a signed build of this source tree', 'Wait for the quality and security checks',
          'Is the build in App Store Connect already', 'Upload to TestFlight', 'Say whether a Mac is still needed', 'TestFlight notes and testers'])
        linux.indexOf('- name: $step\n')
    ];
    expect(order.every((i) => i > 0), isTrue, reason: '$order');
    expect(order, [...order]..sort());
    expect(_step(linux, 'Wait for the quality and security checks'), isNot(contains('continue-on-error')));
    expect(linux, contains(r'VERIFIED: ${{ needs.find-verified.outputs.verified }}'));
  });

  test('when it is not sent, the Mac job runs and does it all; when it is, no Mac is asked for', () {
    expect(_step(linux, 'Upload to TestFlight'), contains('continue-on-error: true'));
    final said = _step(linux, 'Say whether a Mac is still needed');
    expect(said, contains(r'if [ "$FOUND" = "true" ] && { [ "$THERE" = "true" ] || [ "$UPLOAD" = "success" ]; }; then'));
    expect(mac, contains('needs: [version-check, find-verified, send-iphone]'));
    final when = _when(mac);
    for (final part in ['!cancelled()', "needs.version-check.result == 'success'", "needs.send-iphone.outputs.sent != 'true'"]) {
      expect(when, contains(part));
    }
    for (final step in ['Set up Flutter', 'TestFlight notes and testers', 'Attach the iOS SBOM to the release']) {
      expect(_when(_step(linux, step)), r"${{ steps.sent.outputs.sent == 'true' }}", reason: step);
    }
  });

  test('an early build that is going holds up neither the preflight nor the release', () {
    for (final f in ['release-preflight', 'drive-release']) {
      expect(File('scripts/$f.sh').readAsStringSync().replaceAll(r'\"', '"'), contains('(.displayTitle | startswith("Early iPhone build") | not)'), reason: f);
    }
    expect(yml, contains("inputs.iphone_only && format('Early iPhone build - {0}', inputs.tag_name)"));
  });
}
