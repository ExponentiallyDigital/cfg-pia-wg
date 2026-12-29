// test/unit/ios_tests_mac_script_test.dart - scripts/ios-tests-mac.sh leaves a signed app on the Simulator (ID-1314).
//
// On 2026-12-29 it installed the signed app and then ran the tests, whose unsigned build replaced it, and GENERATE failed with
// -34018. Here the Mac's programs are stand-ins: the tests put an unsigned app on the "Simulator", as the real ones do.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart' show runScriptAsync, scriptPath, scriptToolsPresent;

const _udid = '01234567-89AB-CDEF-0123-456789ABCDEF';

void main() {
  final skip = scriptToolsPresent(const ['git', 'awk']) ? false : 'needs sh, git and awk';
  late Directory dir;

  setUp(() => dir = Directory(Directory.systemTemp.createTempSync('ios_mac_').resolveSymbolicLinksSync()));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String path, String text) => (File('${dir.path}/$path')..createSync(recursive: true)).writeAsStringSync(text);

  /// Runs the script. The signed build's program holds [built].
  Future<ProcessResult> run(String arg, {String built = 'application-identifier'}) {
    write('cfg-ios-test/pubspec.yaml', 'name: x\nenvironment:\n  flutter: 3.51.0\n');
    write('cfg-ios-test/scripts/ios-sim-tests.sh', 'echo tests >> "\$D/calls"\necho plain > "\$D/installed/Runner"\necho "Tests passed: 4"\n');
    write('installed/Runner', 'nothing yet');
    write('products/Runner.app/Info.plist', '');
    write('bin/flutter', '''#!/bin/sh
case "\$*" in
  --version) echo "Flutter 3.51.0" ;;
  "build ios"*) echo signed-build >> "\$D/calls"; mkdir -p build/ios/iphonesimulator/Runner.app; echo '$built' > build/ios/iphonesimulator/Runner.app/Runner ;;
esac
''');
    write('bin/xcodebuild', '#!/bin/sh\necho "    BUILT_PRODUCTS_DIR = \$D/products"\n');
    write('bin/plutil', '#!/bin/sh\ncase "\$2" in CFBundleIdentifier) echo com.example.app ;; CfgGitCommit) git log -1 --abbrev=7 --format=%h ;; *) echo x ;; esac\n');
    write('bin/xcrun', '''#!/bin/sh
case "\$2" in
  list) echo "    iPhone 17 ($_udid) (Booted)" ;;
  install) echo install >> "\$D/calls"; cp "\$4/Runner" "\$D/installed/Runner" ;;
  get_app_container) echo "\$D/installed" ;;
  launch) echo launch >> "\$D/calls"; sleep 5 > /dev/null 2>&1 & echo "\$4: \$!" ;;
  terminate) echo terminate >> "\$D/calls" ;;
esac
''');
    const wrap = r'D=$(cd "$1" && pwd); export D HOME="$D" LAUNCH_WAIT=0; chmod +x "$D"/bin/*; PATH="$D/bin:$PATH"; export PATH; sh "$2" $3';
    return runScriptAsync(['-c', wrap, 'x', scriptPath(dir.path), scriptPath(File('scripts/ios-tests-mac.sh').absolute.path), arg]);
  }

  List<String> calls() => File('${dir.path}/calls').readAsLinesSync();
  String installed() => File('${dir.path}/installed/Runner').readAsStringSync().trim();

  test('the signed app goes on after the tests, is still there at the end, and is left open', () async {
    final r = await run('simulator');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, allOf(contains('IOS-TESTS-PASSED 4 tests'), contains('IOS-SIMULATOR-PASSED com.example.app')));
    expect(installed(), 'application-identifier');
    expect(calls(), ['tests', 'signed-build', 'install', 'launch']);
  }, skip: skip);

  test('an app with no entitlement fails it, and is never called passed', () async {
    final r = await run('simulator', built: 'plain');
    expect(r.exitCode, 1);
    expect(r.stdout, allOf(contains('FAILED: the app on the Simulator is not signed'), isNot(contains('IOS-SIMULATOR-PASSED'))));
  }, skip: skip);

  test('without the Simulator asked for, only the tests are run', () async {
    final r = await run('');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(calls(), ['tests']);
  }, skip: skip);
}
