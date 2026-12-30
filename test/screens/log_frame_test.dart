// test/screens/log_frame_test.dart - search, the start of the log, download, STOP and the letter size on the three logs'
// shared frame (ID-1342), driven through APP LOG and ROUTER LOG.

import 'dart:convert';

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/log_download.dart';
import 'package:cfg_pia_wg/router_log_paging.dart';
import 'package:cfg_pia_wg/screens/log_screen.dart';
import 'package:cfg_pia_wg/screens/router_log_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/log_frame.dart';
import 'package:cfg_pia_wg/widgets/log_size_dialog.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import '../watchdog_test_utils.dart';

/// Line [i] of an invented router log.
String _line(int i) => 'Sep 27 03:00:00 cfg-pia-wg: wgc1: Watchdog started, line $i';

/// A router whose live log is [body], answering the page commands byte for byte as the router's tools would.
RecordingSSHClient _router(String body, {bool Function()? rotated, void Function()? onPage}) =>
    RecordingSSHClient(responder: (cmd) {
      final m = RegExp(r"head -c (\d+) '[^']+' 2>/dev/null \| tail -c (\d+)").firstMatch(cmd);
      if (m == null) return cmd.contains('wc -c') ? '${body.length}\n0' : '';
      if (rotated?.call() ?? false) return 'ROTATED';
      onPage?.call();
      final end = int.parse(m.group(1)!);
      return '[${body.substring(end - int.parse(m.group(2)!), end)}]';
    });

/// [_router], answering after a while as a router does, so the app draws between two answers.
class _SlowRouter extends RecordingSSHClient {
  _SlowRouter(String body, {void Function()? onPage}) : super(responder: _router(body, onPage: onPage).responder);

  @override
  Future<SSHRunResult> runWithResult(String command,
      {bool runInPty = false, bool stdout = true, bool stderr = true, Map<String, String>? environment}) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return super.runWithResult(command, runInPty: runInPty, stdout: stdout, stderr: stderr, environment: environment);
  }
}

SessionController _session() {
  final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {})
    ..routerIp = '192.168.1.1'
    ..sshUsername = 'admin'
    ..sshPassword = 'pw'
    ..routerConnected = true;
  addTearDown(c.dispose);
  return c;
}

Future<void> _show(WidgetTester tester, SessionController c, Widget screen) async {
  await tester.pumpWidget(MaterialApp(home: SessionScope(controller: c, child: Scaffold(body: screen))));
  await tester.pumpAndSettle();
}

Future<void> _routerLog(WidgetTester tester, SessionController c, RecordingSSHClient ssh) =>
    _show(tester, c, RouterLogScreen(testClientFactory: (_, _, _) async => ssh));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

ScrollController _scroll(WidgetTester tester) => tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView).last).controller!;

/// The files a download handed to the save window, by name.
Map<String, String> _saves() {
  final was = logSaver;
  addTearDown(() => logSaver = was);
  final saved = <String, String>{};
  logSaver = (name, bytes) async {
    saved[name] = utf8.decode(bytes);
    return Uri.parse('file:///document/primary:Download/$name');
  };
  return saved;
}

