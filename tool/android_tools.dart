// tool/android_tools.dart - Gradle, the Android Gradle plugin and Kotlin: what's pinned, what's out,
// and what the pinned Flutter knows (ID-576).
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
// Run by weekly_updates.yml:
//   `dart run tool/android_tools.dart --check --gradle-json F --agp-xml F --kotlin-xml F --codeql-rst F --flutter-utils F`
//       writes changed=, gradle=, agp=, kotlin= and codeql= to $GITHUB_OUTPUT, and what it found to android_tools.json,
//       which tool/bot_pr.dart writes the PR from (ID-828)
//   `dart run tool/android_tools.dart --set --gradle V --gradle-sha S --agp V --kotlin V --codeql-kotlin-max V`
//       moves the three in android/gradle/wrapper/gradle-wrapper.properties and android/settings.gradle.kts, and
//       kCodeqlKotlinMax here
//
// Each moves to its latest release, Kotlin to its latest that the CodeQL security check supports (ID-842). Dependabot
// can't, as it can't rewrite the STRICT lockfiles (ID-411).
// The pinned Flutter's own known limits (flutter_tools' gradle_utils.dart) are reported, not obeyed:
// the project ran past them from ID-479 on with every build and release passing, so the job's analyze,
// tests and debug build are the gate, and the release pull request, which builds a release bundle, the check a debug build can't make
// (Andrew's decision, 2026-11-14).

import 'dart:convert';
import 'dart:io';

import 'flutter_pin.dart' show checkedVersion;
import 'patient_save.dart';

const String kWrapperPath = 'android/gradle/wrapper/gradle-wrapper.properties';
const String kSettingsPath = 'android/settings.gradle.kts';
const String kAgpId = 'com.android.application';
const String kKotlinId = 'org.jetbrains.kotlin.android';
const String kSelfPath = 'tool/android_tools.dart';

/// The Gradle version in the wrapper's distribution URL.
String? gradleVersion(String props) => RegExp(r'gradle-([0-9.]+)-(?:all|bin)\.zip').firstMatch(props)?.group(1);

/// The version of the plugin [id] in settings.gradle.kts.
String? pluginVersion(String settings, String id) =>
    RegExp('id\\("${RegExp.escape(id)}"\\) version "([^"]+)"').firstMatch(settings)?.group(1);

/// [props] with Gradle moved to [version] and its checksum to [sha256]. Throws on a checksum that
/// isn't one: services.gradle.org answers it with a 301, whose HTML page is what a fetch that
/// doesn't follow redirects gets (found rehearsing the job, 2026-11-14).
String withGradle(String props, String version, String sha256) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)) {
    throw ArgumentError.value(sha256.length > 40 ? '${sha256.substring(0, 40)}...' : sha256, 'sha256', 'not a SHA-256');
  }
  return props
      .replaceFirstMapped(RegExp(r'gradle-[0-9.]+-(all|bin)\.zip'), (m) => 'gradle-$version-${m.group(1)}.zip')
      .replaceFirst(RegExp(r'^distributionSha256Sum=.*$', multiLine: true), 'distributionSha256Sum=$sha256');
}

/// [settings] with the plugin [id] moved to [version].
String withPlugin(String settings, String id, String version) =>
    settings.replaceFirst(RegExp('(id\\("${RegExp.escape(id)}"\\) version ")[^"]+(")'), 'id("$id") version "$version"');

/// A `const name = 'x';` in flutter_tools' gradle_utils.dart, or null.
String? flutterLimit(String gradleUtils, String name) =>
    RegExp("const (?:String )?${RegExp.escape(name)} = '([^']+)';").firstMatch(gradleUtils)?.group(1);

