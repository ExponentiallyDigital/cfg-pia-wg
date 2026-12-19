// test/watchdog_test_utils.dart - shared SSH fake for watchdog tests.
import 'dart:convert';
import 'dart:typed_data';
import 'package:cfg_pia_wg/device_assignment.dart' show parseDevicePolicyList;
import 'package:cfg_pia_wg/fail_closed_guard.dart' show guardTableForSlot, kGuardScriptPath;
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/merlin_guard.dart' show kMerlinGuardScriptPath;
import 'package:cfg_pia_wg/router_slot_service.dart' show parseVpncClientlist;
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the detected-firmware flag for one test and restores the unset default afterwards.
///
/// The flag is a library global (see lib/firmware.dart), so a test that leaves it set will leak
/// into the next one. Every test touching router code should call this or [useMerlin].
void useFirmware(RouterFirmware firmware) {
  setRouterFirmware(firmware);
  addTearDown(resetRouterFirmware);
}

void useMerlin() => useFirmware(RouterFirmware.merlin);
void useStock() => useFirmware(RouterFirmware.stock);

/// The router clock the fake reports, for both `date +%s` and a WireGuard handshake stamp -
/// equal, so the handshake reads as having just happened.
const int kFakeNow = 1700000000;

/// A fake [SSHClient] that records every command and returns canned output.
///
/// - [responder] maps a command string to its stdout (default: empty string).
/// - [throwOn] is a list of substrings; any command containing one throws,
///   used to exercise error-handling paths.
///
/// A healthy WireGuard handshake is assumed unless a test says otherwise: `latest-handshakes` and
/// `date +%s` both answer [kFakeNow] when the responder has nothing to say, so ENABLE's handshake
/// gate passes and tests about other things stay about other things. Return `'0'` for
/// `latest-handshakes` to model a tunnel the peer never answered.
class RecordingSSHClient implements SSHClient {
  final List<String> commands = [];
  final String Function(String cmd)? responder;
  final List<String> throwOn;

  RecordingSSHClient({this.responder, this.throwOn = const []});

  /// The fail-closed guard works unless a test says otherwise (ID-931): its script answers that it holds every pinned
  /// device, and `ip rule show` then has its two rules for each device in the policy list last written. A test of a guard
  /// that doesn't hold sets this false, or answers for the script itself.
  bool guardHolds = true;

  String _guardRules() {
    final written = commands.lastWhere((c) => c.startsWith('nvram set vpnc_dev_policy_list='), orElse: () => '');
    if (written.isEmpty || !commands.contains("'$kGuardScriptPath'")) return '';
    final slots = {
      for (final p in parseVpncClientlist(responder?.call('nvram get vpnc_clientlist') ?? ''))
        if (p.protocol == 'WireGuard' && p.vpncStateIndex != null && p.slot != null) p.vpncStateIndex!: p.slot!,
    };
    return [
      for (final p in parseDevicePolicyList(written.substring(written.indexOf('=') + 1).replaceAll("'", '')))
        if (p.enabled && slots.containsKey(p.vpncIndex))
          '\n90:\tfrom ${p.ip} lookup ${guardTableForSlot(slots[p.vpncIndex]!)}\n91:\tfrom ${p.ip} blackhole',
    ].join();
  }

  @override
  Future<void> get authenticated => Future.value();

  /// Commands the fake should report as having FAILED, by substring. The exit code is 1 and the
  /// text becomes stderr, so a test can exercise the strict-write path without an SSH server.
  final Map<String, String> failWith = {};

  /// As [failWith], for a command that must match exactly: a substring can also be inside a
  /// `logger` line that names the command, which then fails a step early.
  final Map<String, String> failExactly = {};

  /// The path the app takes since 413: stdout and stderr apart, plus an exit code.
  ///
  /// [run] is kept delegating to this so the two can never disagree about what a command did.
  @override
  Future<SSHRunResult> runWithResult(
    String command, {
    bool runInPty = false,
    bool stdout = true,
    bool stderr = true,
    Map<String, String>? environment,
  }) async {
    final out = await run(command, environment: environment, runInPty: runInPty, stderr: stderr, stdout: stdout);
    for (final entry in {...failWith, ...failExactly}.entries) {
      if (failExactly.containsKey(entry.key) ? command == entry.key : command.contains(entry.key)) {
        return SSHRunResult(
          output: out,
          stdout: Uint8List(0),
          stderr: Uint8List.fromList(utf8.encode(entry.value)),
          exitCode: 1,
          exitSignal: null,
        );
      }
    }
    return SSHRunResult(output: out, stdout: out, stderr: Uint8List(0), exitCode: 0, exitSignal: null);
  }

