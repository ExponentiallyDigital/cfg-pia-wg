// test/screens/log_screen_test.dart - the app log screen: opens at the newest entry, three buttons.
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/screens/log_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/common_fields.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/device_assignment.dart' show kSourceSeparator;

import '../watchdog_test_utils.dart';

SessionController _controller() => SessionController(
      tickInterval: const Duration(hours: 1),
      clipboardWriter: (_) async {},
    );

Widget _host(SessionController c, {RecordingSSHClient? ssh}) => SessionScope(
      controller: c,
      // A Scaffold ancestor, because COPY reports through a snackbar. Production gets one from
      // AppChrome, which hosts every pushed screen.
      child: MaterialApp(home: Scaffold(body: LogScreen(testClientFactory: ssh == null ? null : (_, _, _) async => ssh))),
    );

void main() {
  testWidgets('opens scrolled to the newest entry, not the oldest', (tester) async {
    // The reason anyone opens this screen is to see what just happened. Opening at the top means
    // scrolling past a whole session to reach it.
    final c = _controller();
    for (var i = 0; i < 200; i++) {
      c.logEntry('entry number $i');
    }
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    final scroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!;
    expect(scroll.offset, scroll.position.maxScrollExtent);
    expect(scroll.offset, greaterThan(0), reason: 'the fixture has to be long enough to scroll');

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  // R5 in the build 473 retest: an APPLY running behind APP LOG looked stopped, because new lines
  // went in below the bottom of the screen.
  testWidgets('follows new lines at the bottom, and leaves a reader who scrolled up alone', (tester) async {
    final c = _controller();
    for (var i = 0; i < 200; i++) {
      c.logEntry('entry number $i');
    }
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();
    final scroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!;

    c.logEntry('Device assignments applied.');
    await tester.pumpAndSettle();
    expect(scroll.offset, scroll.position.maxScrollExtent, reason: 'at the bottom, so it follows');

    scroll.jumpTo(0);
    await tester.pump();
    c.logEntry('Found 19 devices.');
    await tester.pumpAndSettle();
    expect(scroll.offset, 0, reason: 'scrolled up to read, so it stays put');

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('carries COPY, CLEAR and HOME, and CLEAR empties the log', (tester) async {
    final c = _controller()..logEntry('something happened');
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('app_log_copy')), findsOneWidget);
    expect(find.byKey(const Key('app_log_clear')), findsOneWidget);
    expect(find.byKey(const Key('app_log_home')), findsOneWidget);
    // The old screen carried a "LOG" field label above the panel; the screen is the log.
    expect(find.text('LOG'), findsNothing);

    await tester.tap(find.byKey(const Key('app_log_clear')));
    await tester.pumpAndSettle();
    expect(c.log, isEmpty);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('COPY takes the log verbatim and arms no clipboard countdown', (tester) async {
    String? copied;
    final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (t) async => copied = t)
      ..logEntry('first')
      ..logEntry('second');
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('app_log_copy')));
    await tester.pumpAndSettle();

    expect(copied, contains('first'));
    expect(copied, contains('second'));
    expect(c.clipboardSeconds, 0, reason: 'a log is not a secret');

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  // ID-004: nothing is copied that is not on screen, and a cut log never passes for a whole one.
  testWidgets('a truncated log shows its marker first, and COPY carries it', (tester) async {
    String? copied;
    final c = SessionController(
      tickInterval: const Duration(hours: 1),
      clipboardWriter: (t) async => copied = t,
      logCapChars: 5000,
    );
    for (var i = 0; i < 50; i++) {
      c.logEntry('line $i '.padRight(89, '.'));
    }
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    expect(find.textContaining('Log truncated by 6 lines'), findsOneWidget, reason: 'on screen');

    await tester.tap(find.byKey(const Key('app_log_copy')));
    await tester.pumpAndSettle();
    expect(copied, startsWith('Log truncated by 6 lines'));
    expect(copied!.split('\n'), hasLength(c.log.length), reason: 'the copy is exactly what is on screen');

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  // ID-994: APP LOG's COPY took nothing out, where ROUTER LOG's did. The values are invented.
  testWidgets('COPY takes out key fingerprints, key lines, MAC addresses and public addresses, and keeps the screen whole',
      (tester) async {
    String? copied;
    const fingerprint = 'SHA256:AbCdEfGhIjKlMnOpQrStUvWxYz0123456789+/AbCdE';
    final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (t) async => copied = t)
      ..logEntry('Router SSH key recorded ($fingerprint). Later connections are checked against it.')
      ..logEntry('line ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQ== someone')
      ..logEntry('Pinned AA:BB:CC:DD:EE:FF; public address 203.0.113.9');
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('app_log_copy')));
    await tester.pumpAndSettle();

    for (final secret in [fingerprint, 'AAAAB3NzaC1yc2E', 'AA:BB:CC:DD:EE:FF', '203.0.113.9']) {
      expect(copied, isNot(contains(secret)));
    }
    expect(copied, contains('<key-1>'));
    expect(find.textContaining(fingerprint), findsOneWidget, reason: 'the screen shows it, so the key can be checked');
    expect(find.textContaining('were taken out (4).'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('COPY takes out device names when the router is connected', (tester) async {
    String? copied;
    final ssh = RecordingSSHClient(
      responder: (cmd) => cmd.contains('custom_clientlist')
          ? [
              '',
              '<AA:BB:CC:DD:EE:FF>192.168.1.20>>',
              '<Kitchen tablet>AA:BB:CC:DD:EE:FF>0>1>>>>>',
              ...List.filled(6, ''),
            ].join('\n$kSourceSeparator\n')
          : '',
    );
    final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (t) async => copied = t)
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true
      ..logEntry('Renamed Kitchen tablet.');
    await tester.pumpWidget(_host(c, ssh: ssh));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('app_log_copy')));
    await tester.pumpAndSettle();

    expect(copied, endsWith('Renamed <device-1>.'));

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('COPY and CLEAR are disabled while the log is empty', (tester) async {
    final c = _controller();
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    expect(tester.widget<OutlinedButton>(find.byKey(const Key('app_log_copy'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('app_log_clear'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('app_log_home'))).onPressed, isNotNull);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  // ID-004: every rebuild lays out the whole log again, and the controller also notifies once a second
  // during a clipboard countdown and on every modal and purchase change. The screen rebuilds for the log.
  testWidgets('redraws when the log changes, not on every other session change', (tester) async {
    final c = _controller()..logEntry('one');
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();
    final before = tester.widget<LogPanel>(find.byType(LogPanel));

    c
      ..enterModal()
      ..exitModal()
      ..setUnlocked(!c.isUnlocked);
    await tester.pump();
    expect(identical(tester.widget<LogPanel>(find.byType(LogPanel)), before), isTrue, reason: 'nothing in the log changed');

    c.logEntry('two');
    await tester.pump();
    expect(tester.widget<LogPanel>(find.byType(LogPanel)).entries, hasLength(2));
    expect(identical(tester.widget<LogPanel>(find.byType(LogPanel)), before), isFalse);

    c.clearLog();
    await tester.pump();
    expect(find.text('Ready.'), findsOneWidget, reason: 'CLEAR redraws too');

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a warning is amber, an error is red, and they are told apart', (tester) async {
    // Red was being spent on things needing no action - a dropped SSH connection the app is already
    // reconnecting. A log where most of the red is routine is a log nobody reads.
    final c = _controller()
      ..logEntry('reconnecting', isWarning: true)
      ..logEntry('it failed', isError: true);
    await tester.pumpWidget(_host(c));
    await tester.pumpAndSettle();

    final warn = tester.widget<Icon>(find.byIcon(Icons.warning_amber_outlined));
    final error = tester.widget<Icon>(find.byIcon(Icons.error_outline));
    expect(warn.color, kWarn);
    expect(error.color, kError);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
