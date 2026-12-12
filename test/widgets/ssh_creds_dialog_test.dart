// test/widgets/ssh_creds_dialog_test.dart - the login ABOUT, SETTINGS and ROUTER LOG share (ID-155).
//
// The login is checked while the dialog is still open, so a password manager is offered the
// credentials only once the router has accepted them, and every other screen reuses them.
import 'package:cfg_pia_wg/screens/router_log_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/ssh_creds_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

void main() {
  late SessionController c;
  setUp(() => c = SessionController(tickInterval: const Duration(hours: 1)));
  tearDown(() => c.dispose());

  Future<(String, String, String)?> open(WidgetTester tester, {required bool reachable}) async {
    (String, String, String)? result;
    await tester.pumpWidget(SessionScope(
      controller: c,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async => result = await showDialog<(String, String, String)?>(
                context: ctx,
                builder: (_) => SshCredsDialog(
                  helpAnchor: 'x',
                  initialIp: '192.168.1.1',
                  initialUser: '',
                  initialPass: '',
                  verify: (ip, user, pass) => verifyRouterLogin(c, ip, user, pass,
                      testClientFactory: (_, _, _) async =>
                          reachable ? RecordingSSHClient() : throw Exception('Connection refused')),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'SSH Username'), 'admin');
    await tester.enterText(find.widgetWithText(TextFormField, 'SSH Password'), 'pw');
    tester.testTextInput.log.clear(); // from here, only what CONTINUE sends to the platform
    await tester.tap(find.byKey(const Key('about_ssh_continue')));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('a login the router accepts closes the dialog and is kept for the session', (tester) async {
    await open(tester, reachable: true);
    expect(find.byType(SshCredsDialog), findsNothing);
    expect(c.routerConnected, isTrue);
    expect(c.canReuseRouterSession, isTrue, reason: 'MANAGE and the rest reuse it without asking');
  });

  // iOS offers to save a login only when its fields leave the screen, and Flutter's iOS engine puts
  // a still-focused field's view straight back after the save request. So the fields let go of the
  // keyboard before the save is asked for: seen on an iPhone, 2026-11-08 (ID-441).
  testWidgets('the fields let go of the keyboard before the save is asked for', (tester) async {
    await open(tester, reachable: true);
    final methods = tester.testTextInput.log.map((m) => m.method).toList();
    final save = methods.indexOf('TextInput.finishAutofillContext');
    expect(save, isNonNegative, reason: 'the router accepted it, so offer to save');
    final before = methods.sublist(0, save);
    expect(before.lastIndexOf('TextInput.clearClient'), greaterThan(before.lastIndexOf('TextInput.setClient')),
        reason: 'no field may hold the keyboard when the save is asked for');
  });

  testWidgets('a login that fails keeps the dialog open with the reason, and is not kept', (tester) async {
    await open(tester, reachable: false);
    expect(find.byType(SshCredsDialog), findsOneWidget);
    expect(find.textContaining('Could not connect to the router at 192.168.1.1'), findsOneWidget);
    expect(c.routerConnected, isFalse);
    expect(c.log.any((e) => e.message.contains('Connection refused')), isTrue, reason: 'the raw error is logged');
  });

  testWidgets('CANCEL at ROUTER LOG\'s first login goes back, not to an empty log', (tester) async {
    await tester.pumpWidget(SessionScope(
      controller: c,
      child: MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                  builder: (_) => Scaffold(body: RouterLogScreen(testClientFactory: (_, _, _) async => RecordingSSHClient())))),
              child: const Text('where the user was'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('where the user was'));
    await tester.pumpAndSettle();
    expect(find.byType(SshCredsDialog), findsOneWidget);

    await tester.tap(find.byKey(const Key('about_ssh_cancel')));
    await tester.pumpAndSettle();
    expect(find.byType(RouterLogScreen), findsNothing);
    expect(find.text('where the user was'), findsOneWidget);
  });

  // ID-853: the one copy of the login every router screen asks for, where five screens had their own.
  group('routerCredentials', () {
    // Taps a button that asks for the login, filling the prompt in if one opens: what came back, and whether it asked.
    Future<((String, String, String)?, bool asked)> ask(WidgetTester tester, {bool prompt = true, bool reuse = true}) async {
      (String, String, String)? result;
      var done = false;
      await tester.pumpWidget(SessionScope(
        controller: c,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await routerCredentials(ctx, c,
                      helpAnchor: 'x',
                      prompt: prompt,
                      reuse: reuse,
                      testClientFactory: (_, _, _) async => RecordingSSHClient());
                  done = true;
                },
                child: const Text('ask'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      final asked = find.byType(SshCredsDialog).evaluate().isNotEmpty;
      if (asked) {
        await tester.enterText(find.widgetWithText(TextFormField, 'SSH Username'), 'admin');
        await tester.enterText(find.widgetWithText(TextFormField, 'SSH Password'), 'pw');
        await tester.tap(find.byKey(const Key('about_ssh_continue')));
        await tester.pumpAndSettle();
      }
      expect(done, isTrue, reason: 'the call returned');
      return (result, asked);
    }

    void connected() => c
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;

    testWidgets('a session that can be reused is returned without a prompt', (tester) async {
      connected();
      expect(await ask(tester), (('192.168.1.1', 'admin', 'pw'), false));
    });

    testWidgets('with no session and prompt off, nothing is asked and null comes back', (tester) async {
      expect(await ask(tester, prompt: false), (null, false));
    });

    testWidgets('with no session, the login is asked for, checked and kept for the session', (tester) async {
      c.routerIp = '192.168.1.1';
      final (got, asked) = await ask(tester);
      expect(asked, isTrue);
      expect(got, ('192.168.1.1', 'admin', 'pw'));
      expect((c.routerIp, c.sshUsername, c.sshPassword), got);
      expect(c.canReuseRouterSession, isTrue);
    });

    testWidgets('reuse off asks even with a session, as NETWORK\'s login link does', (tester) async {
      connected();
      final (got, asked) = await ask(tester, reuse: false);
      expect(asked, isTrue);
      expect(got, ('192.168.1.1', 'admin', 'pw'));
    });

    testWidgets('CANCEL is a decision: null, and nothing about the session changes', (tester) async {
      await tester.pumpWidget(SessionScope(
        controller: c,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => routerCredentials(ctx, c, helpAnchor: 'x'),
                child: const Text('ask'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      expect(find.byType(SshCredsDialog), findsOneWidget);
      await tester.tap(find.byKey(const Key('about_ssh_cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(SshCredsDialog), findsNothing);
      expect(c.routerConnected, isFalse);
    });
  });
}
