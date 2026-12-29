// test/unit/action_cooldown_test.dart - a new version of a GitHub action waits a week before our workflows take it (ID-1330).
//
// Dependabot by its own setting, and scripts/pin-actions-latest.sh and .ps1 by the release's date. Both scripts are run on a
// workflow of made-up actions, with stand-ins for GitHub's answers and for git, so nothing here uses the network.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';

String _sha(int n) => '$n' * 40;

String _daysAgo(int days) => '${DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String().split('.').first}Z';

/// Each action: the version pinned, and its versions with the date GitHub gives, or null for one with no release there.
final Map<String, (String, Map<String, String?>)> _actions = {
  'made/weekly': ('v1.0.0', {'v1.0.0': _daysAgo(90), 'v1.1.0': _daysAgo(8), 'v1.2.0': _daysAgo(6)}),
  'made/young': ('v2.0.0', {'v1.9.0': _daysAgo(40), 'v2.0.0': _daysAgo(1)}),
  'made/undated': ('v1.0.0', {'v1.0.0': _daysAgo(90), 'v1.1.0': null}),
  'made/garbled': ('v1.0.0', {'v1.0.0': _daysAgo(90), 'v1.1.0': 'last year'}),
};

/// What each should be pinned to afterwards.
const Map<String, String> _want = {'made/weekly': 'v1.1.0', 'made/young': 'v2.0.0', 'made/undated': 'v1.0.0', 'made/garbled': 'v1.0.0'};

void main() {
  late Directory dir;
  late String workflow;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cooldown');
    void put(String name, String text) => File('${dir.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    final uses = StringBuffer('steps:\n');
    for (final MapEntry(key: repo, value: (pinned, versions)) in _actions.entries) {
      final file = repo.replaceAll('/', '_'), names = versions.keys.toList();
      uses.write('  - uses: $repo@${_sha(names.indexOf(pinned) + 1)} # $pinned\n');
      put('stub/git_$file.git', [for (final (i, v) in names.indexed) '${_sha(i + 1)}\trefs/tags/$v\n'].join());
      put('stub/repos_${file}_tags', jsonEncode([for (final v in names) {'name': v}]));
      for (final (i, v) in names.indexed) {
        put('stub/repos_${file}_commits_$v', jsonEncode({'sha': _sha(i + 1)}));
        if (versions[v] != null) put('stub/repos_${file}_releases_tags_$v', jsonEncode({'tag_name': v, 'published_at': versions[v]}));
      }
    }
    put('.github/workflows/w.yml', '$uses');
    // A choice made before the wait existed is in the cache, and isn't used.
    put('.github/pin-cache.json', jsonEncode({'made/weekly': {'latestTag': 'v1.2.0', 'lastChecked': _daysAgo(0)}}));
    put('stub/curl', r'''#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift ;; https://*) url=$1 ;; esac; shift; done
f=$(printf '%s' "${url#https://api.github.com/}" | sed 's/?.*//; s|/|_|g')
if [ -f "$(dirname "$0")/$f" ]; then cat "$(dirname "$0")/$f" > "$out"; printf 200; else printf 404; fi
''');
    put('stub/git', r'''#!/bin/sh
cat "$(dirname "$0")/git_$(printf '%s' "${3#https://github.com/}" | sed 's|/|_|g')"
''');
    put('stub/git.cmd', '@echo off\r\nset "u=%~3"\r\nset "u=%u:https://github.com/=%"\r\nset "u=%u:/=_%"\r\ntype "%~dp0git_%u%"\r\n');
    final root = Directory.current.path;
    put('run.sh', 'GITHUB_TOKEN= exec bash "${scriptPath('$root/scripts/pin-actions-latest.sh')}"\n');
    put('run.ps1', r'''$env:GITHUB_TOKEN = ''
function Invoke-RestMethod {
    [CmdletBinding()] param($Uri, $Headers, $Method, $TimeoutSec)
    $f = Join-Path $PSScriptRoot 'stub' (($Uri -replace '^https://api.github.com/' -replace '\?.*') -replace '/', '_')
    if (-not (Test-Path $f)) { throw 'no such page' }
    Write-Output -NoEnumerate (Get-Content $f -Raw | ConvertFrom-Json -NoEnumerate)
}
'''
        '. "$root/scripts/pin-actions-latest.ps1"\n');
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', '${dir.path}/stub/curl', '${dir.path}/stub/git']);
    workflow = '${dir.path}/.github/workflows/w.yml';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, String> path() => {'PATH': '${dir.path}${Platform.pathSeparator}stub${Platform.isWindows ? ';' : ':'}${Platform.environment['PATH']}'};

  void check(ProcessResult r) {
    final said = '${r.stdout}${r.stderr}';
    expect(r.exitCode, 0, reason: said);
    final now = {
      for (final m in RegExp(r'uses: (\S+)@(\d)\d{39} # (\S+)').allMatches(File(workflow).readAsStringSync()))
        m[1]!: (m[3]!, _actions[m[1]]!.$2.keys.elementAt(int.parse(m[2]!) - 1)),
    };
    expect(now, {for (final e in _want.entries) e.key: (e.value, e.value)}, reason: 'the version named and the commit pinned\n$said');
    expect(said, contains('waits for its 7 days: v1.2.0 (6d old)'));
    expect('waits for its 7 days: v1.1.0 (age not known)'.allMatches(said), hasLength(2), reason: said);
  }

  test('pin-actions-latest.sh takes the newest version that is a week old, and none whose age it can\'t read', () {
    check(runScript(['run.sh'], workingDirectory: dir.path, environment: path()));
  }, skip: scriptToolsPresent(const ['bash', 'jq', 'git']) ? null : 'no bash with jq and git');

  final pwsh = _hasPwsh();
  test('pin-actions-latest.ps1 does the same', () {
    check(Process.runSync('pwsh', ['-NoProfile', '-File', '${dir.path}/run.ps1'], workingDirectory: dir.path, environment: path(), stdoutEncoding: utf8));
  }, skip: pwsh ? null : 'no PowerShell 7');

  test('Dependabot waits a week in every block', () {
    final config = File('.github/dependabot.yml').readAsStringSync();
    final blocks = RegExp(r'^\s+- package-ecosystem:', multiLine: true).allMatches(config).length;
    expect(blocks, greaterThan(0));
    expect(RegExp(r'^    cooldown:\n      default-days: 7$', multiLine: true).allMatches(config.replaceAll('\r\n', '\n')), hasLength(blocks));
  });
}

bool _hasPwsh() {
  try {
    return Process.runSync('pwsh', ['-NoProfile', '-Command', 'exit 0']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
