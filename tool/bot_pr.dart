// tool/bot_pr.dart - the title and body of each pull request the weekly updates workflow opens (ID-828).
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
// Run by .github/workflows/weekly_updates.yml, one of:
//   dart run tool/bot_pr.dart flutter --pinned 3.50.1 --latest 3.50.2 --checks "analyze=success;tests=success" [--replaces "97"]
//   dart run tool/bot_pr.dart packages --upgrade upgrade.txt --pubspec pubspec.yaml --lockfiles-changed true --checks "..."
//   dart run tool/bot_pr.dart android --tools android_tools.json --checks "..." [--replaces "97"]
//   dart run tool/bot_pr.dart helpers --helpers helpers.json --checks "..." [--replaces "102"]
// Each writes title.txt and body.md.
//
// Every body reads the same way, for someone deciding whether to merge: what it does, a table of what changed,
// how this run checked it, what to look at, what to do before merging and before the next release, and the PR it
// replaces. They used to open with the workflow's reasoning and work-item numbers and put the action last, and the
// packages one pasted `flutter pub outdated` whole (Andrew, 2026-12-11: "hard to understand").

import 'dart:convert';
import 'dart:io';

import 'android_tools.dart';

/// One check this run made, as `name=outcome` from the workflow, the outcome being a step's.
class Check {
  const Check(this.name, this.outcome);
  final String name, outcome;
  bool get passed => outcome == 'success';
}

/// `analyze=success;tests=failure` as checks, in that order.
List<Check> parseChecks(String raw) => [
      for (final part in raw.split(';'))
        if (part.contains('=')) Check(part.substring(0, part.indexOf('=')).trim(), part.substring(part.indexOf('=') + 1).trim()),
    ];

/// The title and body of one pull request.
class BotPr {
  const BotPr(this.title, this.body);
  final String title, body;
}

/// How far [from] to [to] moves, by Dart's rules for what may break: below 1.0.0 a minor move may, so it counts as major.
String bumpKind(String from, String to) {
  List<int> parts(String v) => [for (final p in v.split(RegExp('[+-]')).first.split('.')) int.tryParse(p) ?? 0];
  final a = parts(from), b = parts(to);
  while (a.length < 3) {
    a.add(0);
  }
  while (b.length < 3) {
    b.add(0);
  }
  if (a[0] != b[0] || (a[0] == 0 && a[1] != b[1])) return 'major';
  if (a[1] != b[1]) return 'minor';
  return 'patch';
}

String _checksLine(List<Check> checks) =>
    '**Checked in this run:** ${checks.map((c) => '${c.name} ${c.passed ? '✅' : '❌'}').join(' · ')}';

List<String> _failures(List<Check> checks) => [
      if (checks.any((c) => !c.passed))
        'Something failed, so this PR is a draft: ${[for (final c in checks) if (!c.passed) '${c.name} (${c.outcome})'].join(', ')}. '
            "The run's log on the Checks tab says why.",
    ];

List<String> _replaces(List<int> replaces) => [
      if (replaces.isNotEmpty) '**Replaces** ${replaces.map((n) => '#$n').join(', ')}, now closed.',
    ];

const String _footer = "<sub>Opened by the weekly updates workflow. CI doesn't run on PRs into `dev`, so the checks above "
    'are the only ones until the release PR into `main`.</sub>';

const String _releaseBundle = 'nothing extra to run. The release pull request into `main` builds the release bundle, the check '
    "a debug build can't make, so merge it only with that job passed.";

/// `a`, `a and b`, `a, b and c`.
String _list(List<String> items) =>
    items.length < 2 ? items.join() : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

String _join(List<String> blocks) => '${blocks.where((b) => b.isNotEmpty).join('\n\n')}\n';

