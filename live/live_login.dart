// live/live_login.dart - how every live test logs in to the router: with Claude's SSH key, or with a password (ID-1282).
//
// CFG_LIVE_PASS set: the password, through openSshClient, exactly as the app does. Not set: the key, through
// openWidgetSshClient, the app's own way of logging in with one. So a live test runs with nobody at the keyboard, and one run
// with the password still shows the app's own login.
//
// The router's address and login name come from CFG_LIVE_ROUTER and CFG_LIVE_USER, and otherwise from the file
// scripts/router.sh reads, .claude/testing/router-login, which git ignores. The key stays where it is: it is read into memory,
// from WSL on the PC, and never written, printed or put in an error. The router's identity comes from the same place, so a
// login is never taken on trust.
import 'dart:io';

import 'package:cfg_pia_wg/router_host_keys.dart';
import 'package:cfg_pia_wg/router_slot_service.dart' show openSshClient, splitHostPort;
import 'package:cfg_pia_wg/widget_refresh.dart' show WidgetSshConnector, openWidgetSshClient;
import 'package:dartssh2/dartssh2.dart';

const String kLiveLoginFile = '.claude/testing/router-login';

/// Runs one line of shell where the key is: in WSL on the PC, and on a Mac in its own shell.
Future<ProcessResult> runWhereTheKeyIs(String line) =>
    Platform.isWindows ? Process.run('wsl.exe', ['-e', 'sh', '-c', line]) : Process.run('/bin/sh', ['-c', line]);

class LiveLogin {
  LiveLogin._(this.router, this.user, this._pass, this._keyPath, this._file, this.missing);

  /// The login for [env]. [file] and the seams of [open] stand in for the real ones in a test.
  factory LiveLogin.from(Map<String, String> env, {File? file}) {
    final loginFile = file ?? File(kLiveLoginFile);
    final lines = loginFile.existsSync() ? loginFile.readAsLinesSync() : const <String>[];
    String line(String name) =>
        lines.where((l) => l.startsWith('$name=')).map((l) => l.substring(name.length + 1).trim()).firstOrNull ?? '';
    String set(String name) => (env[name] ?? '').trim();

    final login = RegExp(r'^([A-Za-z0-9._-]+)@([A-Za-z0-9._-]+)$').firstMatch(line('ROUTER_LOGIN'));
    final router = set('CFG_LIVE_ROUTER').isNotEmpty ? set('CFG_LIVE_ROUTER') : login?.group(2) ?? '';
    final user = set('CFG_LIVE_USER').isNotEmpty ? set('CFG_LIVE_USER') : login?.group(1) ?? '';
    final pass = env['CFG_LIVE_PASS'] ?? '';
    final byPassword = pass.trim().isNotEmpty;
    return LiveLogin._(router, user, byPassword ? pass : null, line('ROUTER_KEY'), loginFile, [
      if (router.isEmpty) 'CFG_LIVE_ROUTER',
      if (user.isEmpty) 'CFG_LIVE_USER',
      if (!byPassword && lines.isEmpty) 'CFG_LIVE_PASS (or write ROUTER_LOGIN=name@address in $kLiveLoginFile, to use the SSH key)',
    ]);
  }

  /// `host` or `host:port`.
  final String router;
  final String user;
  final String? _pass;
  final String _keyPath;
  final File _file;

  /// What has to be set before this can log in, empty when it can.
  final List<String> missing;

  String get how => _pass == null ? 'the SSH key' : 'the password';

  File get _refused => File('${_file.path}.refused');

  /// Opens the connection. A key the router refuses is tried once: the router drops SSH from this PC for a while after a wrong
  /// name, so the refusal is noted where scripts/router.sh notes its own, and neither tries again until the login file changes.
  Future<SSHClient> open({
    Future<ProcessResult> Function(String line) shell = runWhereTheKeyIs,
    WidgetSshConnector? withKey,
    Future<SSHClient> Function(String router, String user, String pass)? withPassword,
  }) async {
    if (missing.isNotEmpty) throw StateError('set ${missing.join(', ')}');
    final pass = _pass;
    if (pass != null) {
      // A store of its own: under flutter test the app's is inert. The first run records the router's identity, and every later
      // run is checked against it.
      final keys = RouterHostKeys(directory: () async => Directory('${Directory.systemTemp.path}/cfg-pia-wg-live')..createSync());
      return withPassword != null ? withPassword(router, user, pass) : openSshClient(router, user, pass, hostKeys: keys);
    }
    if (_refused.existsSync() && !_file.lastModifiedSync().isAfter(_refused.lastModifiedSync())) {
      throw StateError('the router refused this login on ${_refused.readAsStringSync().trim()}, and it is not tried again. '
          'Correct ${_file.path}, which is what clears this');
    }
    final store = Directory.systemTemp.createTempSync('cfg-pia-wg-live-');
    try {
      final keys = RouterHostKeys(directory: () async => store);
      final target = splitHostPort(router);
      if (!await keys.record('${target.host}:${target.port}', await _recordedIdentity(shell, target.host, target.port))) {
        throw StateError("the router's identity could not be kept for the check, so nothing was tried");
      }
      final pem = await _readKey(shell);
      final connect = withKey ??
          ({required String ip, required String user, required String pem}) =>
              openWidgetSshClient(ip: ip, user: user, pem: pem, hostKeys: keys);
      return await connect(ip: router, user: user, pem: pem);
    } on SSHAuthFailError {
      _refused.writeAsStringSync('${DateTime.now().toIso8601String().substring(0, 16).replaceFirst('T', ' ')}\n');
      throw StateError('the router refused the SSH key for this login. It is not tried again until ${_file.path} is changed');
    } finally {
      store.deleteSync(recursive: true);
    }
  }

  /// The key's text. What went wrong is told by the exit code alone, since anything the command printed could be the key.
  Future<String> _readKey(Future<ProcessResult> Function(String) shell) async {
    final path = _keyPath.isEmpty ? '~/.ssh/id_ed25519' : _keyPath;
    // It goes into a command line, so nothing but what a path is made of is let through.
    if (!RegExp(r'^[A-Za-z0-9._/~-]+$').hasMatch(path)) throw StateError('ROUTER_KEY in ${_file.path} is not a plain path');
    final r = await shell('cat $path');
    final pem = '${r.stdout}';
    if (r.exitCode != 0 || !pem.contains('PRIVATE KEY')) {
      throw StateError('no SSH key could be read at $path (exit code ${r.exitCode})');
    }
    // Read here first, so an error of the SSH library's own can't carry the text on.
    try {
      SSHKeyPair.fromPem(pem);
    } catch (_) {
      throw StateError('the SSH key at $path is not one this can use: it may have a passphrase');
    }
    return pem;
  }

  /// The router's ED25519 fingerprint, as the SSH client on that side recorded it.
  Future<String> _recordedIdentity(Future<ProcessResult> Function(String) shell, String host, int port) async {
    if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(host)) throw StateError('the router address is not a plain one');
    final r = await shell("ssh-keygen -lF '${port == 22 ? host : '[$host]:$port'}'");
    final found = RegExp(r'ED25519 (SHA256:[A-Za-z0-9+/]{43})').firstMatch('${r.stdout}');
    if (found == null) {
      throw StateError("the router's identity is not on record beside the SSH key, so nothing was tried. "
          'Log in once by hand from there with ssh, and check it');
    }
    return found.group(1)!;
  }
}
