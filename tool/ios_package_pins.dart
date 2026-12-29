// tool/ios_package_pins.dart - moves the iPhone package pins to what purchases_flutter asks for, without a Mac (ID-1298).
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// `dart run tool/ios_package_pins.dart`, after `flutter pub get` or `flutter pub upgrade`.
//
// Xcode keeps the Swift packages it resolved in two Package.resolved files, each pin a version and the commit its tag points to.
// purchases_flutter names its bridge at an exact version, and the bridge names RevenueCat's iPhone library the same way, so both
// pins follow from the package and RevenueCat's public tags. Xcode still has the last word: scripts/ios-tests.sh builds with them.
// It writes nothing unless both files hold those two packages and no other, so a new package is still resolved on the Mac.

import 'dart:convert';
import 'dart:io';

import 'patient_save.dart';

/// The two files Xcode keeps, which must be the same.
const List<String> kResolvedPaths = [
  'ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved',
  'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
];

/// RevenueCat's bridge, which purchases_flutter asks for.
const String kBridge = 'purchases-hybrid-common';

/// RevenueCat's iPhone library, which the bridge asks for.
const String kLibrary = 'purchases-ios-spm';

/// A pin: the version, and the commit its tag points to.
typedef Pin = ({String version, String revision});

/// The version [packageSwift] asks for, exactly, of [package]; null when it names none.
String? askedFor(String packageSwift, String package) =>
    RegExp('/${RegExp.escape(package)}(?:\\.git)?",\\s*exact:\\s*"([0-9]+(?:\\.[0-9]+)*)"').firstMatch(packageSwift)?.group(1);

/// The version [packageResolved] pins of [package]; null when it has none.
String? pinned(String packageResolved, String package) => _pins(packageResolved)[package];

Map<String, String?> _pins(String packageResolved) => {
      for (final pin in ((jsonDecode(packageResolved) as Map<String, dynamic>)['pins'] as List<dynamic>).cast<Map<String, dynamic>>())
        pin['identity'] as String: (pin['state'] as Map<String, dynamic>)['version'] as String?,
    };

/// The commit tag [version] points to, from the output of `git ls-remote --tags`. An annotated tag has a second line ending
/// `^{}`, which is the commit; the first is then the tag's own hash, which Xcode does not pin.
String commitOf(String lsRemote, String version) {
  final refs = {
    for (final m in RegExp(r'^([0-9a-f]{40})\trefs/tags/(\S+)$', multiLine: true).allMatches(lsRemote)) m.group(2)!: m.group(1)!,
  };
  final commit = refs['$version^{}'] ?? refs[version];
  if (commit == null) throw StateError('no tag $version was found');
  return commit;
}

/// [packageResolved] with each of [pins] moved, and every other character as it was.
String withPins(String packageResolved, Map<String, Pin> pins) {
  final there = _pins(packageResolved).keys.toSet();
  if (there.length != pins.length || !there.containsAll(pins.keys)) {
    throw StateError('Package.resolved holds ${there.join(', ')}, not ${pins.keys.join(' and ')}: resolve it on the Mac');
  }
  var out = packageResolved;
  for (final MapEntry(key: name, value: pin) in pins.entries) {
    final state = RegExp('("identity" : "${RegExp.escape(name)}",[^}]*?"revision" : ")[0-9a-f]{40}(",\\s*"version" : ")[^"]+(")');
    if (state.allMatches(out).length != 1) throw StateError('the pin of $name is not written as expected: resolve it on the Mac');
    out = out.replaceFirstMapped(state, (m) => '${m[1]}${pin.revision}${m[2]}${pin.version}${m[3]}');
  }
  return out;
}

/// The pins that follow from [pluginSwift], purchases_flutter's own Package.swift. [tags] gives a package's `git ls-remote --tags`
/// for one version, and [swiftAt] the bridge's Package.swift at a commit.
Future<Map<String, Pin>> pinsFor(
  String pluginSwift, {
  required Future<String> Function(String package, String version) tags,
  required Future<String> Function(String commit) swiftAt,
}) async {
  final bridge = askedFor(pluginSwift, kBridge);
  if (bridge == null) throw StateError('purchases_flutter names no exact version of $kBridge');
  final bridgeCommit = commitOf(await tags(kBridge, bridge), bridge);
  final library = askedFor(await swiftAt(bridgeCommit), kLibrary);
  if (library == null) throw StateError('$kBridge $bridge names no exact version of $kLibrary');
  return {
    kBridge: (version: bridge, revision: bridgeCommit),
    kLibrary: (version: library, revision: commitOf(await tags(kLibrary, library), library)),
  };
}

/// purchases_flutter's own Package.swift, from the package `flutter pub get` fetched.
File pluginSwiftFile() {
  final config = File('.dart_tool/package_config.json').absolute;
  final packages = (jsonDecode(config.readAsStringSync()) as Map<String, dynamic>)['packages'] as List<dynamic>;
  final root = packages.cast<Map<String, dynamic>>().firstWhere((p) => p['name'] == 'purchases_flutter')['rootUri'] as String;
  final folder = config.uri.resolve(root.endsWith('/') ? root : '$root/');
  return File.fromUri(folder.resolve('ios/purchases_flutter/Package.swift'));
}

Future<String> _tags(String package, String version) async {
  final url = 'https://github.com/RevenueCat/$package.git';
  final r = await Process.run('git', ['ls-remote', '--tags', url, version, '$version^{}']);
  if (r.exitCode != 0) throw StateError('git ls-remote $url failed: ${r.stderr}');
  return r.stdout as String;
}

Future<String> _swiftAt(String commit) async {
  final client = HttpClient();
  try {
    final url = Uri.parse('https://raw.githubusercontent.com/RevenueCat/$kBridge/$commit/Package.swift');
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != 200) throw StateError('$url answered ${response.statusCode}');
    return await response.transform(utf8.decoder).join();
  } finally {
    client.close();
  }
}

Future<void> main() async {
  try {
    final pins = await pinsFor(pluginSwiftFile().readAsStringSync(), tags: _tags, swiftAt: _swiftAt);
    // Both are worked out before either is written.
    final moved = {for (final path in kResolvedPaths) path: withPins(File(path).readAsStringSync(), pins)};
    moved.forEach((path, text) => savePatiently(File(path), text));
    for (final path in kResolvedPaths) {
      final now = _pins(File(path).readAsStringSync());
      stdout.writeln('$path: ${now.entries.map((e) => '${e.key} ${e.value}').join(', ')}');
    }
  } on StateError catch (e) {
    stderr.writeln('the iPhone pins were not moved: ${e.message}');
    exitCode = 1;
  }
}