/// Flutter, from the pin to the newest stable.
BotPr flutterPr({required String pinned, required String latest, required List<Check> checks, List<int> replaces = const []}) {
  final kind = bumpKind(pinned, latest);
  final notes = kind == 'patch'
      ? "Flutter's list of fixes in each patch release: https://github.com/flutter/flutter/blob/stable/CHANGELOG.md"
      : "Flutter's release notes, for anything that breaks: https://docs.flutter.dev/release/release-notes";
  return BotPr('Weekly Flutter: $pinned → $latest ($kind)', _join([
    '**What this does:** moves the Flutter version every build uses from $pinned to $latest, a $kind release. '
        'No app code changes.',
    '| | Now | This PR |\n| --- | --- | --- |\n| Flutter | $pinned | $latest |',
    _checksLine(checks),
    ..._failures(checks),
    '**Before you merge:**\n'
        '1. On your PC, run `flutter upgrade`, so `scripts/build.ps1` stops warning.\n'
        '2. Skim $notes\n'
        '3. Add a CHANGELOG item to the open build.',
    '**Before the next release:** $_releaseBundle',
    ..._replaces(replaces),
    _footer,
  ]));
}

/// The Android build tools, from [tools] as `android_tools.dart --check` wrote them.
BotPr androidPr({required List<ToolMove> tools, required String flutter, required List<Check> checks, List<int> replaces = const []}) {
  final moved = [for (final t in tools) if (t.moves) t];
  final past = [for (final t in tools) if (t.pastLimit) t];
  final held = [for (final t in tools) if (t.held) t];
  String row(ToolMove t) {
    final to = t.moves ? '**${t.latest}**' : '${t.current} (${t.held ? 'held' : 'latest'})';
    return '| ${t.name} | ${t.current} | $to | ${t.limit ?? "couldn't be read"} |';
  }
  return BotPr('Weekly Android build tools: ${moved.map((t) => '${t.name} ${t.latest}').join(', ')}', _join([
    '**What this does:** updates the tools that build the Android app to their latest releases, with the Gradle '
        'lockfiles and the licence notices regenerated to match. No app code changes.',
    '| Tool | Now | This PR | Flutter $flutter tested up to |\n| --- | --- | --- | --- |\n${tools.map(row).join('\n')}',
    _checksLine(checks),
    ..._failures(checks),
    if (past.isNotEmpty)
      '**Worth knowing:** ${_list([for (final t in past) t.name])} ${past.length == 1 ? 'is' : 'are'} newer than Flutter '
          "$flutter has been tested with. The app has been built past Flutter's limits since October 2026; this run's checks "
          'are the evidence it still builds.',
    for (final t in held)
      '**Held back:** ${t.name} ${t.newest} is out, but the CodeQL security check builds with ${t.name} up to '
          "${t.ceiling} only, and a newer one fails the release's CodeQL check after this PR's own checks pass. "
          'This PR takes ${t.target}, and a later week moves on when CodeQL supports more.',
    '**Before you merge:** add a CHANGELOG item to the open build.',
    '**Before the next release:** $_releaseBundle',
    ..._replaces(replaces),
    _footer,
  ]));
}

/// One package `flutter pub upgrade` moved, added, removed, or left behind with a newer version out.
class PackageMove {
  const PackageMove(this.name, this.from, this.to, this.available);
  final String name;

  /// Null for a package the upgrade added.
  final String? from;

  /// Null for a package the upgrade removed.
  final String? to;

  /// A newer version pubspec.yaml's constraints don't allow, or null.
  final String? available;

  bool get changed => from != to;
}

/// The package lines of `flutter pub upgrade`'s output: `> name new (was old)`, `+ name new`, `- name old`, and
/// `  name version (newer available)` for one that didn't move.
List<PackageMove> parseUpgrade(String output) {
  final re = RegExp(r'^([>+*\- ]) (\S+) (\S+)(?: \(was ([^)]+)\))?(?: \((\S+) available\))?\s*$');
  final out = <PackageMove>[];
  for (final line in const LineSplitter().convert(output)) {
    final m = re.firstMatch(line);
    if (m == null || m.group(2)!.contains(':')) continue;
    final mark = m.group(1)!, version = m.group(3)!;
    switch (mark) {
      case '+':
        out.add(PackageMove(m.group(2)!, null, version, m.group(5)));
      case '-':
        out.add(PackageMove(m.group(2)!, version, null, null));
      case ' ':
        if (m.group(5) != null) out.add(PackageMove(m.group(2)!, version, version, m.group(5)));
      default:
        out.add(PackageMove(m.group(2)!, m.group(4) ?? version, version, m.group(5)));
    }
  }
  return out;
}

