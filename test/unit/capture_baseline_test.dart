// test/unit/capture_baseline_test.dart - scripts/capture-baseline.sh saves no password or private key
// (ID-944).
//
// Until 2026-12-19 it wrote the whole of the router's settings to /jffs/baseline as they were: the PIA and
// mail passwords, the Wi-Fi passwords and every WireGuard private key, on the router's flash until someone
// deleted them. These run the real script against made-up settings, with /jffs moved into the test's own
// folder, and look for each made-up secret in everything it wrote and everything it printed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

const _secrets = {
  'cfg_pia_wg_password': 'Pia-Pa55=word',
  'wgc1_wd_smtp_pass': 'sm7p-secret',
  'wgc1_priv': 'cPrivateKeyInvented0000000000000000000000000=',
  'wl0_wpa_psk': 'wifi-pass-phrase',
  'http_passwd': 'web-pass',
  'cfg_pia_wg_user': 'p0000001',
  'vpnc_clientlist': 'Work>PPTP>vpn.example.com>alice>listed-pass>1>5>>>0',
};

/// What must not be found: the values, and the login inside the list.
const _hidden = [
  'Pia-Pa55=word',
  'sm7p-secret',
  'cPrivateKeyInvented',
  'wifi-pass-phrase',
  'web-pass',
  'p0000001',
  'listed-pass',
  'second-line-secret',
];

void main() {
  final shell = findShell();
  late Directory dir;

  void settings(Map<String, String> values) {
    final lines = [
      for (final e in values.entries) '${e.key}=${e.value}',
      'lan_ipaddr=192.168.1.1',
      'wgc1_desc=pia-nz',
      'empty_passwd=',
      'a_certificate=first line',
      'second-line-secret',
    ];
    File('${dir.path}/settings').writeAsStringSync('${lines.join('\n')}\n');
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('baseline_');
    Directory('${dir.path}/jffs').createSync();
    Directory('${dir.path}/bin').createSync();
    final settingsPath = shPath('${dir.path}/settings');
    final fakes = {
      'nvram': '#!/bin/sh\ncase "\$1" in\n  show) cat $settingsPath ;;\n  get) sed -n "s/^\$2=//p" $settingsPath ;;\nesac\nexit 0\n',
      'cru': '#!/bin/sh\nexit 0\n',
      'wg': '#!/bin/sh\necho wgc1\n',
      'ip': '#!/bin/sh\nexit 0\n',
    };
    for (final e in fakes.entries) {
      File('${dir.path}/bin/${e.key}').writeAsStringSync(e.value);
      if (!Platform.isWindows) Process.runSync('chmod', ['+x', '${dir.path}/bin/${e.key}']);
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String> capture(String label) async {
    final script = File('scripts/capture-baseline.sh').readAsStringSync().replaceAll('/jffs', '${shPath(dir.path)}/jffs');
    File('${dir.path}/c.sh').writeAsStringSync(script);
    final sep = Platform.isWindows ? ';' : ':';
    final res = await runSh(
        shell!, ['-c', r'P="${PATH%%:*}"; PATH="$P:/usr/bin:/bin:$PATH"; export PATH; exec sh "$1" "$2"', 'sh', '${dir.path}/c.sh', label],
        environment: {'PATH': '${dir.path}/bin$sep${Platform.environment['PATH']}'});
    return '${res.stdout}${res.stderr}';
  }

  String written() => Directory('${dir.path}/jffs/baseline')
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => f.readAsStringSync())
      .join('\n');

  test('no secret is in what it writes or prints, and the rest is', () async {
    if (shell == null) return markTestSkipped('no POSIX shell');
    settings(_secrets);
    final out = await capture('one');
    final all = '$out\n${written()}';
    for (final s in _hidden) {
      expect(all, isNot(contains(s)), reason: s);
    }
    expect(written(), contains('wgc1_desc=pia-nz'));
    expect(written(), contains('empty_passwd=\n'), reason: 'an empty one still shows as not set');
    expect(written(), contains(RegExp(r'^cfg_pia_wg_password=sha256:[0-9a-f]{12}$', multiLine: true)), reason: out);
  });

  test('a secret that changed still shows as changed, and one that did not does not', () async {
    if (shell == null) return markTestSkipped('no POSIX shell');
    settings(_secrets);
    await capture('one');
    settings({..._secrets, 'wgc1_wd_smtp_pass': 'another-secret'});
    final out = await capture('two');
    expect(out, contains('~ wgc1_wd_smtp_pass: sha256:'), reason: out);
    expect(out, isNot(contains('~ cfg_pia_wg_password')), reason: out);
    expect('$out\n${written()}', isNot(contains('another-secret')));
  });

  test('the salt is the router\'s own, so the same password gives another hash elsewhere', () async {
    if (shell == null) return markTestSkipped('no POSIX shell');
    settings(_secrets);
    String hash() => RegExp(r'^http_passwd=(\S+)$', multiLine: true).firstMatch(written())!.group(1)!;
    await capture('one');
    final first = hash();
    Directory('${dir.path}/jffs/baseline').deleteSync(recursive: true);
    await capture('one');
    expect(hash(), isNot(first));
  });

  test('clearall.sh takes the snapshots away', () {
    expect(File('scripts/clearall.sh').readAsStringSync(), contains('rm -rf /jffs/baseline'));
  });
}
