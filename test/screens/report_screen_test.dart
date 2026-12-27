// REPORT A PROBLEM (ID-1159): what a report holds, that nothing identifying gets into it, how the router log is cut, and
// that it fits a narrow phone in every language. Every name, address and key here is invented.
import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/device_assignment.dart' show kSourceSeparator;
import 'package:cfg_pia_wg/issue_report.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_log_scrub.dart';
import 'package:cfg_pia_wg/screens/report_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../watchdog_test_utils.dart';

/// What the names read returns: the dynamic DNS name, then one device as DEVICES' sources give it.
const _names = 'my-router.asuscomm.com\n$kSourceSeparator\n<AA:BB:CC:DD:EE:FF>192.168.1.20>>\n'
    '$kSourceSeparator\n<Kitchen Radio>AA:BB:CC:DD:EE:FF>0>1>>>>>\n$kSourceSeparator\n\n$kSourceSeparator\n\n$kSourceSeparator\n\n'
    '$kSourceSeparator\n\n$kSourceSeparator\n\n$kSourceSeparator\n\n$kSourceSeparator';

/// Everything that must never reach a report.
const _planted = ['Kitchen Radio', 'AA:BB:CC:DD:EE:FF', '192.168.1.20', '203.0.113.7', 'me@example.com', 'my-router', 'hunter2secret'];

final _now = DateTime(2026, 12, 26, 12);

/// [count] router log lines, one a minute, ending at 11:59 on the day; each names the device and its address.
String _routerLog(int count) => [
      for (var i = 0; i < count; i++)
        () {
          final t = DateTime(2026, 12, 26, 12).subtract(Duration(minutes: count - i));
          String two(int n) => n.toString().padLeft(2, '0');
          return 'Dec ${t.day} ${two(t.hour)}:${two(t.minute)}:00 test: line $i Kitchen Radio at 192.168.1.20 AA:BB:CC:DD:EE:FF '
              'from 203.0.113.7 to me@example.com on my-router.asuscomm.com password=hunter2secret';
        }()
    ].join('\n');

