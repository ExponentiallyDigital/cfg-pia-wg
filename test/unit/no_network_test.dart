// No test reaches the network (ID-858): test/flutter_test_config.dart turns a connection to another host into an
// error at once, and lets one to this machine through.
//
// On 2026-12-12 three pia_service tests sent requests to PIA's real servers. These use plain test(), outside
// testWidgets, whose own HttpOverrides would answer first; 203.0.113.1 is TEST-NET-3, which no one answers.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../flutter_test_config.dart' show isLocalHost;

void main() {
  test('a socket to another host fails at once, naming the rule', () async {
    final sw = Stopwatch()..start();
    await expectLater(Socket.connect('203.0.113.1', 443, timeout: const Duration(seconds: 20)),
        throwsA(isA<SocketException>().having((e) => e.message, 'message', contains('ID-858'))));
    expect(sw.elapsed, lessThan(const Duration(seconds: 5)), reason: 'refused, not timed out');
  });

  test('an https request to another host fails at once, naming the rule', () async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    addTearDown(() => client.close(force: true));
    await expectLater(client.getUrl(Uri.parse('https://www.privateinternetaccess.com/gtoken/generateToken')),
        throwsA(isA<SocketException>().having((e) => e.message, 'message', contains('ID-858'))));
  });

  test('a server on this machine is still reached, by socket and by http', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) => r.response
      ..write('ok')
      ..close());

    final socket = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
    socket.destroy();

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/'))).close();
    expect(await response.transform(const SystemEncoding().decoder).join(), 'ok');
  });

  test('this machine is localhost and the loopback addresses, and nothing else', () {
    for (final h in ['localhost', '127.0.0.1', '::1', InternetAddress.loopbackIPv4]) {
      expect(isLocalHost(h), isTrue, reason: '$h');
    }
    for (final h in ['203.0.113.1', 'www.privateinternetaccess.com', '192.168.1.1']) {
      expect(isLocalHost(h), isFalse, reason: h);
    }
  });
}
