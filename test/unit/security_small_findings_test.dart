// The smaller findings of the two security reviews (ID-1176, ID-1181).
import 'dart:io';

import 'package:cfg_pia_wg/merlin_vpn_director.dart';
import 'package:cfg_pia_wg/router_log_scrub.dart';
import 'package:cfg_pia_wg/widget_status_service.dart';
import 'package:flutter_test/flutter_test.dart';

String _scrub(String text) => scrubRouterLog(text, names: (devices: {}, hosts: {})).text;

void main() {
  test('a password in any of the usual forms is taken out of a log', () {
    for (final line in [
      'password = hunter2pw',
      'password: hunter2pw',
      '"password":"hunter2pw"',
      'mailsend -pass hunter2pw -x',
      'https://bob:hunter2pw@host.invalid/x',
      'wgc1_wd_smtp_pass=hunter2,pw next=ok',
    ]) {
      expect(_scrub(line), isNot(anyOf(contains('hunter2'), contains(',pw'))), reason: line);
    }
  });

  test('a device name with a line break makes one line of a rule, not two', () {
    expect(vpnDirectorDesc('tv\nroom\r1', fallback: 'x'), 'tvroom1');
  });

  test('a device named like the widget\'s section marker shifts no section', () {
    for (final file in ['/jffs/nmp_cl_json.js', '/tmp/nmp_cache.js']) {
      expect(kWidgetStatusCommand, contains("cat $file 2>/dev/null | sed 's/@@CFGPIAWG-WIDGET@@//g'"));
    }
  });

  test('a re-run of a release asks Play before uploading again', () {
    final yml = File('.github/workflows/release.yml').readAsStringSync().replaceAll('\r\n', '\n');
    expect(yml, contains("if: \${{ inputs.dry_run != true && steps.onplay.outputs.found != 'true' }}"));
    expect(yml, contains(r'python3 scripts/play_has_build.py "${RELEASE%% *}" >> "$GITHUB_OUTPUT"'));
    expect(yml, contains('github.run_attempt > 1'));
  });
}
