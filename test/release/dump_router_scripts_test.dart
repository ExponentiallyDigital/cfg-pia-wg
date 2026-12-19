// test/release/dump_router_scripts_test.dart - writes the router scripts this build would deploy to a folder, so they can
// be read, or put on a test router, without the app.
//
// Run by hand, with the slots to write a watchdog for and the folder to write to:
//   flutter test test/release/dump_router_scripts_test.dart --dart-define=SLOTS=1,5 --dart-define=DUMP=C:/some/folder
// A router's own choices are not in the source, so they are given too: DOH_URL, DOH_IP and INTERVAL. Skipped with no DUMP.
import 'dart:io';

import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/merlin_guard.dart';
import 'package:cfg_pia_wg/router_script_integrity.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:cfg_pia_wg/widget_status_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _dump = String.fromEnvironment('DUMP');
const _slots = String.fromEnvironment('SLOTS', defaultValue: '1');

void main() {
  test('the scripts this build deploys', () {
    final version = RegExp(r'^version: (\S+)\+(\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    final was = appVersionLabel;
    appVersionLabel = 'v${version.group(1)} build ${version.group(2)}';
    addTearDown(() => appVersionLabel = was);
    void write(String name, String body) => File('$_dump/$name').writeAsStringSync(body.endsWith('\n') ? body : '$body\n');
    for (final slot in _slots.split(',').map(int.parse)) {
      final config = WatchdogConfig(
        slotIndex: slot,
        cronIntervalMinutes: const int.fromEnvironment('INTERVAL', defaultValue: 5),
        primaryIp: '8.8.8.8',
        secondaryIp: '1.1.1.1',
        piaUsername: '',
        piaPassword: '',
        dohUrl: const String.fromEnvironment('DOH_URL'),
        dohIp: const String.fromEnvironment('DOH_IP'),
      );
      write('watchdog_wgc$slot.sh', buildWatchdogScript(config, firmware: RouterFirmware.stock));
      write('merlin_watchdog_wgc$slot.sh', buildWatchdogScript(config, firmware: RouterFirmware.merlin));
    }
    write('guard.sh', kGuardScript);
    write('merlin-guard.sh', kMerlinGuardScript);
    write('widget-read.sh', kWidgetReadScript);
    // Commands the app runs rather than files it leaves: the folder's permissions (ID-925), Download Master's setting
    // (ID-934), and UNINSTALL's count and removal of the routing rules (ID-935).
    write('app-file-modes.sh', kFileModesCommand);
    write('app-download-master.sh', kDownloadMasterCommand);
    write('app-rules-count.sh', countGuardRulesCommand(kAllGuardRules));
    write('app-rules-remove.sh', removeGuardRulesCommand(kAllGuardRules));
    write('app-pinned.sh', kPinnedDevicesShell);
  }, skip: _dump.isEmpty ? 'run by hand: see the top of this file' : false);
}
