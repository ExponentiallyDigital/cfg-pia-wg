// router_session.dart - one SSH connection to the router, shared by every action.
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// Every user action used to open its own connection: socket, handshake, password auth, a handful
// of commands, close. That is a `dropbear[NNNN]: Password auth succeeded` line in the router log
// per button press, and a full handshake's latency before anything visibly happens.
//
// The old code was not careless about it - a fresh client per action meant a dropped connection
// self-healed on the next one, which is a real property. Reuse has to replace it explicitly, and
// that is what the retry below is for: without it we would have traded log noise for intermittent
// action failures, which is a bad trade.
//
// This is an `SSHClient` itself rather than a wrapper with a `client()` getter, so nothing
// downstream had to change: the services still take an `SSHClient`, and the test fakes still
// substitute for one.

import 'dart:async';
import 'l10n.dart';
import 'router_host_keys.dart';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';


/// Errors that mean the connection is gone rather than the command being wrong.
///
/// `client.run` does not throw for a non-zero exit status - it returns whatever the command wrote -
/// so a throw is nearly always transport-level. The list is still explicit: retrying an error we do
/// not understand risks running a command twice for no reason.
bool isConnectionLost(Object error) {
  if (error is SSHStateError || error is SSHAuthAbortError) return true;
  final s = error.toString().toLowerCase();
  return s.contains('closed') || s.contains('connection reset') || s.contains('broken pipe') || s.contains('socketexception');
}

/// Plain English for a failure to reach the router, or null when the error is something else
/// (ID-108).
///
/// What the user saw with Wi-Fi off was `SocketException: Connection failed (OS Error: Network is
/// unreachable, errno = 110), address = 192.168.1.1, port = 22`. Every word of that is true and
/// none of it says the one thing worth knowing. The raw text still goes to the app log, where it
/// belongs: this is the sentence on the screen, not a replacement for the detail.
///
/// Null rather than a catch-all so a caller's own, more specific message - a missing binary, a
/// refused reconfigure - is never overwritten by a generic one.
String? routerConnectMessage(Object error, String address) {
  // Already written for the screen, and it must not be mistaken for an unreachable router (ID-308).
  if (error is RouterHostKeyChanged) return error.msg.shown;
  if (error is RouterHostKeyTooSmall) return error.msg.shown;
  final where = address.trim().isEmpty ? currentL10n.theRouter : currentL10n.theRouterAt(address.trim());
  if (error is SSHAuthFailError || error is SSHAuthAbortError) {
    return currentL10n.loginRefused(where);
  }
  final s = error.toString().toLowerCase();
  const unreachable = [
    'socketexception',
    'timeoutexception',
    'timed out',
    'network is unreachable',
    'connection refused',
    'no route to host',
    'host lookup',
    'failed host lookup',
  ];
  if (error is TimeoutException || unreachable.any(s.contains)) {
    return currentL10n.routerUnreachable(where);
  }
  return null;
}

/// How long the app may sit in the background before the shared connection is dropped.
///
/// 406 closed it the instant the app was paused. The 2026-09-06 end-to-end test showed what that
/// costs in practice: configuring a router means hopping between this app and the router's WebUI,
/// and every hop bought a fresh handshake and another `dropbear ... Password auth succeeded` line -
/// ten of them in one session, which is most of what closing per action was meant to remove.
///
/// Five minutes keeps the security intent - a session does not sit open behind a locked screen for
/// long - while a glance at another app costs nothing. A wipe still closes it immediately,
/// whatever the timer is doing.
const Duration kBackgroundSessionGrace = Duration(minutes: 5);

/// How long [RouterSession.onConnected] may hold up the first action on a connection. A check that
/// replaces two watchdog scripts and the guard is about 30 round trips; this is several times that.
const Duration kConnectedHookLimit = Duration(seconds: 90);