void main() {
  tearDown(() => currentL10n = englishL10n);

  group('the report', () {
    test('an address has one label through the details, the app log and the router log', () {
      final parts = redactReport(
          details: 'Router LAN 192.168.1.1', appLog: 'connected to 192.168.1.1', routerLog: 'from 192.168.1.20 to 192.168.1.1', names: (devices: {}, hosts: {}));
      expect(parts.details, 'Router LAN <lan-1>');
      expect(parts.appLog, 'connected to <lan-1>');
      expect(parts.routerLog, 'from <lan-2> to <lan-1>');
    });

    test('a syslog time is this year\'s, or last year\'s when that would be ahead of now', () {
      expect(syslogTime('Dec 24 09:10:11 x', _now), DateTime(2026, 12, 24, 9, 10, 11));
      expect(syslogTime('May  5 00:00:03 x', DateTime(2026, 1, 2)), DateTime(2025, 5, 5, 0, 0, 3));
      expect(syslogTime('no time here', _now), isNull);
    });

    test('blocks are 200 lines from the newest, and a range takes at most the newest 500', () {
      final log = ReportRouterLog(_routerLog(900).split('\n'), _now);
      expect(log.newestStart, 700);
      expect(log.block(log.newestStart).lines, hasLength(200));
      expect(log.block(-50).indexes.first, 0);
      final all = log.range(log.first!, log.last!);
      expect((all.indexes.length, all.total, all.indexes.last), (500, 900, 899));
      expect(log.range(DateTime(2026, 12, 20), DateTime(2026, 12, 20, 1)).total, 0);
    });

    test('it stays under what GitHub takes, dropping the oldest router lines first', () {
      final lines = [for (var i = 0; i < 500; i++) '$i ${'x' * 200}'];
      final (report, kept) = composeReport(details: 'd', appLog: 'a\n' * 40000, routerLines: lines);
      expect(report.length, lessThanOrEqualTo(kReportMostChars));
      expect(kept, inInclusiveRange(150, 499));
      expect(report, endsWith(lines.last));
      expect(composeReport(details: 'd'), ('d', 0));
    });

    test('the router log is read with the older file first', () {
      expect(kReportRouterLogCommand, 'cat /tmp/syslog.log-1 2>/dev/null; cat /tmp/syslog.log 2>/dev/null');
    });
  });

  group('the screen', () {
    late List<String> copied;

    Future<RecordingSSHClient> pump(WidgetTester tester, {bool loggedIn = true, bool namesFail = false, int lines = 450, String code = 'en', double width = 412}) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      copied = [];
      currentL10n = lookupAppLocalizations(languageLocale(code));
      final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (t) async => copied.add(t))
        ..routerConnected = true
        ..sshPassword = 'hunter2secret';
      addTearDown(c.dispose);
      c.logEntry('Connected to 192.168.1.1 for Kitchen Radio (AA:BB:CC:DD:EE:FF)');
      final ssh = RecordingSSHClient(responder: (cmd) {
        if (cmd == kNetworkNamesCommand) {
          if (namesFail) throw StateError('no router');
          return _names;
        }
        return cmd == kReportRouterLogCommand ? _routerLog(lines) : '';
      });
      await tester.pumpWidget(MaterialApp(
        locale: languageLocale(code),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SessionScope(
          controller: c,
          child: Scaffold(
            body: ReportScreen(
              controller: c,
              details: 'Version 1\nRouter LAN 192.168.1.1',
              issueUrl: 'https://github.com/example/issues/new',
              credentials: loggedIn ? ('192.168.1.1', 'admin', 'hunter2secret') : null,
              testClientFactory: (_, _, _) async => ssh,
              clock: () => _now,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return ssh;
    }

    String shown(WidgetTester tester) => tester.widget<SelectableText>(find.byKey(const Key('report_text'))).data!;

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    testWidgets('with a login it holds both logs, and nothing planted in either', (tester) async {
      await pump(tester);
      final report = shown(tester);
      expect(report, contains('APP LOG'));
      // The line itself, redacted: an absence check alone passed while the report held "Instance of 'LogEntry'".
      expect(report, contains('Connected to <lan-1> for <device-'));
      expect(report, contains('ROUTER LOG (200 lines)'));
      expect(report, contains('line 449'));
      expect(report, isNot(contains('line 249 ')));
      for (final secret in _planted) {
        expect(report, isNot(contains(secret)), reason: secret);
      }
      expect(find.textContaining('free GitHub account'), findsOneWidget);
      expect(find.textContaining('have been redacted'), findsOneWidget);
    });

    for (final (what, loggedIn, namesFail) in [('without a login', false, false), ('when the router cannot be read', true, true)]) {
      testWidgets('$what the logs are left out, and the screen says so', (tester) async {
        await pump(tester, loggedIn: loggedIn, namesFail: namesFail);
        expect(shown(tester), 'Version 1\nRouter LAN 192.168.1.1', reason: 'the details alone');
        expect(find.textContaining('logs are left out'), findsOneWidget);
        expect(find.byKey(const Key('report_earlier')), findsNothing);
      });
    }

    testWidgets('EARLIER and LATER move 200 lines and stop at each end', (tester) async {
      await pump(tester);
      await tap(tester, 'report_earlier');
      expect(shown(tester), contains('line 249 '));
      expect(shown(tester), isNot(contains('line 449')));
      await tap(tester, 'report_earlier');
      expect(shown(tester), contains('line 0 '));
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('report_earlier'))).onPressed, isNull);
      await tap(tester, 'report_later');
      await tap(tester, 'report_later');
      expect(shown(tester), contains('line 449'));
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('report_later'))).onPressed, isNull);
    });

    testWidgets('FROM asks for a date and a time, and the block follows the range', (tester) async {
      await pump(tester, lines: 900);
      await tap(tester, 'report_from');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(shown(tester), contains('line 899'), reason: 'the same day and time, so the newest block again');
      expect(find.textContaining('Showing the last'), findsNothing);
    });

    testWidgets('COPY AND OPEN GITHUB puts what is shown on the clipboard', (tester) async {
      await pump(tester);
      final report = shown(tester);
      await tap(tester, 'report_send');
      expect(copied, [report]);
      expect(find.text('Report copied. Paste it into the issue.'), findsOneWidget);
    });

    for (final code in kAppLanguages.keys) {
      testWidgets('it fits a 320 wide phone in $code', (tester) async {
        await pump(tester, code: code, width: 320);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('report_from')), findsOneWidget);
      });
    }
  });
}
