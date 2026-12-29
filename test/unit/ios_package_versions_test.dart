// test/unit/ios_package_versions_test.dart - iOS pins the RevenueCat bridge its Flutter package asks for (ID-955), and
// tool/ios_package_pins.dart moves the pins (ID-1298).
//
// purchases_flutter's iOS package names `purchases-hybrid-common` at an exact version, and Xcode keeps what it resolved in two
// Package.resolved files. A package update leaves them behind: it did three times (ID-833, ID-898, ID-952), and the third was
// found only because someone thought to look. This reads the package that pubspec.lock fetched, so a weekly package update shows
// it on any machine.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/ios_package_pins.dart';

const String _bridgeUrl = 'https://github.com/RevenueCat/purchases-hybrid-common.git';
const String _plugin = '.package(url: "$_bridgeUrl", exact: "22.4.0"),';
const String _bridgeSwift = '.package(url: "https://github.com/RevenueCat/purchases-ios-spm", exact: "5.115.1"),';

String _hash(String c) => c * 40;

/// `git ls-remote --tags` as GitHub answered on 2026-12-29: the tag's own hash, then the commit it points to.
String _annotated(String version, String tag, String commit) =>
    '${_hash(tag)}\trefs/tags/$version\n${_hash(commit)}\trefs/tags/$version^{}\n';

void main() {
  test('both Package.resolved files pin the bridge purchases_flutter asks for', () {
    final asked = askedFor(pluginSwiftFile().readAsStringSync(), kBridge);
    expect(asked, isNotNull, reason: "the package's Package.swift no longer names an exact version: read it, and change this test");
    for (final f in kResolvedPaths) {
      expect(pinned(File(f).readAsStringSync(), kBridge), asked, reason: '$f is behind: run dart run tool/ios_package_pins.dart');
    }
  });

  test('the two files are the same', () {
    expect(File(kResolvedPaths.first).readAsStringSync(), File(kResolvedPaths.last).readAsStringSync());
  });

  test('the check itself: a pin left behind differs from what is asked for', () {
    const resolved = '{"pins": [{"identity": "purchases-hybrid-common", "state": {"version": "21.10.0"}}]}';
    expect(askedFor(_plugin, kBridge), '22.4.0');
    expect(pinned(resolved, kBridge), '21.10.0');
    expect(askedFor('.package(url: "$_bridgeUrl", from: "21.0.0")', kBridge), isNull);
    expect(pinned('{"pins": []}', kBridge), isNull);
  });

  group('moving the pins', () {
    final source = File(kResolvedPaths.first).readAsStringSync();

    test('both follow from the package, each at the commit its tag points to and not the tag itself', () async {
      final asked = <String>[];
      final pins = await pinsFor(
        _plugin,
        tags: (package, version) async {
          asked.add('$package $version');
          return package == kBridge ? _annotated(version, 'a', 'b') : _annotated(version, 'c', 'd');
        },
        swiftAt: (commit) async {
          asked.add('swift $commit');
          return _bridgeSwift;
        },
      );
      expect(pins, {kBridge: (version: '22.4.0', revision: _hash('b')), kLibrary: (version: '5.115.1', revision: _hash('d'))});
      expect(asked, ['$kBridge 22.4.0', 'swift ${_hash('b')}', '$kLibrary 5.115.1']);

      final moved = withPins(source, pins);
      expect(pinned(moved, kBridge), '22.4.0');
      expect(pinned(moved, kLibrary), '5.115.1');
      expect(moved, allOf(contains(_hash('b')), contains(_hash('d')), isNot(contains(_hash('a')))));
      expect(moved.split('\n').length, source.split('\n').length);
    });

    test('a tag with no commit line of its own is the commit', () {
      expect(commitOf('${_hash('e')}\trefs/tags/1.2.3\n', '1.2.3'), _hash('e'));
    });

    test('writing what is there changes nothing', () {
      final there = {
        for (final pin in ((jsonDecode(source) as Map<String, dynamic>)['pins'] as List<dynamic>).cast<Map<String, dynamic>>())
          pin['identity'] as String: (
            version: (pin['state'] as Map<String, dynamic>)['version'] as String,
            revision: (pin['state'] as Map<String, dynamic>)['revision'] as String,
          ),
      };
      expect(withPins(source, there), source);
    });

    test('it stops on what it cannot read: no tag, no exact version, or a package it does not know', () async {
      expect(() => commitOf('', '1.2.3'), throwsStateError);
      expect(() => commitOf(_annotated('1.2.30', 'a', 'b'), '1.2.3'), throwsStateError);
      Future<String> tags(String package, String version) async => _annotated(version, 'a', 'b');
      await expectLater(pinsFor('from: "22.0.0"', tags: tags, swiftAt: (_) async => _bridgeSwift), throwsStateError);
      await expectLater(pinsFor(_plugin, tags: tags, swiftAt: (_) async => 'from: "5.0.0"'), throwsStateError);
      final pins = {kBridge: (version: '1.0.0', revision: _hash('a')), kLibrary: (version: '1.0.0', revision: _hash('b'))};
      expect(() => withPins(source.replaceFirst(kLibrary, 'something-new'), pins), throwsStateError);
      expect(() => withPins(source, {kBridge: pins[kBridge]!}), throwsStateError);
    });
  });
}
