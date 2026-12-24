// test/unit/picture_builds_test.dart - every picture of the app was drawn at the same build (ID-949).
//
// Andrew, 2026-12-19: the README's and the stores' pictures had headers of two builds, since only the changed ones were
// redrawn, and their logs named a third, typed into the fixture by hand. The picture test records the build each picture
// is drawn at; this reads that record, so it runs everywhere, with no fonts and nothing drawn.
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/play_listing.dart' show readListings;

// Not drawn by the test: the reboot countdown is a crop with no header, and 99.01 is cut from 00.0 by readme-crops.py.
const _notDrawn = {'99.01-hamburger-off-main.png'};

/// What is wrong with [builds], a picture's path to the build it was drawn at, against the [pictures] there are.
List<String> problems(Map<String, String> builds, Iterable<String> pictures) => [
      for (final p in pictures)
        if (!builds.containsKey(p)) '$p has no recorded build',
      if (builds.values.toSet().length > 1) 'drawn at ${(builds.values.toSet().toList()..sort()).join(' and ')}',
    ];

/// The versions typed into [source] by hand.
List<String> typedVersions(String source) => [for (final m in RegExp(r'\bv\d+\.\d+\.\d+ build \d+').allMatches(source)) m[0]!];

void main() {
  test('every picture of the app was drawn at one build', () {
    final builds = Map<String, String>.from(jsonDecode(File('test/release/picture_builds.json').readAsStringSync()) as Map);
    final numbered = RegExp(r'^\d\d\.\d+-.*\.png$');
    final pictures = [
      // The README's, and each other language's copies of them (ID-1119).
      for (final dir in ['images', for (final code in kAppLanguages.keys.where((c) => c != 'en')) 'images/$code'])
        for (final f in Directory(dir).listSync().whereType<File>())
          if (numbered.hasMatch(f.uri.pathSegments.last) ||
              f.uri.pathSegments.last.startsWith('alert-email-') ||
              f.uri.pathSegments.last == 'install-helper-programs.png')
            '$dir/${f.uri.pathSegments.last}',
      // The store screens, and each other language's copies of them (ID-1080).
      for (final dir in [
        'play-store/screenshots/tablet-source',
        for (final folder in readListings().values.toSet()..remove('play-store')) '$folder/screenshots/tablet-source',
      ])
        for (final f in Directory(dir).listSync().whereType<File>())
          if (f.path.endsWith('.png')) '$dir/${f.uri.pathSegments.last}',
    ].where((p) => !_notDrawn.contains(p.split('/').last)).toList();
    expect(pictures.length, greaterThan(30), reason: 'the pictures were not found');
    expect(pictures.where((p) => p.contains('alert-email-')), hasLength(4 * kAppLanguages.length), reason: 'the emails are in the set too (ID-950)');
    expect(problems(builds, pictures), isEmpty, reason: 'redraw the whole set: python scripts/redraw-pictures.py');
  });

  test('no version is typed into the picture tests', () {
    for (final f in ['readme_screenshots_test.dart', 'email_pictures_test.dart']) {
      expect(typedVersions(File('test/release/$f').readAsStringSync()), isEmpty, reason: f);
    }
  });

  test('the check itself: two builds, a picture with no record and a typed version are each found', () {
    expect(problems({'a': 'v1.0.1 build 1', 'b': 'v1.0.2 build 2'}, ['a', 'b']), ['drawn at v1.0.1 build 1 and v1.0.2 build 2']);
    expect(problems({'a': 'v1.0.1 build 1'}, ['a', 'b']), ['b has no recorded build']);
    expect(problems({'a': 'v1.0.1 build 1', 'b': 'v1.0.1 build 1'}, ['a', 'b']), isEmpty);
    expect(typedVersions('started [script v0.8.194 build 564]'), ['v0.8.194 build 564']);
  });
}