/// Compares dotted versions number by number, a missing part counting as 0 (9.2 is 9.2.0).
int compareVersions(String a, String b) {
  final x = a.split('.').map((p) => int.tryParse(p) ?? 0).toList(), y = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// The highest release in a Maven metadata file: numbers only, so no alpha, beta, RC or milestone. With [atMost], the
/// highest at or below it.
String? latestRelease(String mavenXml, {String? atMost}) {
  final versions = [
    for (final m in RegExp(r'<version>([0-9]+(?:\.[0-9]+)+)</version>').allMatches(mavenXml))
      if (atMost == null || compareVersions(m.group(1)!, atMost) <= 0) m.group(1)!,
  ]..sort(compareVersions);
  return versions.isEmpty ? null : versions.last;
}

/// The newest Kotlin CodeQL's supported-compilers list (`supported-versions-compilers.rst`) names, or null when the
/// list doesn't say. Its row reads `Kotlin 1.8.0 to 2.4.2\ *x*`, where the `x` is any last digit, so that is 2.4.29.
String? codeqlKotlinMax(String rst) {
  final m = RegExp(r'Kotlin [0-9.]+ to ([0-9]+\.[0-9]+\.[0-9]*)(\\ \*x\*)?"').firstMatch(rst);
  if (m == null) return null;
  return m.group(2) == null ? m.group(1) : '${m.group(1)}9';
}

/// [source], this file's text, with [kCodeqlKotlinMax] moved to [version], so the PR that moves Kotlin past the old
/// limit moves the limit the tests hold it to as well. Only a line that starts with the declaration: this function's
/// own text holds it too, inside quotes.
String withCodeqlMax(String source, String version) => source.replaceFirst(
    RegExp(r"^const String kCodeqlKotlinMax = '[^']+';$", multiLine: true), "const String kCodeqlKotlinMax = '$version';");

/// Gradle's current release from services.gradle.org/versions/current. Throws when what it names is not a version (ID-923).
String? latestGradle(String json) => checkedVersion('Gradle', (jsonDecode(json) as Map<String, dynamic>)['version'] as String?);

/// The newest Kotlin the CodeQL security check builds with, from CodeQL's supported compilers (github/codeql,
/// docs/codeql/reusables/supported-versions-compilers.rst). On 2.5.0 its java-kotlin build failed with "Kotlin version
/// 2.5.0 is too recent" and stopped build 607's release (ID-841, ID-843). The weekly job reads the list and holds Kotlin
/// to it, and its PR moves this when the list moves (ID-842); when the list can't be read, this is the limit.
const String kCodeqlKotlinMax = '2.4.29';

/// The URL of CodeQL's supported-compilers list, as the latest CodeQL release has it.
const String kCodeqlCompilersUrl =
    'https://raw.githubusercontent.com/github/codeql/codeql-cli/latest/docs/codeql/reusables/supported-versions-compilers.rst';

/// One tool: where it is, where it could go, and what the pinned Flutter knows.
class ToolMove {
  const ToolMove(this.name, this.current, this.latest, this.limit, {this.newest, this.ceiling});
  final String name, current, latest;

  /// The pinned Flutter's highest known version, or null when it couldn't be read.
  final String? limit;

  /// When [latest] is held below the newest release: that release, and the limit that holds it (Kotlin, by CodeQL).
  final String? newest, ceiling;

  bool get moves => compareVersions(latest, current) > 0;
  String get target => moves ? latest : current;
  bool get pastLimit => limit != null && compareVersions(target, limit!) > 0;
  bool get held => newest != null && compareVersions(newest!, latest) > 0;

  Map<String, Object?> toJson() => {
        'name': name,
        'current': current,
        'latest': latest,
        'limit': limit,
        if (newest != null) 'newest': newest,
        if (ceiling != null) 'ceiling': ceiling,
      };
}

/// What `--check` found, for `tool/bot_pr.dart android` to write the PR from (ID-828): each tool, and the pinned Flutter
/// whose known limits (flutter_tools' `gradle_utils.dart`) they are measured against.
String toolsJson(List<ToolMove> tools, String flutter) =>
    const JsonEncoder.withIndent('  ').convert({'flutter': flutter, 'tools': [for (final t in tools) t.toJson()]});

String _arg(List<String> args, String name) {
  final i = args.indexOf(name);
  if (i < 0 || i + 1 >= args.length) {
    stderr.writeln('missing $name');
    exit(64);
  }
  return args[i + 1];
}

Future<void> main(List<String> args) async {
  final props = File(kWrapperPath).readAsStringSync(), settings = File(kSettingsPath).readAsStringSync();
  if (args.contains('--set')) {
    savePatiently(File(kWrapperPath), withGradle(props, _arg(args, '--gradle'), _arg(args, '--gradle-sha')));
    savePatiently(File(kSettingsPath),
        withPlugin(withPlugin(settings, kAgpId, _arg(args, '--agp')), kKotlinId, _arg(args, '--kotlin')));
    final self = File(kSelfPath);
    savePatiently(self, withCodeqlMax(self.readAsStringSync(), _arg(args, '--codeql-kotlin-max')));
    return;
  }
  if (!args.contains('--check')) {
    stderr.writeln('usage: --check --gradle-json F --agp-xml F --kotlin-xml F --codeql-rst F --flutter-utils F --flutter V | '
        '--set --gradle V --gradle-sha S --agp V --kotlin V --codeql-kotlin-max V');
    exit(64);
  }
  final utilsFile = File(_arg(args, '--flutter-utils'));
  final utils = utilsFile.existsSync() ? utilsFile.readAsStringSync() : '';
  final rstFile = File(_arg(args, '--codeql-rst'));
  final readCeiling = rstFile.existsSync() ? codeqlKotlinMax(rstFile.readAsStringSync()) : null;
  if (readCeiling == null) stderr.writeln("CodeQL's supported-compilers list couldn't be read; Kotlin held to $kCodeqlKotlinMax");
  final ceiling = readCeiling ?? kCodeqlKotlinMax;
  final kotlinXml = File(_arg(args, '--kotlin-xml')).readAsStringSync();
  final latest = [
    latestGradle(File(_arg(args, '--gradle-json')).readAsStringSync()),
    latestRelease(File(_arg(args, '--agp-xml')).readAsStringSync()),
    latestRelease(kotlinXml, atMost: ceiling),
  ];
  final current = [gradleVersion(props), pluginVersion(settings, kAgpId), pluginVersion(settings, kKotlinId)];
  if ([...latest, ...current].contains(null)) {
    stderr.writeln('a version could not be read: current $current, latest $latest');
    exit(1);
  }
  final tools = [
    ToolMove('Gradle', current[0]!, latest[0]!, flutterLimit(utils, 'maxKnownAndSupportedGradleVersion')),
    ToolMove('Android Gradle plugin', current[1]!, latest[1]!, flutterLimit(utils, 'maxKnownAgpVersion')),
    ToolMove('Kotlin', current[2]!, latest[2]!, flutterLimit(utils, 'maxKnownAndSupportedKgpVersion'),
        newest: latestRelease(kotlinXml), ceiling: ceiling),
  ];
  File('android_tools.json').writeAsStringSync('${toolsJson(tools, _arg(args, '--flutter'))}\n');
  stdout.writeln(File('android_tools.json').readAsStringSync());
  final out = [
    'changed=${tools.any((t) => t.moves)}',
    'gradle=${tools[0].target}',
    'agp=${tools[1].target}',
    'kotlin=${tools[2].target}',
    'codeql=$ceiling',
  ];
  final output = Platform.environment['GITHUB_OUTPUT'];
  if (output != null) File(output).writeAsStringSync('${out.join('\n')}\n', mode: FileMode.append);
  stdout.writeln(out.join('\n'));
}
