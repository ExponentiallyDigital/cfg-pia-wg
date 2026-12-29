// test/unit/build_script_test.dart - what scripts/build.ps1 promises about the iOS app (ID-475).
// Read, not run: the script needs flutter, Xcode and a signing account, and the real proof is a run on
// the Mac. These hold the rules a later edit could quietly drop.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScript, scriptPath, scriptToolsPresent;

void main() {
  final script = File('scripts/build.ps1').readAsStringSync();

  test('ipa is a mode, and only a Mac builds one', () {
    expect(script, contains(r'"^(debug|release|aab|ipa|all)$"'));
    expect(script, contains(r'if ($MODE -eq "ipa" -and -not $IsMacOS) { Stop-Build'));
  });

  test('all builds the .ipa on a Mac, and Windows is unchanged', () {
    expect(script, contains(r'$BUILD_IPA = $MODE -eq "ipa" -or ($MODE -eq "all" -and $IsMacOS)'));
  });

  test('the .ipa is exported as release.yml exports it', () {
    expect(script, contains("'--export-options-plist', 'ios/ExportOptions.plist'"));
    expect(File('.github/workflows/release.yml').readAsStringSync(), contains('-exportOptionsPlist ios/ExportOptions.plist'));
  });

  test('an .ipa built here is in the artefact check, so a stale one is caught', () {
    expect(script, contains(r'if ($BUILD_IPA) { $expected += @{ Label = "iOS IPA"; Path = $IPA_RELEASE'));
  });

  final sh = File('scripts/build.sh').readAsStringSync().replaceAll('\r\n', '\n');

  // ID-1286: a debug build changed a pin nobody had asked it to.
  test('the GitHub action pins are updated only with -updatepins, in both scripts', () {
    expect(script, contains(r'$UPDATE_PINS = $false'));
    expect(script, contains(r'"^--?updatepins$" { $UPDATE_PINS = $true }'));
    expect(RegExp(r'if \(\$UPDATE_PINS\) \{\s+Write-Host [^\n]+\s+\.\\scripts\\pin-actions-latest\.ps1').hasMatch(script), isTrue);
    expect('pin-actions-latest'.allMatches(script), hasLength(1));

    expect(sh, contains('\nUPDATE_PINS=false\n'));
    expect(sh, contains('-updatepins|--updatepins)\n            UPDATE_PINS=true\n'));
    expect(RegExp(r'if \[ "\$UPDATE_PINS" = true \]; then\n    echo [^\n]+\n[^\n]+\n    if ! bash \./scripts/pin-actions-latest\.sh').hasMatch(sh), isTrue);
    expect('pin-actions-latest'.allMatches(sh), hasLength(1));

    for (final s in [script, sh]) {
      expect(s, contains('debug -updatepins'), reason: 'the help shows it');
      expect(s, isNot(contains('skip-pin')));
      expect(s, isNot(contains('launcher_icons')));
    }
  });

  // ID-1289: the splash step's own lines from build.sh, with a stand-in `dart` that rewrites the file.
  group('Info.plist after the splash screen step', () {
    const before = '<dict>\n\t<array>\n\t\t<string>en</string>\n\t</array>\n</dict>\n';

    String after(String written) {
      final dir = Directory.systemTemp.createTempSync('build_plist_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final from = sh.indexOf('    PLIST=ios/Runner/Info.plist\n');
      const last = '    rm -f "\$PLIST_COPY"\n';
      expect(from, greaterThan(0));
      final step = sh.substring(from, sh.indexOf(last, from) + last.length);
      expect(step, contains('dart run flutter_native_splash:create'));
      final plist = File('${dir.path}/ios/Runner/Info.plist')
        ..createSync(recursive: true)
        ..writeAsStringSync(before);
      File('${dir.path}/new').writeAsStringSync(written);
      File('${dir.path}/step.sh').writeAsStringSync('set -eu\n. "${scriptPath('${Directory.current.path}/scripts/patient-save.sh')}"\ndart() { cp new ios/Runner/Info.plist; }\n$step');
      final r = runScript(['step.sh'], workingDirectory: dir.path);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return plist.readAsStringSync();
    }

    final skip = scriptToolsPresent(const ['mktemp']) ? null : 'needs sh';

    test('is put back when only its spacing changed', () {
      expect(after('<dict>\n<array>\n<string>en</string>\n\n</array>\n</dict>\n'), before);
    }, skip: skip);

    test('is kept when anything else did', () {
      final changed = before.replaceFirst('en', 'fr');
      expect(after(changed), changed);
    }, skip: skip);

    test('build.ps1 does the same', () {
      final step = script.substring(script.indexOf(r'$plistBytes = '), script.indexOf('Skipping splash screen'));
      expect(step.indexOf(r'$plistBefore = & $plistLines'), lessThan(step.indexOf('dart run flutter_native_splash:create')));
      expect(step, contains(r'if ((& $plistLines) -ceq $plistBefore) { Save-Patiently { [IO.File]::WriteAllBytes($plist, $plistBytes) } }'));
    });
  });
}
