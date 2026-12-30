// test/unit/picture_builds_test.dart - every picture of the app has the build it was drawn at on record (ID-949, ID-1350).
//
// Until build 636 all of them had to be of one build. Only those of screens that changed are redrawn now, and the others keep
// the build in their header (Andrew, 2026-12-30). What still has to agree is one screen in every language. The picture test
// makes the record; this reads it, so it runs everywhere, with no fonts and nothing drawn.
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/play_listing.dart' show readListings;

// Not drawn by the test: the reboot countdown is a crop with no header, and 99.01 is cut from 00.0 by readme-crops.py.
const _notDrawn = {'99.01-hamburger-off-main.png'};

/// [path] without its language: images/fr/x.png is the French copy of images/x.png.
String _screen(String path) =>
    path.replaceFirst(RegExp(r'^images/[a-z]{2}(_[A-Z][a-z]{3})?/'), 'images/').replaceFirst(RegExp(r'^play-store/[^/]+/screenshots/'), 'play-store/screenshots/');

/// What is wrong with [builds], a picture's path to the build it was drawn at, against the [pictures] there are.
List<String> problems(Map<String, String> builds, Iterable<String> pictures) => [
      for (final p in pictures)
        if (!builds.containsKey(p)) '$p has no recorded build',
      for (final p in builds.keys)
        if (!pictures.contains(p)) '$p is recorded and is not there',
      for (final MapEntry(key: screen, value: drawnAt) in _byScreen(builds).entries)
        if (drawnAt.length > 1) '$screen was drawn at ${(drawnAt.toList()..sort()).join(' and ')} in different languages',
    ];

/// Each screen of [builds], with the builds its copies were drawn at.
Map<String, Set<String>> _byScreen(Map<String, String> builds) {
  final found = <String, Set<String>>{};
  builds.forEach((path, build) => found.putIfAbsent(_screen(path), () => {}).add(build));
  return found;
}

/// The versions typed into [source] by hand.
List<String> typedVersions(String source) => [for (final m in RegExp(r'\bv\d+\.\d+\.\d+ build \d+').allMatches(source)) m[0]!];

void main() {
  test('every picture of the app has its build on record, the same in every language', () {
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
    expect(problems(builds, pictures), isEmpty, reason: 'redraw those named: python scripts/redraw-pictures.py 05.01');
  });

  test('no version is typed into the picture tests', () {
    for (final f in ['readme_screenshots_test.dart', 'email_pictures_test.dart']) {
      expect(typedVersions(File('test/release/$f').readAsStringSync()), isEmpty, reason: f);
    }
  });

  test('the check itself: a screen of two builds, a picture with no record, one that is gone and a typed version are each found', () {
    expect(problems({'images/a.png': 'v1.0.1 build 1', 'images/b.png': 'v1.0.2 build 2'}, ['images/a.png', 'images/b.png']), isEmpty);
    for (final (english, other) in [
      ('images/a.png', 'images/zh_Hant/a.png'),
      ('play-store/screenshots/tablet-source/07.png', 'play-store/fr/screenshots/tablet-source/07.png'),
    ]) {
      expect(problems({english: 'v1.0.1 build 1', other: 'v1.0.2 build 2'}, [english, other]),
          ['$english was drawn at v1.0.1 build 1 and v1.0.2 build 2 in different languages']);
    }
    expect(problems({'a': 'v1.0.1 build 1', 'b': 'v1.0.1 build 1'}, ['a']), ['b is recorded and is not there']);
    expect(problems({'a': 'v1.0.1 build 1'}, ['a', 'b']), ['b has no recorded build']);
    expect(problems({'a': 'v1.0.1 build 1', 'b': 'v1.0.1 build 1'}, ['a', 'b']), isEmpty);
    expect(typedVersions('started [script v0.8.194 build 564]'), ['v0.8.194 build 564']);
  });
}