/// Who uses each package pubspec.yaml names: `the app` for dependencies, `dev tools` for dev_dependencies.
Map<String, String> packageUsers(String pubspec) {
  final out = <String, String>{};
  String? section;
  for (final line in const LineSplitter().convert(pubspec)) {
    final top = RegExp(r'^([a-z_]+):').firstMatch(line);
    if (top != null) {
      section = {'dependencies': 'the app', 'dev_dependencies': 'dev tools'}[top.group(1)];
      continue;
    }
    final key = RegExp(r'^  ([a-z0-9_]+):').firstMatch(line);
    if (section != null && key != null) out[key.group(1)!] = section;
  }
  return out;
}

/// What the packages the app ships do, from BUILDING.md section 3, for the line that says what to look at.
const Map<String, String> kPackageRoles = {
  'dartssh2': 'the SSH library every router call goes through',
  'flutter_secure_storage': "the widget's key and the router login name",
  'home_widget': 'the home screen widget',
  'http': 'the calls to PIA',
  'package_info_plus': 'the version ABOUT shows',
  'path_provider': 'where a config is saved',
  'pinenacl': "the widget's SSH key",
  'purchases_flutter': 'the one-time purchase, through RevenueCat',
  'share_plus': 'sharing a config file',
  'url_launcher': 'links out of the app',
  'workmanager': "the widget's background refresh",
  'x25519': 'WireGuard keys',
};

/// This week's packages, from `flutter pub upgrade`'s [upgrade] output and [pubspec].
BotPr packagesPr({required String upgrade, required String pubspec, required bool lockfilesChanged, required List<Check> checks}) {
  final users = packageUsers(pubspec);
  final moves = parseUpgrade(upgrade);
  const order = ['the app', 'dev tools', 'indirect'];
  String user(PackageMove p) => users[p.name] ?? 'indirect';
  final changed = [for (final p in moves) if (p.changed) p]
    ..sort((a, b) {
      final byUser = order.indexOf(user(a)).compareTo(order.indexOf(user(b)));
      return byUser != 0 ? byUser : a.name.compareTo(b.name);
    });
  final heldBack = [for (final p in moves) if (p.available != null && users.containsKey(p.name)) p];
  final appMoves = [for (final p in changed) if (user(p) == 'the app') p];

  String kind(PackageMove p) => p.from == null ? 'added' : p.to == null ? 'removed' : bumpKind(p.from!, p.to!);
  String row(PackageMove p) => '| ${p.name} | ${p.from ?? '-'} | ${p.to ?? '-'} | ${kind(p)} | ${user(p)} |';
  String role(PackageMove p) => kPackageRoles[p.name] == null ? '' : ', ${kPackageRoles[p.name]}';

  final title = changed.isEmpty
      ? 'Weekly packages: Android libraries only'
      : 'Weekly packages: ${changed.length} updated${heldBack.isEmpty ? '' : ', ${heldBack.length} held back'}';
  return BotPr(title, _join([
    "**What this does:** updates packages within the versions pubspec.yaml allows${lockfilesChanged ? ', and the Android '
        "libraries in the Gradle lockfiles" : ''}, with the licence notices regenerated to match. No app code changes.",
    if (changed.isEmpty)
      'No Dart package moved; only the Android libraries in the lockfiles did.'
    else
      '| Package | Now | This PR | Kind | Used by |\n| --- | --- | --- | --- | --- |\n${changed.map(row).join('\n')}',
    _checksLine(checks),
    ..._failures(checks),
    if (appMoves.isNotEmpty)
      '**Worth a look:** packages the app ships changed: '
          '${appMoves.map((p) => '${p.name} ${p.from ?? ''} → ${p.to ?? 'removed'} (${kind(p)}${role(p)})').join('; ')}.',
    if (heldBack.isNotEmpty)
      '**Held back:** ${heldBack.map((p) => '${p.name} ${p.available} is out (${bumpKind(p.to ?? p.from!, p.available!)})').join('; ')}. '
          "pubspec.yaml's constraints don't allow ${heldBack.length == 1 ? 'it' : 'them'}, so moving is a decision for "
          'you, not this PR.',
    '**Before you merge:**\n'
        '1. Add a CHANGELOG item to the open build.'
        '${appMoves.isEmpty ? '' : '\n2. Open the app on the emulator and connect to the router, since packages the app ships changed.'
            '\n3. Run the iPhone tests on the MacBook, `sh scripts/ios-tests.sh`: no check on GitHub does.'}',
    'Gradle, the Android Gradle plugin and Kotlin come in their own PR.',
    _footer,
  ]));
}

