// A wipe and a closed session stay wiped and closed (ID-1181): a connection still opening was left open with no owner,
// an action in flight reconnected with the wiped password, commands ran beside the connection's own checks, and the app
// log kept what a wipe says is gone.
import 'dart:async';
import 'dart:typed_data';

import 'package:cfg_pia_wg/router_session.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_drawer.dart';
import 'package:cfg_pia_wg/widgets/applying_panel.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Client implements SSHClient {
  bool closed = false;
  final commands = <String>[];

  @override
  Future<Uint8List> run(String command,
      {Map<String, String>? environment, bool runInPty = false, bool stderr = true, bool stdout = true}) async {
    commands.add(command);
    return Uint8List(0);
  }

  @override
  Future<void> close() async => closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SessionController _controller() => SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

void main() {
  test('a connection that finishes opening after a close is closed, not kept', () async {
    final client = _Client();
    final opening = Completer<SSHClient>();
    final session = RouterSession(connect: () => opening.future);
    final waiting = expectLater(session.client(), throwsA(isA<SSHStateError>()));
    await session.close();
    opening.complete(client);
    await waiting;
    expect(client.closed, isTrue);
    expect(session.isConnected, isFalse);
  });

  test('a command waits for the check that runs on a new connection', () async {
    final client = _Client();
    final check = Completer<void>();
    final session = RouterSession(connect: () async => client, onConnected: (_) => check.future);
    final first = session.run('first');
    await Future<void>.delayed(Duration.zero);
    final second = session.run('second');
    await Future<void>.delayed(Duration.zero);
    expect(client.commands, isEmpty);
    check.complete();
    await Future.wait([first, second]);
    expect(client.commands, ['first', 'second']);
  });

  test('after a wipe an action still holding the session cannot reconnect', () async {
    var connects = 0;
    final c = _controller();
    final session = c.routerSession(() async {
      connects++;
      return _Client();
    });
    await session.run('before');
    await c.wipeAll();
    await expectLater(session.run('after'), throwsA(isA<SSHStateError>()));
    expect(connects, 1);
    c.dispose();
  });

  test('a wipe empties the app log, and says it wiped', () async {
    final c = _controller()..logEntry('router 192.168.1.1 has a device called Study Tablet');
    await c.wipeAll();
    expect(c.log.map((e) => e.message).join(), isNot(contains('Study Tablet')));
    expect(c.log, isNotEmpty);
    c.dispose();
  });

  testWidgets('EXIT is refused while a change is being applied', (tester) async {
    final c = _controller()..piaPassword = 'invented';
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (ctx) {
          context = ctx;
          return const ApplyingPanel();
        }),
      ),
    ));
    unawaited(confirmAndExit(context, c));
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'the applying panel alone: no EXIT question');
    expect(c.piaPassword, 'invented');
    await tester.pumpWidget(const SizedBox());
    expect(ApplyingPanel.showing, 0);
    c.dispose();
  });
}