/// A long-lived router connection that opens on demand and survives a drop.
///
/// One instance lives on `SessionController` for as long as the app holds router credentials.
/// [close] is the session teardown, so **an action must never call it** - it would pull the
/// connection out from under the next one. A source scan in `test/unit/router_session_test.dart`
/// enforces that.
class RouterSession implements SSHClient {
  /// Opens a brand-new authenticated client. Injected so tests need no socket.
  final Future<SSHClient> Function() connect;

  final void Function(String, {bool isError, bool isSuccess, bool isWarning})? onLog;

  /// Run on each new connection before any action uses it, with the connection itself (ID-483,
  /// ID-487): it writes the router log lines kept while the router could not be reached, and checks
  /// the scripts on the router. Awaited, so nothing an action does can race it, and bounded by
  /// [kConnectedHookLimit] so a hung check cannot hold the action up for long. Whatever it throws is
  /// its own business: the action goes ahead.
  final Future<void> Function(SSHClient client)? onConnected;

  SSHClient? _client;
  Future<SSHClient>? _opening;
  bool _closed = false;

  /// Counts the closes, so a connection that was still opening when one came is closed, not kept (ID-1181).
  int _closes = 0;

  /// Set by [end]: the credentials this session holds have been wiped, and it opens nothing more.
  bool _ended = false;

  /// [kConnectedHookLimit], unless a test needs less.
  final Duration connectedHookLimit;

  RouterSession({required this.connect, this.onLog, this.onConnected, this.connectedHookLimit = kConnectedHookLimit});

  /// How many connections this session has opened. Reuse is the whole point, so it is worth being
  /// able to assert on it.
  int get connectCount => _connectCount;
  int _connectCount = 0;

  /// True while a client is held. Deliberately not `!_client!.isClosed`: that only goes true after
  /// a clean close, so a connection the router silently dropped still reports itself open. A failed
  /// command is the honest liveness test, which is what [run]'s retry is for.
  bool get isConnected => _client != null;

  /// The live client, opening one if there is none. Concurrent callers share a single open rather
  /// than racing to make two connections - the slot modal fires several actions off one tap.
  Future<SSHClient> client() {
    if (_ended) return Future.error(SSHStateError('The session has ended'));
    _closed = false;
    // Still opening, its checks included: everything waits for it, as [onConnected] says.
    final opening = _opening;
    if (opening != null) return opening;
    final existing = _client;
    if (existing != null) return Future.value(existing);
    return _opening ??= _open();
  }

  Future<SSHClient> _open() async {
    // Every connection after the first is worth a line. The drop-and-retry path below announces
    // itself, but a session the app closed on its own - the background grace expiring - did not:
    // the next action opened a fresh connection in silence, so the router's log showed a password
    // auth the app log could not account for (ID-084).
    final reopening = _connectCount > 0;
    final closes = _closes;
    try {
      final c = await connect();
      if (closes != _closes) {
        try {
          await c.close();
        } catch (_) {
          // Already gone; closing was only tidiness.
        }
        throw SSHStateError('The session was closed');
      }
      _connectCount++;
      _client = c;
      if (reopening) onLog?.call(currentL10n.sessionBack);
      final hook = onConnected;
      if (hook != null) {
        try {
          await hook(c).timeout(connectedHookLimit);
        } on TimeoutException {
          onLog?.call(currentL10n.sessionScriptCheckSlow(connectedHookLimit.inSeconds), isWarning: true);
        } catch (_) {
          // The hook reports its own failures; an action must not fail because of it.
        }
      }
      return c;
    } finally {
      _opening = null;
    }
  }

  /// Forgets the current client without waiting on it. A connection the router has already dropped
  /// can hang on close, and there is nothing to salvage.
  void _drop() {
    final dead = _client;
    _client = null;
    if (dead != null) {
      unawaited(Future(() async {
        try {
          await dead.close();
        } catch (_) {
          // Already gone; closing was only tidiness.
        }
      }));
    }
  }

