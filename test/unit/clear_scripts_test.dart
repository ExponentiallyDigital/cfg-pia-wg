// test/unit/clear_scripts_test.dart - the maintainer's two clean-up scripts unset every NVRAM key the app's UNINSTALL
// does (ID-1075): both had fallen behind the app's list.
import 'dart:io';

import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final globals = RegExp(r'cfg_pia_wg_\w+').allMatches(kUninstallNvramCommand).map((m) => m[0]!).toSet();

  for (final path in ['scripts/clear-cfg-pia-wg.sh', 'scripts/clearall.sh']) {
    test('$path unsets every watchdog key and every global', () {
      final words = File(path).readAsStringSync().split(RegExp(r'[\s\\;]+')).toSet();
      expect(globals, isNotEmpty);
      expect([...kWatchdogSlotNvramFields, ...globals].where((k) => !words.contains(k)), isEmpty);
    });
  }
}
