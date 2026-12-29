// test/unit/ci_config_test.dart - settings in .github that are easy to undo by accident: every workflow
// builds with the Flutter pinned in pubspec.yaml (ID-410), Dependabot's PRs go to dev (ID-412), and the
// Play upload goes to the internal track (ID-415).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath;

import '../../tool/android_tools.dart' show kCodeqlCompilersUrl;
import '../../tool/flutter_pin.dart';

/// Each `subosito/flutter-action` step in [yaml], as the lines from its `uses:` to the next step.
List<String> _flutterSteps(String yaml) {
  final lines = yaml.split('\n');
  final steps = <String>[];
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].contains('uses: subosito/flutter-action@')) continue;
    final b = StringBuffer(lines[i]);
    for (var j = i + 1; j < lines.length && !RegExp(r'^\s*- ').hasMatch(lines[j]) && lines[j].trim().isNotEmpty; j++) {
      b.write('\n${lines[j]}');
    }
    steps.add(b.toString());
  }
  return steps;
}

void main() {
  final workflows = Directory('.github/workflows').listSync().whereType<File>().where((f) => f.path.endsWith('.yml')).toList();

  test('the step reader finds a step and its settings', () {
    const yaml = '      - name: Set up Flutter\n        uses: subosito/flutter-action@abc # v2\n        with:\n          channel: "stable"\n\n      - name: Next\n';
    expect(_flutterSteps(yaml).single, contains('channel: "stable"'));
  });

  test('every Flutter setup installs the version pinned in pubspec.yaml', () {
    var found = 0;
    for (final f in workflows) {
      for (final step in _flutterSteps(f.readAsStringSync())) {
        found++;
        // The weekly job's second setup installs the newer version it is proposing, on purpose.
        if (f.path.endsWith('weekly_updates.yml') && step.contains('steps.pin.outputs.latest')) continue;
        expect(step, contains('flutter-version-file: pubspec.yaml'), reason: '${f.path}:\n$step');
        expect(step, isNot(contains('channel:')), reason: '${f.path}: a channel installs whatever is current\n$step');
      }
    }
    expect(found, greaterThanOrEqualTo(7), reason: 'the step reader has stopped finding the steps');
  });

  test('pubspec.yaml pins an exact Flutter version, as flutter-version-file needs', () {
    expect(pinnedFlutter(File('pubspec.yaml').readAsStringSync()), matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });

  // ID-415. The action's `tracks` input defaults to production, so the step must name internal itself,
  // and the deprecated `track` is gone: with both, which one wins is the action's business.
  test('the Play upload goes to the internal track, through tracks rather than the deprecated track', () {
    final yaml = File('.github/workflows/release.yml').readAsStringSync();
    final start = yaml.indexOf('uses: r0adkll/upload-google-play@');
    expect(start, greaterThan(0), reason: 'release.yml no longer has the Play upload step');
    final next = yaml.indexOf(RegExp(r'^\s*- name:', multiLine: true), start);
    final step = yaml.substring(start, next < 0 ? yaml.length : next);
    expect(RegExp(r'^\s+tracks:\s*internal\s*$', multiLine: true).hasMatch(step), isTrue, reason: step);
    expect(RegExp(r'^\s+track:', multiLine: true).hasMatch(step), isFalse, reason: step);
  });

  // ID-1251: the simulator check found nothing in 139 attempts and 32 of them failed for other reasons. What replaces it is a
  // hook on this PC and the preflight, so nothing on GitHub may quietly go back to needing a Mac for a pull request.
  test('no pull request check needs a Mac, and the signed build still compiles the iPhone app', () {
    final checks = File('.github/workflows/quality_and_security.yml').readAsStringSync();
    expect(checks, contains('name: Quality & static analysis'));
    expect(checks, isNot(contains(RegExp(r'runs-on: *(macos|xcode)'))));
    expect(File('.github/workflows/release.yml').readAsStringSync(), contains('runs-on: xcode-27'));
  });

  // ID-1242: a stored copy of Flutter saved seconds, filled the 10 GB limit and stalled a release's check for 55 minutes, twice.
  test('no workflow stores Flutter itself, and one that stores the Dart packages says so', () {
    var setups = 0;
    for (final file in Directory('.github/workflows').listSync().whereType<File>().where((f) => f.path.endsWith('.yml'))) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].contains('uses: subosito/flutter-action@')) continue;
        setups++;
        final step = lines.skip(i + 1).takeWhile((l) => !l.trimLeft().startsWith('- ')).map((l) => l.trim()).toList();
        expect(step, contains('cache: false'), reason: '${file.path}:${i + 1}');
      }
    }
    expect(setups, greaterThan(10), reason: 'the steps were not found');
  });

  // ID-418. A shape test, like ID-405's: the job's own run is the evidence that it signs.
  test('the release builds a signed iOS app with the App Store Connect key, and keeps the key secret', () {
    final yaml = File('.github/workflows/release.yml').readAsStringSync();
    final start = yaml.indexOf(RegExp(r'^  ios-release:', multiLine: true));
    expect(start, greaterThan(0), reason: 'no ios-release job');
    final next = yaml.indexOf(RegExp(r'^  [a-z-]+:', multiLine: true), start + 1);
    final job = yaml.substring(start, next < 0 ? yaml.length : next);
    // ID-631: the Xcode 27 runner, so the upload is built with the iOS 27 SDK (ITMS-90725).
    expect(job, contains('runs-on: xcode-27'));
    // ID-630: it builds beside the checks and waits for them before it publishes (release_gate_test.dart).
    expect(job, contains('needs: [version-check, find-verified]'));
    expect(job, contains('sh scripts/wait-for-checks.sh'));
    for (final s in ['APP_STORE_CONNECT_KEY_ID', 'APP_STORE_CONNECT_ISSUER_ID', 'APP_STORE_CONNECT_API_KEY']) {
      expect(job, contains('secrets.$s'), reason: s);
    }
    expect(job, contains('-allowProvisioningUpdates'));
    // ID-401: the App Store build carries the RevenueCat key, and refuses to build without it.
    expect(job, contains('--dart-define=REVENUECAT_IOS_KEY="\$REVENUECAT_IOS_KEY"'));
    expect(job, contains('if [ -z "\$REVENUECAT_IOS_KEY" ]; then'));
    // ID-431: a tag, or a manual run asking for it, uploads to App Store Connect; nothing else does.
    // ID-468: and only a build Apple hasn't got, since it refuses a build number twice.
    final upload = job.substring(job.indexOf('- name: Upload to App Store Connect for TestFlight'));
    expect(upload.split('\n')[1],
        contains("if: \${{ (startsWith(github.ref, 'refs/tags/v') || inputs.testflight == true) && steps.asc.outputs.uploaded == 'false' && steps.reuse.outputs.ok != 'true' }}"));
    final asked = job.substring(job.indexOf('- name: Is the build in App Store Connect already'));
    expect(asked.split('\n')[1], contains('id: asc'));
    expect(asked, contains('scripts/app_store_connect.py has-build --build "\$BUILD"'));
    expect(job.indexOf('has-build'), lessThan(job.indexOf('- name: Upload to App Store Connect for TestFlight')));
    expect(upload, contains('Set :destination upload'));
    expect(job, contains('-exportOptionsPlist ios/ExportOptions.plist'));
    // The key never reaches the log, and never outlives the job.
    expect(RegExp(r'echo[^\n]*\$ASC_API_KEY').hasMatch(job), isFalse);
    expect(RegExp(r'if: always\(\)\s+run: \|\s+rm -f "\$RUNNER_TEMP/AuthKey\.p8"\s+rm -f "\$HOME"/\.appstoreconnect/private_keys/AuthKey_\*\.p8').hasMatch(job), isTrue,
        reason: 'the key, and the copy altool reads (ID-685), are both removed');

    // Exported for App Store Connect by the team the Xcode project signs with (ID-422).
    final export = File('ios/ExportOptions.plist').readAsStringSync();
    expect(RegExp(r'<key>method</key>\s*<string>app-store-connect</string>').hasMatch(export), isTrue);
    final team = RegExp(r'<key>teamID</key>\s*<string>([^<]+)</string>').firstMatch(export)!.group(1);
    expect(File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(), contains('DEVELOPMENT_TEAM = $team;'));
  });

  // ID-455. Like the Play listing's: checked before anything is sent, and a check-only run sends nothing.
  test('the App Store listing workflow checks first, pins its packages, and keeps the key out of the log', () {
    final yaml = File('.github/workflows/app_store_listing.yml').readAsStringSync();
    expect(yaml, contains('scripts/app_store_connect.py listing --check'));
    expect(yaml, contains('PyJWT==2.15.1 cryptography==51.0.1 requests==2.34.2'));
    final publish = yaml.substring(yaml.indexOf('- name: Publish the listing'));
    expect(publish.split('\n')[1], contains(r'if: ${{ !inputs.check_only && !inputs.waiting_only }}'));
    // Listing what waits at Apple sends nothing (ID-1256): the two steps that write are left out of that run.
    expect(RegExp(r"(listing|testers)'\n").allMatches(yaml), hasLength(2));
    expect(RegExp(r'if: \$\{\{ !inputs\.check_only && !inputs\.waiting_only \}\}').allMatches(yaml), hasLength(2));
    expect(yaml.indexOf('listing --check'), lessThan(yaml.indexOf('- name: Publish the listing')));
    expect(RegExp(r'echo[^\n]*APP_STORE_CONNECT_API_KEY').hasMatch(yaml), isFalse);
    // The release's TestFlight upload gets its notes and testers the same way (ID-432, ID-465).
    final release = File('.github/workflows/release.yml').readAsStringSync();
    expect(release, contains('scripts/app_store_connect.py whats-new --build "\$BUILD" --notes play-store/whatsnew-en-AU'));
    expect(release, contains('scripts/app_store_connect.py testers'));
    // ID-436: the build goes on the App Store version only when a manual run asks for it, and never on a trial (ID-1170).
    expect(release, contains(r'ATTACH_BUILD: ${{ inputs.attach_build == true && inputs.dry_run != true }}'));
    expect(release, contains('if [ "\$ATTACH_BUILD" = "true" ]; then'));
  });

  // ID-468. A shape test: each store's job, the same build on both, and the dry run reaching both.
  // The App Store side's decisions have their own tests, in scripts/tests/test_app_store_connect.py.
  test('Promote release promotes the same build on Google Play and the App Store', () {
    final yaml = File('.github/workflows/promote.yml').readAsStringSync();
    String job(String name) {
      final start = yaml.indexOf(RegExp('^  $name:', multiLine: true));
      expect(start, greaterThan(0), reason: 'no $name job');
      final next = yaml.indexOf(RegExp(r'^  [a-z-]+:', multiLine: true), start + 1);
      return yaml.substring(start, next < 0 ? yaml.length : next);
    }

    expect(yaml, contains(r'BUILD: ${{ inputs.build }}'));
    expect(job('check'), contains("'' | *[!0-9]*)"));
    final play = job('promote'), apple = job('app-store');
    for (final j in [play, apple]) {
      expect(j, contains('needs: check'));
      expect(j, contains(r'DRY_RUN: ${{ inputs.dry_run }}'));
    }
    expect(play, contains("if: \${{ inputs.stores != 'App Store only' }}"));
    expect(apple, contains("if: \${{ inputs.stores != 'Google Play only' }}"));
    expect(apple, contains('scripts/app_store_connect.py promote --build "\$BUILD" --to "\$TO_TRACK" \$flag'));
    expect(apple, contains('[ "\$DRY_RUN" = "true" ] && flag="--dry-run"'));
    // Play's job refuses a source track that doesn't carry the build named.
    expect(File('scripts/play_promote.py').readAsStringSync(), contains("os.environ.get('BUILD', '')"));
    // And the scripts' own tests run with the rest.
    expect(File('.github/workflows/quality_and_security.yml').readAsStringSync(),
        contains("python3 -m unittest discover -s scripts/tests -t scripts -p 'test_*.py'"));
  });

  // ID-1211: the step's own script is run, as GitHub runs it, for every pair of tracks.
  test('Promote release refuses production from any track but beta', () {
    final lines = File('.github/workflows/promote.yml').readAsStringSync().replaceAll('\r\n', '\n').split('\n');
    final from = lines.indexWhere((l) => l.trim() == 'run: |', lines.indexWhere((l) => l.contains('- name: Validate inputs')));
    final script = [for (final l in lines.skip(from + 1).takeWhile((l) => l.startsWith('          '))) l.substring(10)].join('\n');
    expect(script, contains('FROM_TRACK'));
    final file = File('${Directory.systemTemp.createTempSync('promote_check_').path}/check.sh')..writeAsStringSync('$script\n');
    try {
      for (final (source, target, allowed) in [
        ('internal', 'alpha', true),
        ('alpha', 'beta', true),
        ('beta', 'production', true),
        ('internal', 'production', false),
        ('alpha', 'production', false),
        ('beta', 'beta', false),
      ]) {
        final r = runScript([scriptPath(file.path)], environment: {'FROM_TRACK': source, 'TO_TRACK': target, 'BUILD': '5'});
        expect(r.exitCode == 0, allowed, reason: '$source to $target: ${r.stdout}${r.stderr}');
      }
    } finally {
      file.parent.deleteSync(recursive: true);
    }
  });

  test("Dependabot's PRs go to dev, not straight to main", () {
    final config = File('.github/dependabot.yml').readAsStringSync();
    final ecosystems = RegExp(r'^\s+- package-ecosystem:', multiLine: true).allMatches(config).length;
    final toDev = RegExp(r'^\s+target-branch:\s*"?dev"?\s*$', multiLine: true).allMatches(config).length;
    expect(ecosystems, greaterThan(0));
    expect(toDev, ecosystems, reason: 'every update block needs target-branch: "dev"');
  });

  test("the weekly Flutter update regenerates THIRD-PARTY-NOTICES.md and commits it with the pin", () {
    // The notices name the Flutter SDK's version; on 2026-11-02 the update to 3.47.9 left them at 3.47.8 (ID-507).
    final yaml = File('.github/workflows/weekly_updates.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final flutterJob = yaml.substring(yaml.indexOf('\n  flutter:'), yaml.indexOf('\n  packages:'));
    expect(flutterJob, contains('run: dart run tool/third_party_notices.dart'));
    expect(flutterJob, contains('git diff -- pubspec.yaml pubspec.lock THIRD-PARTY-NOTICES.md > "\$d/change.patch"'));
  });

  test('the weekly package update moves the iPhone pins before its tests, and puts them in the pull request (ID-1298)', () {
    final yaml = File('.github/workflows/weekly_updates.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final job = yaml.substring(yaml.indexOf('\n  packages:'), yaml.indexOf('\n  packages-pr:'));
    final pins = job.indexOf('run: dart run tool/ios_package_pins.dart');
    expect(pins, greaterThan(job.indexOf('run: flutter pub upgrade')));
    expect(pins, lessThan(job.indexOf('run: flutter test')));
    expect(job, contains("'ios/*/Package.resolved'"));
  });

  // ID-576: Gradle, the Android Gradle plugin and Kotlin move weekly too, to their latest releases, gated
  // on the job's own checks, with the release pull request named as the check a debug build can't make.
  test('the weekly Android tools update moves all three, regenerates what follows, and opens a draft on failure', () {
    final yaml = File('.github/workflows/weekly_updates.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final start = yaml.indexOf('\n  android-tools:');
    expect(start, greaterThan(0), reason: 'weekly_updates.yml has no android-tools job');
    final job = yaml.substring(start);
    expect(job, contains('dart run tool/android_tools.dart --check'));
    expect(job, contains('dart run tool/android_tools.dart --set --gradle'));
    expect(job, contains('gradle-\$v-all.zip.sha256'), reason: "the wrapper refuses a distribution without its checksum");
    // services.gradle.org answers the checksum with a 301, whose HTML page curl -sf hands back as the
    // body; found by rehearsing the job, 2026-11-14. Every fetch follows redirects.
    expect(RegExp(r'curl -sf[^L]').hasMatch(job), isFalse, reason: "a curl in the job that doesn't follow redirects");
    expect(job, contains("grep -qxE '[0-9a-f]{64}'"), reason: 'the checksum is checked to be one before it is used');
    expect(job, contains('--write-locks'));
    expect(job, contains('run: dart run tool/third_party_notices.dart'));
    expect(job, contains('git diff -- android/gradle/wrapper/gradle-wrapper.properties android/settings.gradle.kts '
        'tool/android_tools.dart THIRD-PARTY-NOTICES.md'));
    // ID-842: Kotlin is held to CodeQL's list, read from the latest release's docs, and the PR moves the limit too.
    expect(job, contains(kCodeqlCompilersUrl));
    expect(job, contains('--codeql-rst codeql.rst'));
    expect(job, contains(r'CODEQL: ${{ steps.plan.outputs.codeql }}'));
    expect(job, contains(r'--codeql-kotlin-max "$CODEQL"'));
    // open-bot-pr.sh opens a draft unless this is true, and it is read from the steps' outcomes, not a file (ID-1170).
    expect(job, contains(r'ready: ${{ steps.locks.outcome == '), reason: 'the draft status comes from the runner');
    // The PR names the release bundle: its body is tool/bot_pr.dart's now, and bot_pr_test.dart checks the words (ID-828).
    expect(job, contains('dart run tool/bot_pr.dart android --tools android_tools.json'));
    expect(job, contains('flutter-version-file: pubspec.yaml'));
  });

  // ID-834: jq and mailsend-go run as root on users' routers, so a pin is written only for downloads that match their
  // release's published hashes, and only for a version that still takes what the app passes it.
  test('the weekly helper check verifies before it pins, over HTTPS only, and checks the options the app uses', () {
    final yaml = File('.github/workflows/weekly_updates.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final job = yaml.substring(yaml.indexOf('\n  helpers:'));
    expect(job, contains('dart run tool/helper_pins.dart --check'));
    expect(job, contains('sha256sum.txt'), reason: "jq's published hashes");
    expect(job, contains(r'mailsend-go-$MS_NEW-checksums.txt'), reason: "mailsend-go's published hashes");
    expect(job.indexOf('check "\$d/\$f"'), lessThan(job.indexOf('helper_pins.dart --set')), reason: 'checked before pinned');
    expect(job, contains("--proto '=https' --proto-redir '=https'"));
    expect(RegExp(r'^\s+curl ', multiLine: true).hasMatch(job), isFalse, reason: 'every download goes through fetch');
    for (final option in ['-ssl', '-verifyCert', '-info', '-printCerts', '-V', 'auth', 'body', '-file']) {
      expect(RegExp(' ${RegExp.escape(option)}[ ;]').hasMatch(job), isTrue, reason: 'mailsend-go option $option is checked');
    }
    expect(job, contains('-r --arg'), reason: "jq's options the watchdog uses");
    expect(job, isNot(contains('auto-merge')), reason: 'Andrew merges it');
  });

  // ID-837: Andrew wants the version checks on Monday evening, Melbourne time, after 18:00, not in the morning.
  test('the weekly version checks run on Monday evening in Melbourne, the workflow after Dependabot', () {
    final dependabot = File('.github/dependabot.yml').readAsStringSync();
    expect(RegExp(r'time: "(\d\d):(\d\d)"').allMatches(dependabot).map((m) => m.group(1)), everyElement('18'));
    expect(RegExp(r'timezone: "([^"]+)"').allMatches(dependabot).map((m) => m.group(1)), everyElement('Australia/Melbourne'));
    final yaml = File('.github/workflows/weekly_updates.yml').readAsStringSync();
    final cron = RegExp(r'cron: "(\d+) (\d+) \* \* 1"').firstMatch(yaml)!;
    final utcMinutes = int.parse(cron.group(2)!) * 60 + int.parse(cron.group(1)!);
    // Melbourne is UTC+10 in winter and UTC+11 in summer; Dependabot runs at 18:00 local in both.
    for (final offset in [10, 11]) {
      final local = utcMinutes + offset * 60;
      expect(local, greaterThan(18 * 60), reason: 'after Dependabot at 18:00, UTC+$offset');
      expect(local, lessThan(22 * 60), reason: 'still the evening, UTC+$offset');
    }
  });

  // ID-828: #97 stayed open beside #100, which replaced it, because each set of versions gets its own branch and PR.
  test('the weekly PRs are written by tool/bot_pr.dart, and a newer Flutter or Android tools PR closes the one it replaces', () {
    final yaml = File('.github/workflows/weekly_updates.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final flutter = yaml.substring(yaml.indexOf('\n  flutter:'), yaml.indexOf('\n  packages:'));
    final packages = yaml.substring(yaml.indexOf('\n  packages:'), yaml.indexOf('\n  android-tools:'));
    final android = yaml.substring(yaml.indexOf('\n  android-tools:'), yaml.indexOf('\n  helpers:'));
    final helpers = yaml.substring(yaml.indexOf('\n  helpers:'));
    for (final (name, job, prefix) in [
      ('flutter', flutter, 'bot/flutter-'),
      ('android', android, 'bot/android-tools-'),
      ('helpers', helpers, 'bot/helpers-'),
    ]) {
      expect(job, contains('dart run tool/bot_pr.dart $name'), reason: name);
      expect(job, contains('startswith("$prefix")'), reason: '$name finds the open PRs of its own kind');
      expect(job, contains('--replaces "\$old"'), reason: '$name says in the new PR which it replaces');
      expect(job, contains('mv title.txt body.md "\$d/"'), reason: '$name leaves its words for open-bot-pr.sh');
    }
    // The second job opens the PR and closes the ones it replaces (ID-922): open_bot_pr_test.dart runs it.
    final open = File('scripts/open-bot-pr.sh').readAsStringSync();
    expect(open, contains(r'gh pr close "$N"'));
    expect(packages, contains('dart run tool/bot_pr.dart packages'));
    expect(open, contains(r'gh pr edit "$BRANCH" --repo "$GITHUB_REPOSITORY" --title "$TITLE"'),
        reason: 'the one packages PR is updated in place, title and all');
    expect(yaml, isNot(contains('echo "Checked in this run')), reason: 'no body is written by echo in the YAML any more');
  });

  // ID-546: a commit a workflow pushes back to the branch it ran on (as notices_on_dev.yml did to dev)
  // holds the next PR's checks until a person approves them. The notices are regenerated in the commit
  // steps instead; a workflow may still push its own branch for a PR, as weekly_updates.yml does.
  test('no workflow pushes a commit back to the branch it ran on (ID-546)', () {
    final pushesBack = [
      for (final f in Directory('.github/workflows').listSync().whereType<File>())
        if (f.readAsStringSync().contains('git push origin "HEAD:')) scriptPath(f.path)
    ];
    expect(pushesBack, isEmpty);
    final steps = File('CHANGE-PROCESS.md').readAsStringSync();
    expect(steps, contains('run `dart run tool/third_party_notices.dart` and commit THIRD-PARTY-NOTICES.md with it'));
  });

  // ID-519: the Play listing's screenshots go up with its text, in the same edit, each set replaced whole.
  test('the Play listing workflow replaces all three screenshot sets inside the one edit', () {
    final yaml = File('.github/workflows/play_listing.yml').readAsStringSync().replaceAll('\r\n', '\n');
    expect(yaml, contains('phoneScreenshots:phone sevenInchScreenshots:tablet-7 tenInchScreenshots:tablet-10'));
    final open = yaml.indexOf(r'''call -X POST -d '{}' "$api/edits"'''), delete = yaml.indexOf(r'call -X DELETE "$api/edits/$edit_id/listings/$language/$type"');
    // ID-1080: every listing language sends the screenshots in its own folder, from the list the text goes by (ID-1092).
    expect(yaml, contains(r'''for listing in $(tr ' ' ':' < "$RUNNER_TEMP/listings/folders.txt"); do'''));
    expect(yaml, contains(r'''for dir in $(cut -d ' ' -f 2 "$RUNNER_TEMP/listings/folders.txt" | sort -u'''));
    // ID-1243: a picture that gets a passing failure, such as a 503, is sent again.
    expect(yaml, contains(r'curl -sS --fail-with-body --retry 4 -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: image/png"'));
    final upload = yaml.indexOf(r'?uploadType=media'), commit = yaml.indexOf(r'"$api/edits/$edit_id:commit"');
    expect([open, delete, upload, commit].every((i) => i > 0), isTrue);
    expect(open < delete && delete < upload && upload < commit, isTrue, reason: 'opened, emptied, filled, then committed');
    // Checked, 2 to 8 a set, before anything is sent, and a check-only run sends nothing.
    expect(yaml.indexOf('- name: Check the screenshots'), lessThan(yaml.indexOf('- name: Publish the store listing')));
    expect(yaml, contains(r'if [ "$n" -lt 2 ] || [ "$n" -gt 8 ]; then'));
  });
}