  /// A client in place of [failed], which a command has just found dead.
  ///
  /// Only [failed] is dropped. Several commands often run at once on one connection - reading the
  /// router configuration sends a handful - and when it dies they all fail. Each used to drop
  /// whatever connection was current, which after the first reconnect was the NEW one, so every
  /// late failure threw away the connection the one before it had just opened: ten reconnects, and
  /// ten logins on the router, in five seconds after a watchdog deploy (ID-290). A failure on a
  /// connection already replaced just uses the replacement.
  ///
  /// The line carries the error. After the ID-290 fix a deploy still dropped three connections in
  /// a row, each about a second old, with nothing in the router's log to say why.
  Future<SSHClient> _replace(SSHClient failed, Object error) {
    if (identical(_client, failed)) {
      _drop();
      var why = error.toString().split('\n').first.trim();
      if (why.length > 120) why = '${why.substring(0, 120)}...';
      onLog?.call(currentL10n.sessionDropped(why), isWarning: true);
    }
    return client();
  }

  @override
  Future<Uint8List> run(
    String command, {
    Map<String, String>? environment,
    bool runInPty = false,
    bool stderr = true,
    bool stdout = true,
  }) async {
    final c = await client();
    try {
      return await c.run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
    } catch (e) {
      if (_closed || !isConnectionLost(e)) rethrow;
      // One reconnect, one retry. `service restart_vpnc` and `restart_firewall` can take the
      // session down mid-action, and this is what used to happen for free by connecting afresh.
      //
      // A command that had already run when the connection died will run twice. Everything sent
      // here is idempotent (`nvram set`, `cru a`, `nvram commit`) except a chunked heredoc append,
      // where a double write shows up as a byte-count mismatch in `_writeScript` and is reported
      // rather than silently accepted - and the next deploy truncates the file first anyway.
      final fresh = await _replace(c, e);
      return await fresh.run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
    }
  }

  /// Like [run], but keeps stdout and stderr apart and reports the exit code.
  ///
  /// Same one-reconnect-one-retry contract as [run] - a `service restart_vpnc` can take the
  /// session down mid-action, and a caller that now checks exit codes must not see that as the
  /// command failing.
  @override
  Future<SSHRunResult> runWithResult(
    String command, {
    bool runInPty = false,
    bool stdout = true,
    bool stderr = true,
    Map<String, String>? environment,
  }) async {
    final c = await client();
    try {
      return await c.runWithResult(command, runInPty: runInPty, stdout: stdout, stderr: stderr, environment: environment);
    } catch (e) {
      if (_closed || !isConnectionLost(e)) rethrow;
      final fresh = await _replace(c, e);
      return await fresh.runWithResult(command, runInPty: runInPty, stdout: stdout, stderr: stderr, environment: environment);
    }
  }

  /// Resolves once a client is up. `openSshClient` already awaits authentication, so reaching here
  /// at all means the router accepted the credentials.
  @override
  Future<void> get authenticated => client();

  /// Session teardown - idempotent, and safe to call on a connection that is already gone.
  ///
  /// Only `SessionController` should call this: on wipe, and when the app goes to the background
  /// (an authenticated session held open behind a locked screen is a wider exposure than
  /// credentials sitting in memory).
  /// [close], for good: what a wipe does, so an action still holding the session can't log in again (ID-1181).
  Future<void> end() {
    _ended = true;
    return close();
  }

  @override
  Future<void> close() async {
    _closed = true;
    _closes++;
    final c = _client;
    _client = null;
    _opening = null;
    if (c == null) return;
    try {
      await c.close();
    } catch (_) {
      // The router may have dropped it already; nothing to report.
    }
  }

  @override
  bool get isClosed => _client == null;

  // Nothing downstream touches the rest of the SSHClient surface (sftp, forwarding, shells), and
  // forwarding it would mean holding a client open just to hand it out.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
