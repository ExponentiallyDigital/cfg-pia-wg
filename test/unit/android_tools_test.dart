// test/unit/android_tools_test.dart - reading and moving Gradle, the Android Gradle plugin and Kotlin,
// and saying how each stands against the pinned Flutter's known limits (ID-576).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/android_tools.dart';

const String _props = 'distributionBase=GRADLE_USER_HOME\n'
    'distributionSha256Sum=aaaa\n'
    r'distributionUrl=https\://services.gradle.org/distributions/gradle-9.8.2-all.zip'
    '\nnetworkTimeout=10000\n';

const String _settings = 'plugins {\n'
    '    id("dev.flutter.flutter-plugin-loader") version "1.0.0"\n'
    '    id("com.android.application") version "9.4.1" apply false\n'
    '    id("org.jetbrains.kotlin.android") version "2.4.21" apply false\n'
    '}\n';

void main() {
  test('reads each version, from the real files too', () {
    expect(gradleVersion(_props), '9.8.2');
    expect(pluginVersion(_settings, kAgpId), '9.4.1');
    expect(pluginVersion(_settings, kKotlinId), '2.4.21');
    expect(gradleVersion(File(kWrapperPath).readAsStringSync()), isNotNull);
    expect(pluginVersion(File(kSettingsPath).readAsStringSync(), kAgpId), isNotNull);
    expect(pluginVersion(File(kSettingsPath).readAsStringSync(), kKotlinId), isNotNull);
  });

  test('moves each, with the Gradle checksum, and nothing else', () {
    final sha = 'b' * 64;
    final props = withGradle(_props, '9.9.0', sha);
    expect(props, contains('gradle-9.9.0-all.zip'));
    expect(props, contains('distributionSha256Sum=$sha'));
    expect(props.replaceAll('9.9.0', '9.8.2').replaceAll(sha, 'aaaa'), _props);
    final settings = withPlugin(withPlugin(_settings, kAgpId, '9.5.0'), kKotlinId, '2.5.0');
    expect(settings, contains('id("com.android.application") version "9.5.0" apply false'));
    expect(settings, contains('id("org.jetbrains.kotlin.android") version "2.5.0" apply false'));
    expect(settings, contains('id("dev.flutter.flutter-plugin-loader") version "1.0.0"'));
  });

  test("the latest release skips alpha, beta, RC and milestone builds, and compares by number", () {
    const xml = '<versions><version>9.4.1</version><version>9.10.0</version><version>9.11.0-alpha01</version>'
        '<version>9.9.2</version><version>10.0.0-rc01</version></versions>';
    expect(latestRelease(xml), '9.10.0', reason: '9.10 is newer than 9.9');
    expect(latestGradle('{"version" : "9.9.0", "buildTime" : "x"}'), '9.9.0');
    expect(compareVersions('9.2', '9.2.0'), 0);
  });

  test("Flutter's known limits are read, and what --check found is handed on whole, for the PR (ID-828)", () {
    const utils = "const maxKnownAndSupportedGradleVersion = '9.3.1';\nconst maxKnownAgpVersion = '9.2';\n"
        "const maxKnownAndSupportedKgpVersion = '2.4.0';\n";
    expect(flutterLimit(utils, 'maxKnownAndSupportedGradleVersion'), '9.3.1');
    final gradle = ToolMove('Gradle', '9.8.2', '9.9.0', flutterLimit(utils, 'maxKnownAndSupportedGradleVersion'));
    expect(gradle.moves, isTrue);
    expect(gradle.pastLimit, isTrue);
    final kotlin = ToolMove('Kotlin', '2.3.0', '2.3.0', '2.4.0');
    expect(kotlin.moves, isFalse);
    expect(kotlin.pastLimit, isFalse);
    final json = jsonDecode(toolsJson([gradle, kotlin], '3.47.9')) as Map<String, dynamic>;
    expect(json['flutter'], '3.47.9');
    expect(json['tools'], [
      {'name': 'Gradle', 'current': '9.8.2', 'latest': '9.9.0', 'limit': '9.3.1'},
      {'name': 'Kotlin', 'current': '2.3.0', 'latest': '2.3.0', 'limit': '2.4.0'},
    ]);
  });

  test("a checksum that isn't one is refused, not written", () {
    const sha = 'f20c816177c0ff192881874852260771b462903aef3e794b0dac4759d1fda284';
    expect(withGradle(_props, '9.9.1', sha), contains('distributionSha256Sum=$sha'));
    // What services.gradle.org's 301 gives curl without -L (seen 2026-11-14).
    expect(() => withGradle(_props, '9.9.1', '<html>\r\n<head><title>301 Moved Permanently</title>'), throwsArgumentError);
    expect(() => withGradle(_props, '9.9.1', ''), throwsArgumentError);
  });

  // ID-843: Kotlin 2.5.0 passed this project's own checks and the debug build, and then failed the release on CodeQL.
  test("the pinned Kotlin is one the CodeQL check can build, and 2.5.0 would not be", () {
    final kotlin = pluginVersion(File(kSettingsPath).readAsStringSync(), kKotlinId)!;
    expect(compareVersions(kotlin, kCodeqlKotlinMax), lessThanOrEqualTo(0),
        reason: 'Kotlin $kotlin is newer than CodeQL supports ($kCodeqlKotlinMax); see ID-841');
  });

  // ID-842: the weekly job reads CodeQL's list and holds Kotlin to it, so its PR can't pass its own checks and then
  // fail the release's CodeQL check, as 2.5.0 did on 2026-12-11.
  group("Kotlin is held to what CodeQL supports (ID-842)", () {
    // The row as CodeQL's list had it on 2026-12-12, from the latest release's docs.
    const rst = '   Java,"Java 7 to 26 [6]_","javac (OpenJDK and Oracle JDK)",``.java``\n'
        '   Kotlin,"Kotlin 1.8.0 to 2.4.2\\ *x*","kotlinc",``.kt``\n';
    const kotlinXml = '<versions><version>2.4.0</version><version>2.4.21</version><version>2.4.30</version>'
        '<version>2.5.0-RC</version><version>2.5.0</version></versions>';

    test("CodeQL's row is read, an x as any last digit", () {
      expect(codeqlKotlinMax(rst), '2.4.29');
      expect(codeqlKotlinMax('   Kotlin,"Kotlin 1.8.0 to 2.5.10","kotlinc",``.kt``'), '2.5.10');
      expect(codeqlKotlinMax('a page with no Kotlin row'), isNull);
    });

    test('the latest Kotlin within the limit is taken, and 2.5.0 is not', () {
      expect(latestRelease(kotlinXml), '2.5.0');
      expect(latestRelease(kotlinXml, atMost: codeqlKotlinMax(rst)), '2.4.21');
      expect(latestRelease(kotlinXml, atMost: '2.3.0'), isNull);
    });

    test('a held tool says what it was held from, and the PR gets it whole', () {
      const kotlin = ToolMove('Kotlin', '2.4.0', '2.4.21', '2.4.20', newest: '2.5.0', ceiling: '2.4.29');
      expect(kotlin.held, isTrue);
      expect(kotlin.target, '2.4.21');
      expect(const ToolMove('Kotlin', '2.4.21', '2.4.21', null, newest: '2.4.21', ceiling: '2.4.29').held, isFalse);
      expect((jsonDecode(toolsJson([kotlin], '3.50.1')) as Map<String, dynamic>)['tools'], [
        {'name': 'Kotlin', 'current': '2.4.0', 'latest': '2.4.21', 'limit': '2.4.20', 'newest': '2.5.0', 'ceiling': '2.4.29'},
      ]);
    });

    test("--set moves the limit the tests hold Kotlin to, in this tool's own source, and nothing else", () {
      final source = File(kSelfPath).readAsStringSync();
      final moved = withCodeqlMax(source, '2.5.19');
      expect(moved, contains("const String kCodeqlKotlinMax = '2.5.19';"));
      expect(moved.replaceFirst("'2.5.19'", "'$kCodeqlKotlinMax'"), source);
    });
  });

  test('a version is never moved backwards', () {
    expect(const ToolMove('Gradle', '9.8.2', '9.8.1', '9.3.1').target, '9.8.2');
  });

  // ID-923: a version read from the internet goes into workflow steps and branch names, so only the shape of one is taken.
  test('what is not a version number is refused, and the refusal does not repeat it', () {
    expect(latestGradle(jsonEncode({'version': '9.6.1'})), '9.6.1');
    for (final bad in ['1.2.3; echo x', r'$(id)', '1.2.3\nnewer=true', '`id`', '1.2.3"', '', '1', '../1.2']) {
      expect(() => latestGradle(jsonEncode({'version': bad})), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('not a version number'))), reason: bad);
    }
  });
}
