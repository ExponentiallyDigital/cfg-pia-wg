// What the app sends to the router doesn't depend on the app's language (ID-442): the router log, the scripts and every
// setting stay in English. Each action is run in English and again in Spanish, and the commands must be the same.

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/merlin_guard.dart' show kAllGuardRules;
import 'package:cfg_pia_wg/fail_closed_guard.dart';
import 'package:cfg_pia_wg/router_slot_service.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:cfg_pia_wg/widget_key_service.dart';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';
import '../widget_key_router_fake.dart';

WatchdogConfig _cfg() => WatchdogConfig(
      slotIndex: 1,
      cronIntervalMinutes: 5,
      primaryIp: '8.8.8.8',
      secondaryIp: '1.1.1.1',
      piaUsername: 'p1234567',
      piaPassword: 'secret',
      emailAlertsEnabled: true,
      emailFrom: 'from@example.com',
      emailTo: 'to@example.com',
      emailSubject: 'Alert',
      smtpServer: 'smtp.example.com:465',
      smtpUsername: 'smtpuser',
      smtpPassword: 'smtppass',
    );

/// A stock router that remembers its profile list, as a deploy needs.
RecordingSSHClient _router({Map<String, String> answers = const {}}) {
  var list = '';
  return RecordingSSHClient(responder: (cmd) {
    if (cmd.startsWith('nvram set vpnc_clientlist=')) {
      list = cmd.substring(cmd.indexOf('=') + 1).replaceAll("'", '');
      return '';
    }
    for (final a in answers.entries) {
      if (cmd.contains(a.key)) return a.value;
    }
    if (cmd.contains('nvram get vpnc_clientlist')) return list;
    if (cmd == 'ip -o link show up') return 'wgc1';
    if (cmd.contains('jffs2')) return '0';
    return '';
  });
}

RouterWatchdog _watchdog(RecordingSSHClient c) => RouterWatchdog(c, verifyPollInterval: Duration.zero, verifyMaxAttempts: 2);

RouterSlotService _slots(RecordingSSHClient c) => RouterSlotService(c, verifyPollInterval: Duration.zero, verifyMaxAttempts: 2);

/// A temporary file's name is random, and a kept router line carries the time.
String _steady(String command) =>
    command.replaceAll(RegExp(r'\.(new|tmp)\.[0-9a-f]{8}'), '.tmp').replaceAll(RegExp(r'\d\d:\d\d:\d\d'), 'T');

Future<(List<String>, Object?)> _runIn(
    String code, Future<void> Function(RecordingSSHClient c) action, RecordingSSHClient c) async {
  currentL10n = lookupAppLocalizations(languageLocale(code));
  Object? error;
  try {
    await action(c);
  } catch (e) {
    // A failed action is one of the cases: what it sent before and after failing is compared like any other.
    error = e;
  } finally {
    currentL10n = englishL10n;
  }
  return ([for (final command in c.commands) _steady(command)], error);
}

/// One action on the router: what it is, the router it meets, whether it is meant to fail, and a part of a command it must
/// have sent, so a run that stops early in both languages is not taken for the same.
typedef _Scenario = (String, Future<void> Function(RecordingSSHClient c), RecordingSSHClient Function(), bool, String);

void main() {
  tearDown(() {
    currentL10n = englishL10n;
    useStock();
  });

  final phone = Uint8List.fromList(List.filled(32, 7));
  final scenarios = <_Scenario>[
    ('installing a widget key', (c) => WidgetKeyRouterService(c).install(widgetKeyLine(phone)),
        () => FakeKeysRouter('').client, false, 'logger -t'),
    ('installing a widget key the router does not keep', (c) => WidgetKeyRouterService(c).install(widgetKeyLine(phone)),
        () => FakeKeysRouter('', keeps: false).client, true, 'logger -t'),
    ('removing the widget keys', (c) => WidgetKeyRouterService(c).removeAll(),
        () => FakeKeysRouter(widgetKeyLine(phone)).client, false, 'logger -t'),
    ('a deploy', (c) => _watchdog(c).deployWatchdog(_cfg(), desc: 'aus_melbourne'), _router, false, 'watchdog_wgc1.sh'),
    ('a deploy that fails', (c) => _watchdog(c).deployWatchdog(_cfg(), desc: 'aus_melbourne'),
        () => _router()..failWith['watchdog_wgc1.sh deploy'] = 'boom', true, 'logger -t'),
    ('a deploy whose first write fails', (c) => _watchdog(c).deployWatchdog(_cfg(), desc: 'aus_melbourne'),
        () => _router()..failWith["cat > '"] = 'No space left on device', true, 'logger -t'),
    ('the test email', (c) => _watchdog(c).testEmail(_cfg(), desc: 'pia-aus_melbourne'), _router, false, 'smtp.example.com'),
    ('enabling a VPN slot', (c) => _watchdog(c).enableVpnSlot(1), _router, false, 'logger -t'),
    ('stopping a watchdog', (c) => _watchdog(c).stopWatchdog(1), _router, false, 'logger -t'),
    ('uninstall', (c) => _watchdog(c).uninstallFromRouter(), _router, false, 'logger -t'),
    ('uninstall that leaves things behind', (c) => _watchdog(c).uninstallFromRouter(),
        () => _router(answers: {countGuardRulesCommand(kAllGuardRules): '4', 'cru l | grep -cE': '1'}), false, 'logger -t'),
    ('a script update', (c) => _watchdog(c).redeployScripts(only: {1}), _router, false, 'logger -t'),
    ('enabling a tunnel that never comes up', (c) => _slots(c).enableSlot(1, primaryIp: '8.8.8.8', secondaryIp: '1.1.1.1'),
        () => _router(answers: {'nvram get wgc1_desc': 'pia-aus_melbourne', 'ip -o link show up': ''}), true, 'logger -t'),
    ('deleting a slot', (c) => _slots(c).deleteSlot(1), _router, false, 'logger -t'),
    ('a busy router', (c) => _slots(c).runVpncService(1, 'restart_vpnc'),
        () => _router(answers: {'rc_service': 'restart_wan 123 alive', 'nvram get vpnc_clientlist': 'a>WireGuard>1>>p>1>9>>>0>0>x'}),
        false, 'rc_service'),
  ];

  for (final firmware in ['stock', 'Merlin']) {
    for (final (name, action, router, fails, must) in scenarios) {
      test('$name sends a $firmware router the same in Spanish', () async {
        firmware == 'stock' ? useStock() : useMerlin();
        final (english, englishError) = await _runIn('en', action, router());
        final (spanish, spanishError) = await _runIn('es', action, router());
        expect(englishError == null, !fails, reason: '$englishError');
        expect(spanishError == null, !fails, reason: '$spanishError');
        expect(english.where((c) => c.contains(must)), isNotEmpty, reason: english.join('\n'));
        expect(spanish, english);
      });
    }
  }
}
