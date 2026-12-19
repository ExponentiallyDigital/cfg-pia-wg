// test/unit/ios_package_versions_test.dart - iOS pins the RevenueCat bridge its Flutter package asks for (ID-955).
//
// purchases_flutter's iOS package names `purchases-hybrid-common` at an exact version, and Xcode keeps what it resolved in two
// Package.resolved files that only a Mac regenerates. A package update made anywhere else leaves them behind: it did three
// times (ID-833, ID-898, ID-952), and the third was found only because someone thought to look. This reads the package that
// pubspec.lock fetched, so a weekly package update shows it on any machine.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _files = [
  'ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved',
  'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
];
const _bridge = 'purchases-hybrid-common';

/// The version [packageSwift] asks for, exactly, of [_bridge].
String? askedFor(String packageSwift) => RegExp('$_bridge(?:\\.git)?",\\s*exact:\\s*"([^"]+)"').firstMatch(packageSwift)?.group(1);

/// The version [packageResolved] pins of [_bridge].
String? pinned(String packageResolved) {
  final pins = (jsonDecode(packageResolved) as Map<String, dynamic>)['pins'] as List<dynamic>;
  for (final pin in pins.cast<Map<String, dynamic>>()) {
    if (pin['identity'] == _bridge) return (pin['state'] as Map<String, dynamic>)['version'] as String?;
  }
  return null;
}

void main() {
  test('both Package.resolved files pin the bridge purchases_flutter asks for', () {
    final config = File('.dart_tool/package_config.json').absolute;
    final packages = (jsonDecode(config.readAsStringSync()) as Map<String, dynamic>)['packages'] as List<dynamic>;
    final root = packages.cast<Map<String, dynamic>>().firstWhere((p) => p['name'] == 'purchases_flutter')['rootUri'] as String;
    final folder = config.uri.resolve(root.endsWith('/') ? root : '$root/');
    final asked = askedFor(File.fromUri(folder.resolve('ios/purchases_flutter/Package.swift')).readAsStringSync());
    expect(asked, isNotNull, reason: "the package's Package.swift no longer names an exact version: read it, and change this test");
    for (final f in _files) {
      expect(pinned(File(f).readAsStringSync()), asked, reason: '$f is behind: regenerate it on the Mac, as ID-952 did');
    }
  });

  test('the check itself: a pin left behind differs from what is asked for', () {
    const swift = '.package(url: "https://github.com/RevenueCat/purchases-hybrid-common.git", exact: "21.12.0")';
    const resolved = '{"pins": [{"identity": "purchases-hybrid-common", "state": {"version": "21.10.0"}}]}';
    expect(askedFor(swift), '21.12.0');
    expect(pinned(resolved), '21.10.0');
    expect(askedFor('from: "21.0.0"'), isNull);
    expect(pinned('{"pins": []}'), isNull);
  });
}