  @override
  Future<Uint8List> run(
    String command, {
    Map<String, String>? environment,
    bool runInPty = false,
    bool stderr = true,
    bool stdout = true,
  }) async {
    commands.add(command);
    for (final t in throwOn) {
      if (command.contains(t)) {
        throw Exception('fake-fail:$t');
      }
    }
    _rememberHeredoc(command);
    _rememberEnabledSlot(command);
    var out = responder?.call(command) ?? '';
    // A slot the app has just switched on reports as up. Since 409 the watchdog deploy waits for
    // the interface before running the script, and a fake that never came up would make every
    // deploy test sit through the full poll.
    if (out.isEmpty && command == 'ip -o link show up') out = _enabledSlots.map((s) => 'wgc$s').join(' ');
    if (out.isEmpty && (command.contains('latest-handshakes') || command.contains('date +%s'))) {
      out = kFakeNow.toString();
    }
    if (guardHolds) {
      if (out.isEmpty && (command == "'$kGuardScriptPath'" || command == "'$kMerlinGuardScriptPath'")) out = 'guarded 0 of 0';
      if (command == 'ip rule show' && !out.contains('90:')) out += _guardRules();
    }
    if (out.isEmpty) out = _sizeOf(command) ?? _lastLineOf(command) ?? shownMode(command) ?? '';
    _rememberMove(command);
    return Uint8List.fromList(utf8.encode(out));
  }

  /// `chmod ... 'tmp' && mv -f 'tmp' 'path'`: the write puts its temporary file in place (ID-482).
  void _rememberMove(String command) {
    final m = RegExp(r"mv -f '([^']+)' '([^']+)'").firstMatch(command);
    if (m == null) return;
    final from = files.remove(m.group(1)!);
    if (from != null) files[m.group(2)!] = from;
  }

  /// Answers `ls -ld 'path'` with the mode the write asked for (ID-925).
  static String? shownMode(String command) => RegExp(r"^ls -ld '[^']+'").hasMatch(command) ? '-rwx------    1 root root 1 x' : null;

  /// Answers `tail -n 1 'path'` from what was written: the write checks the last line (ID-482).
  String? _lastLineOf(String command) {
    final m = RegExp(r"^tail -n 1 '([^']+)'").firstMatch(command);
    if (m == null) return null;
    final body = files[m.group(1)]?.toString() ?? '';
    final b = body.endsWith('\n') ? body.substring(0, body.length - 1) : body;
    return b.split('\n').last;
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  /// Slots switched on during this fake's lifetime, so `wg show interfaces` can answer honestly.
  final Set<int> _enabledSlots = {};
  static final _enableFlag = RegExp(r'nvram set wgc(\d)_enable=([01])');

  void _rememberEnabledSlot(String command) {
    for (final m in _enableFlag.allMatches(command)) {
      final slot = int.parse(m.group(1)!);
      m.group(2) == '1' ? _enabledSlots.add(slot) : _enabledSlots.remove(slot);
    }
  }

  /// Contents of the files written by heredoc, so `wc -c` can answer honestly - the deploy writes
  /// the script in chunks and then checks the size, and a fake that forgot would fail that check.
  final Map<String, StringBuffer> files = {};

  static final _heredoc = RegExp(r"^cat (>>?) '([^']+)' <<'WATCHDOG_EOF'\n");

  void _rememberHeredoc(String command) {
    final m = _heredoc.firstMatch(command);
    if (m == null) return;
    final body = command.substring(m.end, command.length - "WATCHDOG_EOF\n".length);
    final buf = files.putIfAbsent(m.group(2)!, StringBuffer.new);
    if (m.group(1) == '>') buf.clear();
    buf.write(body);
  }

  /// Answers `wc -c < 'path'` from what was written.
  String? _sizeOf(String command) {
    final m = RegExp(r"wc -c < '([^']+)'").firstMatch(command);
    if (m == null) return null;
    // UTF-8 bytes, as `wc -c` counts them. This used `.length`, the same character count as the code
    // under test, so the fake agreed with the bug and no test could see it (ID-136).
    return utf8.encode(files[m.group(1)]?.toString() ?? '').length.toString();
  }

  /// True if any recorded command contains [needle].
  bool ran(String needle) => commands.any((c) => c.contains(needle));

  /// The recorded commands less the files written by heredoc: a script that names a service in a
  /// comment has not run it. guard.sh mentions restart_net_and_phy and stop_vpnc (ID-364).
  List<String> get executed => [for (final c in commands) if (!_heredoc.hasMatch(c)) c];

  /// Count of recorded commands containing [needle].
  int count(String needle) => commands.where((c) => c.contains(needle)).length;
}
