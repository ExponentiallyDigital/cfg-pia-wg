// test/unit/security_workflows_test.dart - what the security scanners are pointed at (ID-1012 to ID-1015).
//
// A scanner given nothing to read passes, so a wrong path looks the same as a clean result. MobSF was given the built APK, which it
// can't read, and reported no findings from the day it was added.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final quality = File('.github/workflows/quality_and_security.yml').readAsStringSync().replaceAll('\r\n', '\n');

  /// The text of job [name]: from its key to the next job's, or the end.
  String job(String name) {
    final start = quality.indexOf('\n  $name:\n');
    expect(start, greaterThan(0), reason: 'job $name');
    final rest = quality.substring(start + 1);
    final next = RegExp(r'\n  [a-z0-9-]+:\n').firstMatch(rest);
    return next == null ? rest : rest.substring(0, next.start);
  }

  test('mobsfscan is given the source folders it can read, and a crash is not swallowed (ID-1012)', () {
    final args = RegExp(r'args: "(.*)"').firstMatch(job('security'))!.group(1)!.split(' ');
    expect(args.take(2), ['android', 'ios']);
    for (final dir in args.take(2)) {
      final source = Directory(dir).listSync(recursive: true).where((f) => f.path.endsWith('.kt') || f.path.endsWith('.swift'));
      expect(source, isNotEmpty, reason: '$dir holds source it reads');
    }
    expect(args, contains('--no-fail'), reason: 'findings are read in the Security tab and do not fail the job');
    expect(args, isNot(contains('||')), reason: '|| true would hide a scan that did not run');
  });

  test('the local mobsfscan script runs the version CI runs, over the same folders (ID-1029)', () {
    final script = File('scripts/mobsfscan.sh').readAsStringSync();
    final pinned = RegExp(r'uses: MobSF/mobsfscan@[0-9a-f]{40} # ([0-9.]+)').firstMatch(job('security'))!.group(1);
    expect(script, contains('\nversion=$pinned\n'));
    expect(script, contains('android ios --config .mobsf'));
  });

  test('CodeQL analyses the Python release scripts as well (ID-1013)', () {
    expect(job('codeql'), contains('- language: python\n            build-mode: none\n'));
  });

  test('zizmor checks the workflows, holding no more than it needs (ID-1014)', () {
    final z = job('zizmor');
    expect(z, contains(RegExp(r'uses: zizmorcore/zizmor-action@[0-9a-f]{40} ')));
    expect(z, contains('persist-credentials: false'));
    expect(z, contains('contents: read'));
    expect(z, isNot(contains('contents: write')));
  });

  test('Scorecard runs on main and publishes its score, which the README badge reads (ID-1015, ID-1038)', () {
    final s = File('.github/workflows/scorecard.yml').readAsStringSync();
    expect(s, contains(RegExp(r'uses: ossf/scorecard-action@[0-9a-f]{40} ')));
    expect(s, contains('publish_results: true'));
    // The action signs what it publishes with GitHub's token, and its API refuses a job that runs commands of its own.
    expect(s, contains('id-token: write'));
    expect(s, isNot(contains(RegExp(r'^\s*(- )?run:', multiLine: true))));
    expect(File('README.md').readAsStringSync(),
        contains('https://api.scorecard.dev/projects/github.com/ExponentiallyDigital/cfg-pia-wg/badge'));
  });

  String workflow(File file) => file.readAsStringSync().replaceAll('\r\n', '\n');
  final workflows = Directory('.github/workflows').listSync().whereType<File>().toList();

  test('no workflow grants a write to every job: each job that writes asks for it (ID-1023)', () {
    for (final file in workflows) {
      final text = workflow(file);
      final top = RegExp(r'^permissions:(.*)\n((?:  .*\n)*)', multiLine: true).firstMatch(text);
      expect(top, isNotNull, reason: '${file.path} states its permissions');
      expect('${top!.group(1)}\n${top.group(2)}', isNot(contains(RegExp(r':\s*write'))), reason: file.path);
      expect(top.group(1), isNot(contains('write-all')), reason: file.path);
    }
  });

  test('no checkout in the checks or the release leaves the token behind (ID-1022)', () {
    for (final name in ['quality_and_security.yml', 'release.yml']) {
      final text = workflow(File('.github/workflows/$name'));
      expect('persist-credentials: false'.allMatches(text).length, 'uses: actions/checkout@'.allMatches(text).length, reason: name);
    }
  });

  test('a release carries the signed provenance of its files (ID-1024)', () {
    final release = workflow(File('.github/workflows/release.yml'));
    expect(release, contains(r'BUNDLE: ${{ steps.attest.outputs.bundle-path }}'));
    // Made by the copy step and listed among the release's files.
    expect('_provenance.intoto.jsonl'.allMatches(release).length, 2);
    for (final file in ['_google-play-store.aab', '_sbom.spdx.json', '_dart-licenses.json']) {
      final subjects = RegExp(r'subject-path: \|\n((?:            .*\n)+)').firstMatch(release)!.group(1);
      expect(subjects, contains(file));
    }
  });
}
