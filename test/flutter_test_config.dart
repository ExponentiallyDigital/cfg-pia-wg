// test/flutter_test_config.dart - no test reaches the network (ID-858).
//
// flutter_test runs every test file inside testExecutable below. On 2026-12-12 three pia_service tests built the
// service outside their fake HTTP zone and sent requests to PIA's real servers; nothing stopped them. Every
// connection from a test now goes to this machine or fails at once, naming the host: a fake belongs in the test.
//
// Sockets (Socket.connect, Socket.startConnect, and so SSHSocket and the PIA probe) go through IOOverrides; an
// HttpClient connects through the factory set below, as https bypasses IOOverrides. A test that needs a server runs
// one on loopback. flutter_test's own HttpOverrides inside testWidgets still answer first there, as before.
import 'dart:async';
import 'dart:io';

/// Whether [host] (a String or an InternetAddress) is this machine.
bool isLocalHost(Object host) {
  if (host is InternetAddress) return host.isLoopback;
  final name = '$host'.toLowerCase();
  if (name == 'localhost') return true;
  return InternetAddress.tryParse(name)?.isLoopback ?? false;
}

SocketException _refused(Object host, int port) => SocketException(
    'A test tried to reach $host:$port. Tests may not reach the network (ID-858): give the code a fake, or run a server on loopback.');

/// Lets sockets reach this machine only.
final class LocalOnlySockets extends IOOverrides {
  @override
  Future<Socket> socketConnect(dynamic host, int port, {dynamic sourceAddress, int sourcePort = 0, Duration? timeout}) {
    if (!isLocalHost(host as Object)) return Future<Socket>.error(_refused(host, port));
    return super.socketConnect(host, port, sourceAddress: sourceAddress, sourcePort: sourcePort, timeout: timeout);
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(dynamic host, int port, {dynamic sourceAddress, int sourcePort = 0}) {
    if (!isLocalHost(host as Object)) return Future<ConnectionTask<Socket>>.error(_refused(host, port));
    return super.socketStartConnect(host, port, sourceAddress: sourceAddress, sourcePort: sourcePort);
  }
}

/// Lets an HttpClient reach this machine only, https included.
class LocalOnlyHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.connectionFactory = (uri, proxyHost, proxyPort) {
      if (!isLocalHost(uri.host)) return Future<ConnectionTask<Socket>>.error(_refused(uri.host, uri.port));
      return uri.scheme == 'https'
          ? SecureSocket.startConnect(uri.host, uri.port, context: context)
          : Socket.startConnect(uri.host, uri.port);
    };
    return client;
  }
}

/// Set globally, not for a zone: the framework runs each test body later, in zones that don't inherit the one
/// testMain declares its tests in, so a zone's overrides were seen to miss them. A zone's own overrides, as
/// testWidgets and the HTTP fakes set, still come first, and every other zone falls back to these.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  IOOverrides.global = LocalOnlySockets();
  HttpOverrides.global = LocalOnlyHttp();
  await testMain();
}