void main() {
  // Several pages of 32 KB, at about 60 bytes a line.
  final longLog = '${[for (var i = 0; i < 3000; i++) _line(i)].join('\n')}\n';
  // And several pieces of 256 KB after the newest page.
  final hugeLog = '${[for (var i = 0; i < 9000; i++) _line(i)].join('\n')}\n';

  testWidgets('an empty log has its three icons dead', (tester) async {
    await _show(tester, _session(), const LogScreen());
    for (final key in ['log_search', 'log_top', 'log_download']) {
      expect(tester.widget<IconButton>(find.byKey(Key(key))).onPressed, isNull, reason: key);
    }
  });

  testWidgets('a search counts from the newest, and the arrows walk older and newer', (tester) async {
    final c = _session()
      ..logEntry('handshake one')
      ..logEntry('nothing here')
      ..logEntry('Handshake two', isError: true);
    await _show(tester, c, const LogScreen());
    await _tap(tester, 'log_search');
    await tester.enterText(find.byKey(const Key('log_find')), 'handshake');
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    await _tap(tester, 'log_older');
    expect(find.text('2 of 2'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('log_older'))).onPressed, isNull);
    await _tap(tester, 'log_newer');
    expect(find.text('1 of 2'), findsOneWidget);

    await _tap(tester, 'log_tick_error');
    expect(find.text('1 of 1'), findsOneWidget, reason: 'words and ticks together');

    // Kept while the app runs.
    await _tap(tester, 'log_close_search');
    expect(find.byKey(const Key('log_find')), findsNothing);
    await _tap(tester, 'log_search');
    expect(tester.widget<TextField>(find.byKey(const Key('log_find'))).controller!.text, 'handshake');
    expect(c.logQuery.words, 'handshake');
  });

  testWidgets('the search box does not let the keyboard learn', (tester) async {
    await _show(tester, _session()..logEntry('x'), const LogScreen());
    await _tap(tester, 'log_search');
    final field = tester.widget<TextField>(find.byKey(const Key('log_find')));
    expect([field.autocorrect, field.enableSuggestions, field.enableIMEPersonalizedLearning], [false, false, false]);
  });

  testWidgets('a search reads the whole router log, and only then says nothing was found', (tester) async {
    final ssh = _router(longLog);
    await _routerLog(tester, _session(), ssh);
    await _tap(tester, 'log_search');
    await tester.enterText(find.byKey(const Key('log_find')), 'line 7 ');
    await tester.pumpAndSettle();
    expect(find.text('No match found'), findsOneWidget);
    expect(find.text('- start of the router log -'), findsOneWidget, reason: 'all of it was read');

    await tester.enterText(find.byKey(const Key('log_find')), 'line 7');
    await tester.pumpAndSettle();
    expect(find.text('1 of 111'), findsOneWidget, reason: 'line 7, 70 to 79 and 700 to 799');
  });

  testWidgets('the start of the router log is the first line of all of it, and the icon goes back', (tester) async {
    final ssh = _router(longLog);
    await _routerLog(tester, _session(), ssh);
    await _tap(tester, 'log_top');
    expect(_scroll(tester).offset, 0);
    expect(find.textContaining(_line(0)), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_double_arrow_down), findsOneWidget);
    await _tap(tester, 'log_top');
    expect(_scroll(tester).offset, _scroll(tester).position.maxScrollExtent);
  });

  testWidgets('a download warns first, and CANCEL reads, saves and logs nothing', (tester) async {
    final saved = _saves();
    final c = _session();
    final ssh = _router(longLog);
    await _routerLog(tester, c, ssh);
    final asked = ssh.commands.length;
    await _tap(tester, 'log_download');
    expect(find.byKey(const Key('log_download_warning')), findsOneWidget);
    await _tap(tester, 'log_download_cancel');
    expect(saved, isEmpty);
    expect(ssh.commands, hasLength(asked));
    expect(c.log.where((e) => e.message.contains('downloaded')), isEmpty);
  });

  testWidgets('a download of the router log is all of it, byte for byte, though the router goes on writing', (tester) async {
    final saved = _saves();
    final c = _session();
    var body = hugeLog;
    // Lines added between pages, as a busy router adds them.
    final ssh = RecordingSSHClient(responder: (cmd) {
      final m = RegExp(r"head -c (\d+) '[^']+' 2>/dev/null \| tail -c (\d+)").firstMatch(cmd);
      if (m == null) return cmd.contains('wc -c') ? '${hugeLog.length}\n0' : '';
      body = '$body${_line(9000)}\n';
      final end = int.parse(m.group(1)!);
      return '[${body.substring(end - int.parse(m.group(2)!), end)}]';
    });
    await _routerLog(tester, c, ssh);
    await _tap(tester, 'log_download');
    await _tap(tester, 'log_download_ok');
    expect(saved.keys.single, startsWith('router-log_'));
    expect(saved.values.single, hugeLog);
    expect(find.text('Log saved.'), findsOneWidget);
    expect(c.log.last.message, endsWith('Router log downloaded to: Downloads'), reason: 'the folder alone');
  });

  testWidgets('a rotated log stops the reading and nothing is saved', (tester) async {
    final saved = _saves();
    var rotated = false;
    final ssh = _router(longLog, rotated: () => rotated);
    await _routerLog(tester, _session(), ssh);
    rotated = true;
    await _tap(tester, 'log_download');
    await _tap(tester, 'log_download_ok');
    expect(find.textContaining('started a new log'), findsWidgets);
    expect(saved, isEmpty);
  });

  testWidgets('STOP saves nothing', (tester) async {
    final saved = _saves();
    final c = _session();
    var pages = 0;
    // STOP, pressed as the third page arrives: a fake answers too quickly for a finger.
    final ssh = _router(hugeLog, onPage: () {
      if (++pages == 2) tester.widget<LogFrame>(find.byType(LogFrame)).rest!.stop();
    });
    await _routerLog(tester, c, ssh);
    await _tap(tester, 'log_download');
    await _tap(tester, 'log_download_ok');
    expect(saved, isEmpty);
    expect(pages, 2, reason: 'the reading ended early');
  });

  testWidgets('APP LOG saves its lines as they read and names itself in the line it adds', (tester) async {
    final saved = _saves();
    final c = _session()
      ..logEntry('first')
      ..logEntry('second');
    await _show(tester, c, const LogScreen());
    await _tap(tester, 'log_download');
    await _tap(tester, 'log_download_ok');
    expect(saved.values.single, c.log.take(2).map((e) => e.message).join('\n'));
    expect(c.log.last.message, contains('App log downloaded to: '));
  });

  testWidgets('a pinch makes the letters larger, keeps them, and scrolls nothing by itself', (tester) async {
    final c = _session()..logEntry('one line');
    await _show(tester, c, const LogScreen());
    final centre = tester.getCenter(find.byType(SingleChildScrollView).last);
    final first = await tester.startGesture(centre - const Offset(40, 0), pointer: 1);
    final second = await tester.startGesture(centre + const Offset(40, 0), pointer: 2);
    await first.moveBy(const Offset(-40, 0));
    await second.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(c.logSize.value, 11, reason: 'the picture is stretched; the letters wait for the fingers to lift');
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(c.logSize.value, 22);
  });

  testWidgets('LOG DISPLAY SIZE dims OK on a number outside the limits', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(onPressed: () => showLogSizeDialog(context, 11), child: const Text('open'))),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('log_size_field')), '40');
    await tester.pump();
    expect(find.text('Enter a size from 8 to 33.'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('log_size_ok'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('log_size_field')), '22');
    await tester.pump();
    expect(find.byKey(const Key('log_size_error')), findsNothing);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('log_size_ok'))).onPressed, isNotNull);
  });

  testWidgets('each error line in ROUTER LOG has its red mark, which is in no copied or saved text', (tester) async {
    final saved = _saves();
    const body = 'Sep 27 03:00:00 cfg-pia-wg: wgc1: No handshake, rebuild failed\n';
    await _routerLog(tester, _session(), _router(body));
    final mark = tester.widget<Icon>(find.byIcon(Icons.error_outline));
    expect(mark.color, kError);
    await _tap(tester, 'log_download');
    await _tap(tester, 'log_download_ok');
    expect(saved.values.single, body);
  });

  testWidgets('a download asked for while a search is reading waits for that reading, and saves', (tester) async {
    final saved = _saves();
    var pages = 0;
    final ssh = _router(longLog, onPage: () {
      pages++;
    });
    await _routerLog(tester, _session(), ssh);
    await _tap(tester, 'log_search');
    await tester.enterText(find.byKey(const Key('log_find')), 'line 7');
    await tester.tap(find.byKey(const Key('log_download')));
    await tester.pumpAndSettle();
    await _tap(tester, 'log_download_ok');
    expect(saved.values.single, longLog);
    expect(pages, 2, reason: 'the newest page, and the rest once for both');
  });

  testWidgets('a new line leaves the reader on the thing they were at', (tester) async {
    final c = _session();
    for (var i = 0; i < 5; i++) {
      c.logEntry('handshake $i');
    }
    await _show(tester, c, const LogScreen());
    await _tap(tester, 'log_search');
    await tester.enterText(find.byKey(const Key('log_find')), 'handshake');
    await tester.pumpAndSettle();
    await _tap(tester, 'log_older');
    await _tap(tester, 'log_older');
    expect(find.text('3 of 5'), findsOneWidget);
    c.logEntry('handshake 5');
    await tester.pumpAndSettle();
    expect(find.text('4 of 6'), findsOneWidget, reason: 'the same line, one further from the newest');
  });

  testWidgets('REFRESH forgets that an earlier reading was stopped', (tester) async {
    var pages = 0;
    final ssh = _router(hugeLog, onPage: () {
      if (++pages == 2) tester.widget<LogFrame>(find.byType(LogFrame)).rest!.stop();
    });
    await _routerLog(tester, _session(), ssh);
    await _tap(tester, 'log_search');
    await tester.enterText(find.byKey(const Key('log_find')), 'line 8999');
    await tester.pumpAndSettle();
    expect(find.text('Only part of the log was searched.'), findsOneWidget);
    await _tap(tester, 'router_log_refresh');
    expect(find.text('Only part of the log was searched.'), findsNothing);
    expect(find.text('1 of 1'), findsOneWidget);
  });

  testWidgets('a long log: a pinch keeps the line between the fingers, one finger still scrolls', (tester) async {
    final c = _session();
    for (var i = 0; i < 300; i++) {
      c.logEntry('entry ${i.toString().padLeft(3, '0')}');
    }
    await _show(tester, c, const LogScreen());
    final scroll = _scroll(tester);
    scroll.jumpTo(scroll.position.maxScrollExtent / 2);
    await tester.pump();
    final before = scroll.offset;
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(scroll.offset, lessThan(before), reason: 'one finger scrolls');

    final centre = tester.getCenter(find.byType(SingleChildScrollView).last);
    final share = scroll.offset / scroll.position.maxScrollExtent;
    final first = await tester.startGesture(centre - const Offset(40, 0), pointer: 1);
    final second = await tester.startGesture(centre + const Offset(40, 0), pointer: 2);
    await first.moveBy(const Offset(-40, 0));
    await second.moveBy(const Offset(40, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(c.logSize.value, 22);
    expect(scroll.offset / scroll.position.maxScrollExtent, closeTo(share, 0.03), reason: 'the same part of the log');
  });

  testWidgets('the rest of a long log comes in a few pieces and is drawn once, with the reader where they were', (tester) async {
    var pages = 0;
    final ssh = _SlowRouter(hugeLog, onPage: () => pages++);
    await _routerLog(tester, _session(), ssh);
    final scroll = _scroll(tester);
    // What is at the top of the view, by its distance from the end, in every frame that is drawn.
    double top() => scroll.position.maxScrollExtent + scroll.position.viewportDimension - scroll.offset;
    await tester.tap(find.byKey(const Key('log_search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('log_find')), 'line 8999');
    await tester.pump();
    await tester.pump();
    final before = top();
    var grew = 0;
    var height = scroll.position.maxScrollExtent + scroll.position.viewportDimension;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(top(), closeTo(before, 1), reason: 'frame $i');
      final now = scroll.position.maxScrollExtent + scroll.position.viewportDimension;
      if (now > height + 1) grew++;
      height = now;
    }
    expect(find.text('- start of the router log -'), findsOneWidget);
    expect(find.text('1 of 1'), findsOneWidget);
    expect(pages, 1 + ((hugeLog.length - kLogPageBytes) / kLogPieceBytes).ceil(), reason: 'the newest page, then large pieces');
    expect(grew, 1);
  });

  testWidgets('a page read by scrolling moves nothing in any frame', (tester) async {
    final ssh = _SlowRouter(longLog);
    await _routerLog(tester, _session(), ssh);
    final scroll = _scroll(tester)..jumpTo(100);
    double top() => scroll.position.maxScrollExtent + scroll.position.viewportDimension - scroll.offset;
    final before = top();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(top(), closeTo(before, 1), reason: 'frame $i');
    }
    expect(scroll.offset, greaterThan(1000), reason: 'a page went in above');
  });

  testWidgets('lines are marked one by one only for a screen reader', (tester) async {
    Future<int> marks({required bool reader}) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(accessibleNavigation: reader), child: child!),
        home: SessionScope(
          key: UniqueKey(),
          controller: _session(),
          child: Scaffold(body: RouterLogScreen(testClientFactory: (_, _, _) async => _router('${_line(1)}\n${_line(2)}\n'))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('line 2'), findsOneWidget);
      return find.semantics.byPredicate((node) => node.identifier.startsWith('log_line_')).evaluate().length;
    }

    expect(await marks(reader: false), 0);
    expect(await marks(reader: true), 2);
  });

  for (final (what, answer) in [('nothing', '[]'), ('part of a piece', '[Sep 27 03:00:00 cfg-pia-')]) {
    testWidgets('a router that sends $what ends a download, and nothing is saved', (tester) async {
      final saved = _saves();
      var broken = false;
      final whole = _router(longLog);
      final ssh = RecordingSSHClient(responder: (cmd) => broken && cmd.contains('tail -c') ? answer : whole.responder!(cmd));
      await _routerLog(tester, _session(), ssh);
      broken = true;
      await _tap(tester, 'log_download');
      await _tap(tester, 'log_download_ok');
      expect(find.textContaining('no answer'), findsWidgets);
      expect(saved, isEmpty);
    });
  }

  testWidgets('what is found is tinted behind the text, and the one the reader is at lined', (tester) async {
    final c = _session()
      ..logEntry('read one')
      ..logEntry('nothing')
      ..logEntry('read two');
    await _show(tester, c, const LogScreen());
    final before = tester.widgetList<Text>(find.textContaining('nothing')).single;
    await _tap(tester, 'log_search');
    await tester.enterText(find.byKey(const Key('log_find')), 'read');
    await tester.pumpAndSettle();
    final tint = kFound.withValues(alpha: 0.1875);
    final marks = find.ancestor(of: find.textContaining('nothing'), matching: find.byType(CustomPaint)).first;
    expect(marks, paints..rect(color: tint)..rect(color: tint)..rect(color: kFound)..rect(color: kFound));
    expect(identical(tester.widgetList<Text>(find.textContaining('nothing')).single, before), isTrue, reason: 'the text is not built again');
  });
}
