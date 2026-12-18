// test/unit/ios_deployment_target_test.dart - the app keeps its minimum iOS of 15.0 (ID-907).
//
// On 2026-12-19 Xcode 27.3 offered "update to recommended settings" and, among its changes, set the Runner and RunnerTests
// targets to `$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET)`, which is 17.0 on that Xcode: it would have dropped every iPhone
// that cannot run iOS 17 without anything saying so. Andrew chose to keep iOS 15 and 16 (2026-12-19). Xcode offers the
// change again each time it opens the project, so this fails the build if it is accepted: the project-level minimum is
// 15.0 in each of its three configurations, the widget's is 17.0 in each of its three, and nothing else sets one.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kProject = 'ios/Runner.xcodeproj/project.pbxproj';
const String kAppMinimum = '15.0';
const String kWidgetMinimum = '17.0';

/// Each value `IPHONEOS_DEPLOYMENT_TARGET` is set to in [pbxproj], with how many times, in the order they first appear.
/// A setting that is a build variable, such as `$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET)`, is kept as written.
Map<String, int> deploymentTargets(String pbxproj) {
  final counts = <String, int>{};
  for (final m in RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = "?([^";]+)"?;').allMatches(pbxproj)) {
    counts[m.group(1)!] = (counts[m.group(1)] ?? 0) + 1;
  }
  return counts;
}

void main() {
  test('the check itself: a recommended-target line, an extra minimum or a missing one is seen', () {
    const ok = 'IPHONEOS_DEPLOYMENT_TARGET = 15.0;\nIPHONEOS_DEPLOYMENT_TARGET = 17.0;\n';
    expect(deploymentTargets(ok), {'15.0': 1, '17.0': 1});
    const xcode = 'IPHONEOS_DEPLOYMENT_TARGET = "\$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET)";\nIPHONEOS_DEPLOYMENT_TARGET = 15.0;\n';
    expect(deploymentTargets(xcode).keys, contains(r'$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET)'));
    expect(deploymentTargets('nothing here'), isEmpty);
  });

  test('the app and its tests keep iOS $kAppMinimum, the widget keeps $kWidgetMinimum, and nothing else sets a minimum', () {
    final found = deploymentTargets(File(kProject).readAsStringSync());
    expect(found, {kAppMinimum: 3, kWidgetMinimum: 3},
        reason: 'Xcode\'s "update to recommended settings" sets the app to \$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET), 17.0 on Xcode 27.3, '
            'which drops iOS 15 and 16; take the rest of the upgrade and not that line (ID-907).');
  });

  test('no recommended-target variable is used anywhere in the project', () {
    expect(File(kProject).readAsStringSync(), isNot(contains('RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET')));
  });
}