/// The router helpers, from helpers.json as `tool/helper_pins.dart --check` wrote it (ID-834): each with its pinned version,
/// its latest release, and the release's page.
BotPr helpersPr({required List<Map<String, dynamic>> helpers, required List<Check> checks, List<int> replaces = const []}) {
  final moved = [for (final h in helpers) if (h['current'] != h['latest']) h];
  String row(Map<String, dynamic> h) =>
      '| ${h['name']} | ${h['current']} | ${h['current'] == h['latest'] ? '${h['current']} (latest)' : '**${h['latest']}**'} | ${h['notes']} |';
  return BotPr('Weekly router helpers: ${moved.map((h) => '${h['name']} ${h['latest']}').join(', ')}', _join([
    '**What this does:** moves the programs the app installs on routers with stock firmware to their latest releases: jq, '
        "which the watchdog uses to read PIA's server list, and mailsend-go, which sends its emails. Once this is released, "
        'a router with an older one is offered this one, in the same dialog, checked against the hash pinned here. '
        "Merlin ships its own jq and doesn't use mailsend-go.",
    '| Helper | Now | This PR | Release notes |\n| --- | --- | --- | --- |\n${helpers.map(row).join('\n')}',
    _checksLine(checks),
    ..._failures(checks),
    '**Before you merge:**\n'
        '1. Read the release notes; a security fix belongs in the Play note, as it tells stock users why they are asked to update.\n'
        '2. Add a CHANGELOG item to the open build.',
    '**After it is released:** on a stock router, open WATCHDOG, accept the update, and send a test email.',
    ..._replaces(replaces),
    _footer,
  ]));
}

String _arg(List<String> args, String name, {String? fallback}) {
  final i = args.indexOf(name);
  if (i >= 0 && i + 1 < args.length) return args[i + 1];
  if (fallback != null) return fallback;
  stderr.writeln('missing $name');
  exit(64);
}

List<int> _numbers(String raw) => [for (final n in raw.split(RegExp(r'[\s,]+'))) if (int.tryParse(n) != null) int.parse(n)];

/// The tools as `android_tools.dart --check` wrote them to android_tools.json.
List<ToolMove> readTools(String json) => [
      for (final t in (jsonDecode(json) as Map<String, dynamic>)['tools'] as List)
        ToolMove(t['name'] as String, t['current'] as String, t['latest'] as String, t['limit'] as String?,
            newest: t['newest'] as String?, ceiling: t['ceiling'] as String?),
    ];

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: flutter | packages | android, with their options (see the header)');
    exit(64);
  }
  final checks = parseChecks(_arg(args, '--checks'));
  final replaces = _numbers(_arg(args, '--replaces', fallback: ''));
  final BotPr pr;
  switch (args.first) {
    case 'flutter':
      pr = flutterPr(pinned: _arg(args, '--pinned'), latest: _arg(args, '--latest'), checks: checks, replaces: replaces);
    case 'packages':
      pr = packagesPr(
        upgrade: File(_arg(args, '--upgrade')).readAsStringSync(),
        pubspec: File(_arg(args, '--pubspec')).readAsStringSync(),
        lockfilesChanged: _arg(args, '--lockfiles-changed') == 'true',
        checks: checks,
      );
    case 'android':
      final json = File(_arg(args, '--tools')).readAsStringSync();
      pr = androidPr(
          tools: readTools(json),
          flutter: (jsonDecode(json) as Map<String, dynamic>)['flutter'] as String,
          checks: checks,
          replaces: replaces);
    case 'helpers':
      final json = jsonDecode(File(_arg(args, '--helpers')).readAsStringSync()) as Map<String, dynamic>;
      pr = helpersPr(helpers: (json['helpers'] as List).cast<Map<String, dynamic>>(), checks: checks, replaces: replaces);
    default:
      stderr.writeln('unknown kind: ${args.first}');
      exit(64);
  }
  File('title.txt').writeAsStringSync(pr.title);
  File('body.md').writeAsStringSync(pr.body);
  stdout.writeln(pr.title);
  stdout.writeln(pr.body);
}
