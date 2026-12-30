// test/release/release_notes_test.dart - the release notes release.yml publishes (ID-044).
//
// Reported: the GitHub release for v0.8.77 left out every entry from v0.8.75 and v0.8.76. Not every
// build is tagged, and the notes took only the tagged block. A release covers every block since the
// previous tag.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/release_notes.dart';

const _changelog = '''
# 1. CHANGELOG.md

- [1.3. Implemented - chronological change history](#13-implemented---chronological-change-history)

### 1.2. WIP

- ID-100 CHG: not released, and not history either.

### 1.3. Implemented - chronological change history

2026-09-15 v0.8.79 build 449 - in progress

- CHG: still being built.

2026-09-14 v0.8.77 build 447 - the tagged one

- FIX: from 447.
- ADD: also 447, written second.

2026-09-13 v0.8.76 build 446 - untagged

```play
Play text from 446.
```
- CHG: from 446.

2026-09-13 v0.8.75 build 445 - untagged too

- CHG: from 445.

2026-09-12 v0.8.74 build 444 - the previous tag

```play
Play text from 444.
```
- CHG: from 444, already released.

2026-09-12 v0.8.73 build 443 - older still

- CHG: from 443.
''';

void main() {
  group('the previous tag', () {
    test('is the highest version tag below the one being released', () {
      expect(previousTagOf('v0.8.77', ['v0.7.12', 'v0.8.74', 'v0.8.70', 'v0.8.77', 'v0.8.80']), 'v0.8.74');
    });

    test('compares numbers, not strings', () {
      expect(previousTagOf('v0.8.10', ['v0.8.9', 'v0.8.09', 'v0.7.99']), anyOf('v0.8.9', 'v0.8.09'));
      expect(previousTagOf('v0.10.0', ['v0.9.0', 'v0.8.99']), 'v0.9.0');
    });

    test('is null when nothing is below it', () {
      expect(previousTagOf('v0.8.74', ['v0.8.74', 'v0.8.77']), isNull);
      expect(previousTagOf('not-a-version', ['v0.8.74']), isNull);
    });
  });

  group('the GitHub release body', () {
    // The bug itself.
    test('covers every block since the previous tag, not only the tagged one', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.77', tags: ['v0.8.74', 'v0.8.77']);
      expect(notes.blocks.map((b) => b.version), ['v0.8.77', 'v0.8.76', 'v0.8.75']);
      expect(notes.github, contains('from 447.'));
      expect(notes.github, contains('from 446.'));
      expect(notes.github, contains('from 445.'));
      expect(notes.github, isNot(contains('from 444')), reason: 'the previous release already said it');
      expect(notes.github, isNot(contains('still being built')), reason: 'a newer block is not part of this release');
      expect(notes.errors, isEmpty);
      expect(notes.warnings, isEmpty);
    });

    test('keeps each block under its own heading, newest first, in the order written', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.77', tags: ['v0.8.74']);
      final g = notes.github;
      expect(g.indexOf('v0.8.77 build 447'), lessThan(g.indexOf('v0.8.76 build 446')));
      expect(g.indexOf('v0.8.76 build 446'), lessThan(g.indexOf('v0.8.75 build 445')));
      expect(g.indexOf('FIX: from 447.'), lessThan(g.indexOf('ADD: also 447')), reason: 'not sorted');
      expect(g, startsWith('2026-09-14 v0.8.77 build 447 - the tagged one\n\n- FIX: from 447.'));
    });

    test('a release straight after the previous tag carries its own block only', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.74', tags: ['v0.8.73', 'v0.8.74']);
      expect(notes.blocks.map((b) => b.version), ['v0.8.74']);
    });

    test('leaves the ```play fence out of the GitHub body', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.77', tags: ['v0.8.74']);
      expect(notes.github, isNot(contains('Play text')));
      expect(notes.github, isNot(contains('```')));
    });

    // ID-1359: GitHub emails these notes to everyone who watches the repository.
    test('leaves a release plan out, whole, and keeps every work item and the store note', () {
      const plan = 'Release plan for build 447. It mends a picture.\n\n1. Andrew: decide.\n   - A. Is it so? Answer: yes\n   - Need, router: no. Answer: agreed\n'
          '   - Done\n2. Claude: build ID-7.\n   - Done\n';
      const note = '```play\n• Play text from 447.\n```\n\n';
      const header = '2026-09-14 v0.8.77 build 447 - the tagged one\n\n';
      ReleaseNotes notes(String before) => buildReleaseNotes(
          changelog: _changelog.replaceFirst(header, '$header$before'), targetTag: 'v0.8.77', tags: const ['v0.8.74', 'v0.8.77']);
      final without = notes(note);
      expect(without.github, contains('- FIX: from 447.'));
      for (final (what, end) in [('finished', '\nFinished 2026-09-15: as planned.\n\n'), ('with no last line', '\n')]) {
        final got = notes('$note$plan$end');
        expect(got.github, without.github, reason: what);
        expect(got.play, without.play, reason: what);
      }
    });

    test('with no earlier tag it carries the tagged block only, and says so', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.77', tags: ['v0.8.77']);
      expect(notes.blocks.map((b) => b.version), ['v0.8.77']);
      expect(notes.previousTag, isNull);
      expect(notes.warnings, contains(contains('no version tag below v0.8.77')));
    });

    test('a tag with no block is loud, not a bare "Release <tag>"', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.9.0', tags: ['v0.8.77']);
      expect(notes.github, contains('No CHANGELOG block was found for this tag'));
      expect(notes.warnings, contains('no CHANGELOG block found for v0.9.0'));
    });

    // The table of contents carries the heading's words higher up the file.
    test('ignores the history heading when it appears in the table of contents', () {
      final history = parseHistory(_changelog);
      expect(history.first.version, 'v0.8.79');
      expect(history.map((b) => b.header).join(), isNot(contains('ID-100')));
    });
  });

  group('the Google Play what\'s new', () {
    test('uses the tagged block\'s own fence when it has one', () {
      final changelog = _changelog.replaceFirst(
        '- FIX: from 447.',
        '```play\nThe whole release, summarised.\n```\n- FIX: from 447.',
      );
      final notes = buildReleaseNotes(changelog: changelog, targetTag: 'v0.8.77', tags: ['v0.8.74']);
      expect(notes.play, 'The whole release, summarised.');
    });

    test('otherwise takes the fences of the other blocks the release covers', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.77', tags: ['v0.8.74']);
      expect(notes.play, 'Play text from 446.');
      expect(notes.play, isNot(contains('444')), reason: 'the previous release already had that note');
    });

    test('with no fence anywhere, the changelog link and a warning', () {
      final notes = buildReleaseNotes(changelog: _changelog, targetTag: 'v0.8.75', tags: ['v0.8.74']);
      expect(notes.play, kPlayNoteFallback);
      expect(notes.warnings.single, contains('no ```play block'));
    });

    test('over 500 characters is an error, not a truncation', () {
      final long = 'x' * (kPlayNoteLimit + 1);
      final changelog = _changelog.replaceFirst('Play text from 446.', long);
      final notes = buildReleaseNotes(changelog: changelog, targetTag: 'v0.8.77', tags: ['v0.8.74']);
      expect(notes.errors.single, contains('${kPlayNoteLimit + 1} characters'));
    });

    test('counts characters, not UTF-16 units', () {
      final exactly = '🙂' * kPlayNoteLimit;
      final changelog = _changelog.replaceFirst('Play text from 446.', exactly);
      final notes = buildReleaseNotes(changelog: changelog, targetTag: 'v0.8.77', tags: ['v0.8.74']);
      expect(notes.errors, isEmpty);
    });
  });

  // The real file, the real case: v0.8.77 was tagged after v0.8.74.
  test('the real CHANGELOG: v0.8.77 carries 447, 446 and 445', () {
    final notes = buildReleaseNotes(
      changelog: File('CHANGELOG.md').readAsStringSync(),
      targetTag: 'v0.8.77',
      tags: ['v0.8.70', 'v0.8.74', 'v0.8.77'],
    );
    expect(notes.blocks.map((b) => b.version), ['v0.8.77', 'v0.8.76', 'v0.8.75']);
    expect(notes.errors, isEmpty);
  });

  // ID-1097: the Spanish listing showed the English note.
  group('the note in each listed language', () {
    String block(String fences) =>
        '## 1. Implemented - chronological change history\n\n2026-12-24 v0.8.77 build 447 - x\n\n$fences\n- ID-1 ADD: y.\n';
    ReleaseNotes build(String fences) =>
        buildReleaseNotes(changelog: block(fences), targetTag: 'v0.8.77', tags: const [], languages: const ['es']);

    test('is taken from its own fence, and kept out of the English note and the GitHub body', () {
      final notes = build('```play\nIn English.\n```\n\n```play-es\nEn castellano.\n```\n');
      expect(notes.errors, isEmpty);
      expect(notes.play, 'In English.');
      expect(notes.translated, {'es': 'En castellano.'});
      expect(notes.github, isNot(contains('castellano')));
    });

    test('missing or over 500 characters stops the release', () {
      expect(build('```play\nIn English.\n```\n').errors.single, contains('no ```play-es note'));
      expect(build('```play\nIn English.\n```\n```play-es\n${'a' * 501}\n```\n').errors.single, contains('501 characters'));
      expect(build('```play\nIn English.\n```\n```play-es\n${'a' * 500}\n```\n').errors, isEmpty);
    });

    test('the languages come from languages.json, English not being one of the others', () {
      final languages = storeLanguages(File(kLanguagesPath).readAsStringSync());
      expect([for (final l in languages) l.code], isNot(contains('en')));
      expect(languages.firstWhere((l) => l.code == 'es').playLocales, ['es-419', 'es-ES']);
    });

    // Before a commit, so a note is never first found missing at a tag.
    test('the newest CHANGELOG block has one in every language once it has its summary', () {
      final newest = parseHistory(File('CHANGELOG.md').readAsStringSync()).first;
      if (newest.header.endsWith(' - in progress')) return;
      for (final l in storeLanguages(File(kLanguagesPath).readAsStringSync())) {
        final note = (newest.translated[l.code] ?? const []).join('\n').trim();
        expect(note, isNotEmpty, reason: '${newest.version} has no ```play-${l.code} note');
        expect(note.runes.length, lessThanOrEqualTo(kPlayNoteLimit), reason: l.code);
      }
    });
  });

  // The Play note is written into play-store/, beside the listing text and screenshots, and release.yml
  // hands that folder to r0adkll/upload-google-play. The action keeps only the names its filter matches
  // (src/whatsnew.ts at the pinned commit), so the note must match and nothing else in the folder may.
  group('where the Play note goes', () {
    final folder = kPlayNotePath.substring(0, kPlayNotePath.lastIndexOf('/') + 1);
    final actionFilter = RegExp(r'whatsnew-((.*-.*)|(.*))\b');

    test("release.yml gives the upload action the note's own folder, and nothing names the old one", () {
      final workflow = File('.github/workflows/release.yml').readAsStringSync();
      // The job that uploads has no checkout (ID-921), so the notes travel with the bundle, under the names the action
      // reads, one for each listed language (ID-1097).
      expect(workflow, contains('cp github_release_notes.txt ${folder}whatsnew-* "\$RUNNER_TEMP/android/"'));
      expect(workflow, contains(r'whatsNewDirectory: ${{ runner.temp }}/android/'));
      expect(workflow, isNot(contains('distribution/')));
    });

    test('in that folder the action picks up the note, and only the note', () {
      final names = [for (final e in Directory(folder).listSync()) e.uri.pathSegments.where((s) => s.isNotEmpty).last];
      expect(names.where(actionFilter.hasMatch), [kPlayNotePath.substring(folder.length)]);
    });
  });
}
