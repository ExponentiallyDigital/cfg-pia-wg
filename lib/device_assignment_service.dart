// device_assignment_service.dart - reading and writing device-to-tunnel assignments over SSH.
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
// All the parsing lives in device_assignment.dart; this file is I/O and ordering.
//
// On stock, devices are assigned by VPN Fusion's `vpnc_dev_policy_list`. On Merlin, by VPN
// Director's rules file: [DeviceAssignmentService.merlin] reads it into the same [AssignmentState]
// and writes DEVICES' changes back to it (ID-557), so the screen works the same on both.
import 'package:dartssh2/dartssh2.dart';

import 'device_assignment.dart';
import 'device_delete.dart';
import 'device_liveness.dart';
import 'fail_closed_guard.dart';
import 'merlin_guard.dart';
import 'merlin_vpn_director.dart';
import 'router_command.dart';
import 'router_service_queue.dart';
import 'router_slot_service.dart';
import 'router_watchdog.dart' show buildLoggerCommand, shellSingleQuote;

/// Everything the assignment screen needs, read in one round trip.
class AssignmentState {
  const AssignmentState({
    required this.devices,
    required this.policies,
    required this.profiles,
    required this.defaultIndex,
    required this.rawPolicyList,
    required this.rawClientlist,
    this.parental = ParentalControls.empty,
    this.rawCustomClientlist = '',
    this.rawParental = '',
    this.guardRules,
    this.ipv6Service = '',
    this.merlin = false,
    this.lanSubnet = '',
    this.liveness,
  });

  /// What the router's live tables said when [devices] were read, or null when they weren't read (Merlin) or the read failed
  /// and [devices] come from the cache and the inventory (ID-965).
  final LivenessEvidence? liveness;

  /// This state with [list] as its devices, and everything else as it was.
  AssignmentState withDevices(List<LanDevice> list, {LivenessEvidence? evidence}) => AssignmentState(
        devices: list,
        policies: policies,
        profiles: profiles,
        defaultIndex: defaultIndex,
        rawPolicyList: rawPolicyList,
        rawClientlist: rawClientlist,
        parental: parental,
        rawCustomClientlist: rawCustomClientlist,
        rawParental: rawParental,
        guardRules: guardRules,
        ipv6Service: ipv6Service,
        merlin: merlin,
        lanSubnet: lanSubnet,
        liveness: evidence ?? liveness,
      );

  /// Read from a Merlin router: [policies], [profiles] and [defaultIndex] come from VPN Director's
  /// rules and the `wgcN_*` keys, [rawPolicyList] is the rules file and [rawClientlist] the slots.
  final bool merlin;

  /// The LAN as a network, `192.168.1.0/24`: the whole-network rule's source on Merlin.
  final String lanSubnet;

  final List<LanDevice> devices;
  final List<DevicePolicy> policies;

  /// Every `vpnc_clientlist` profile, WireGuard or not. The picker offers only the WireGuard ones,
  /// but the others must still be recognisable so a device pinned to one can be shown honestly
  /// rather than reported as unassigned.
  final List<VpncRecord> profiles;

  /// `vpnc_default_wan` - the index 6 of the default connection, or null for the plain internet.
  final int? defaultIndex;

  /// Kept verbatim for the stale-write check at apply time. See [DeviceAssignmentService.apply].
  final String rawPolicyList, rawClientlist;

  /// The router's Time Scheduling, which is where a device is disabled (ID-261).
  final ParentalControls parental;

  /// Kept verbatim for the stale-write check, as the two above: `custom_clientlist` for a rename,
  /// and the five Time Scheduling keys, joined, for a device disabled or enabled.
  final String rawCustomClientlist, rawParental;

  /// `ip rule show` as read with the lists, or null when it could not be read (ID-319). DEVICES
  /// says a pinned device has no internet while its tunnel is down only if these rules say so.
  final String? guardRules;

  /// `ipv6_service` - `disabled` when the router has IPv6 off; empty when it was not read (ID-317).
  final String ipv6Service;

  /// IPv6 is on. The guard and the firmware's pins are IPv4 only, so a pinned device's IPv6 traffic
  /// leaves outside its tunnel, up or down; the app does not support IPv6 and says so here.
  bool get ipv6On => ipv6Service.isNotEmpty && ipv6Service != 'disabled';

  /// Whether the fail-closed guard holds the device at [ip] to the profile whose table is [table]:
  /// exactly one rule 90 into the guard's own table for that profile's slot, and one rule 91
  /// blackhole, read from the kernel. Null when the rules were not read (ID-319), or no profile has
  /// that table.
  bool? isGuarded(String ip, int table) {
    final rules = guardRules;
    if (rules == null) return null;
    for (final p in profiles) {
      final slot = p.slot;
      if (p.vpncStateIndex == table && slot != null) return merlin ? merlinGuardHeld(rules, ip, slot) : guardHeld(rules, ip, slot);
    }
    return null;
  }

  /// Whether [device] has no internet now, disabled in the router's Time Scheduling.
  bool isBlocked(LanDevice device) => parental.isBlocked(device.mac);

  /// The profile a device is currently on, or null when it is on the default connection.
  VpncRecord? profileFor(LanDevice device) {
    final ip = device.ip;
    if (ip == null) return null;
    final idx = assignedIndexFor(policies, ip);
    if (idx == null) return null;
    for (final p in profiles) {
      if (p.vpncStateIndex == idx) return p;
    }
    return null;
  }
}

/// Whether `ip rule show` output [rules] holds the fail-closed guard for [ip] pinned to [slot]:
/// exactly one rule 90 into the guard's own table for that slot, and one rule 91 blackhole (ID-319,
/// ID-332, ID-364).
bool guardHeld(String rules, String ip, int slot) {
  final lines = rules.split('\n').map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim());
  final r90 = lines.where((l) => l == '90: from $ip lookup ${guardTableForSlot(slot)}').length;
  final r91 = lines.where((l) => l == '91: from $ip blackhole').length;
  return r90 == 1 && r91 == 1;
}

/// Whether `ip rule show` output [rules] holds exactly one rule 91 blackhole for [ip]: all the guard
/// keeps for a device pinned to a profile that no longer exists.
bool blackholeHeld(String rules, String ip) => rules
    .split('\n')
    .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
    .where((l) => l == '91: from $ip blackhole')
    .length == 1;

/// Thrown when the router's lists changed between the read and the apply.
///
/// The web interface rewrites the WHOLE of a list from the copy its page loaded, so an apply that
/// blindly wrote our version could silently undo a change made elsewhere in the meantime. README
/// section 6 records the same hazard in the other direction.
/// Everything one APPLY asks of the router (ID-041 step 4: it was 13 parameters of
/// [DeviceAssignmentService.apply]). The descriptions and names are the screen's: the service knows
/// addresses and profile indexes, and only the screen knows what the user calls them.
class ApplyRequest {
  const ApplyRequest({
    required this.changes,
    required this.reservationsToCreate,
    this.reservationsToRemove = const {},
    this.newDefaultIndex,
    this.changeDescriptions = const [],
    this.defaultFrom = '',
    this.defaultTo = '',
    this.renames = const {},
    this.deviceTypes = const {},
    this.renameDescriptions = const [],
    this.blocks = const {},
    this.blockNames = const {},
    this.blockDescriptions = const [],
    this.ruleActions = const {},
    this.ruleDescriptions = const [],
    this.deletions = const {},
  });

  /// Stock only (ID-971): MAC to the device's name for both logs, for the stale records to delete. The caller has already put an
  /// unpin, an enable and a reservation removal for each into the other fields; this removes the records themselves.
  final Map<String, String> deletions;

  /// Device IP to the profile index 6 it should route through, or null for the default connection.
  final Map<String, int?> changes;

  /// MAC to IP, for devices that need a DHCP reservation before they can be pinned.
  final Map<String, String> reservationsToCreate;

  /// MAC to the device's name for both logs, for reservations the user chose to remove as the device leaves a tunnel (ID-811).
  final Map<String, String> reservationsToRemove;

  /// Rewrites `vpnc_default_wan` when given.
  final int? newDefaultIndex;
  final List<String> changeDescriptions;
  final String defaultFrom, defaultTo;

  /// Merlin only (ID-596): what to do to a rule of VPN Director's the app does not own, by the rule's index in the file, and each
  /// change in words for both logs.
  final Map<int, RuleAction> ruleActions;
  final List<String> ruleDescriptions;

  /// MAC to the new name, empty to clear it.
  final Map<String, String> renames;
  final Map<String, String> deviceTypes;
  final List<String> renameDescriptions;

  /// MAC to true to disable the device, false to enable it again.
  final Map<String, bool> blocks;
  final Map<String, String> blockNames;
  final List<String> blockDescriptions;

  bool get isEmpty =>
      changes.isEmpty && newDefaultIndex == null && renames.isEmpty && blocks.isEmpty && ruleActions.isEmpty && deletions.isEmpty;
}

class AssignmentConflictException implements Exception {
  const AssignmentConflictException(this.what);
  final String what;

  @override
  String toString() => 'The router changed while you were editing ($what). '
      'Nothing was written, and your staged changes have been cleared. '
      'The list has been refreshed - make the change again if you still want it.';
}

/// Thrown before anything is written when, on Merlin, a device would be pinned to a tunnel in a
/// higher-numbered slot than the default connection's. VPN Director numbers its rules by slot, lowest
/// first, so the whole-network rule would win and the pin would be ignored without a word (ID-556).
class MerlinPrecedenceException implements Exception {
  const MerlinPrecedenceException(this.names);
  final List<String> names;

  @override
  String toString() => 'Nothing was applied. On Merlin a device can be pinned only to a tunnel in a slot numbered '
      "at or below the default connection's: ${joinNames(names)} would be ignored, and go through the default "
      'instead. Put your main VPN, the default, in the highest-numbered slot you use (README 5.2.1), or pin '
      '${names.length == 1 ? 'it' : 'them'} to another tunnel.';
}

/// Thrown before anything is written when, on Merlin, the default connection is to change and the
/// LAN's network can't be worked out from `lan_ipaddr` and `lan_netmask`. The default is a VPN
/// Director rule for that network, so there is nothing to write it for. Until build 581 the change
/// was skipped without a word, and the log said "Default connection set" (ID-601).
class MerlinNoSubnetException implements Exception {
  const MerlinNoSubnetException();

  @override
  String toString() => "Nothing was applied. The app couldn't work out your LAN's network from the router's address "
      'and netmask, and on Merlin the default connection is a VPN Director rule for that network. Check LAN > LAN IP in '
      "the router's web interface, then open DEVICES again.";
}

/// What REFRESH came to (ID-965): the router scanned, declined to (its firmware allows a scan only once every ten minutes), or has
/// no scanner running.
enum ScanOutcome { scanned, declined, notRunning }

/// Reads the router's DHCP reservations, before a change and after it.
const String _kReadStaticlist = 'nvram get dhcp_staticlist';

/// Reads the names the user gave devices, which a rename and a delete both rewrite.
const String _kReadNames = 'nvram get custom_clientlist';

/// The scanner's pid while waiting for the router to start it again. `pidof` exits 1 while it is down, which the app log would show
/// as a failed command five times in a normal delete (seen 2026-12-21), so the wait asks in a way that always exits 0.
const String _kScannerPid = 'pidof networkmap || true';

class DeviceAssignmentService {
  DeviceAssignmentService(
    this.client, {
    this.onLog,
    this.pollInterval = const Duration(seconds: 2),
    this.maxPolls = 40,
    this.merlin = false,
    this.scanPollInterval = const Duration(seconds: 1),
  });

  /// How often REFRESH looks at the scanner's state while it waits (ID-965). Tests inject zero.
  final Duration scanPollInterval;

  final SSHClient client;

  /// The router runs Merlin: assignments are VPN Director rules, not VPN Fusion's list (ID-557).
  final bool merlin;
  final void Function(String message, {bool isError, bool isSuccess, bool isWarning})? onLog;

  /// How the default-connection sequence waits for each `service` call to finish. `notify_rc`
  /// QUEUES the call and returns immediately, so issuing the next step straight away races it -
  /// which is exactly what happened on hardware: all three calls landed inside two seconds and the
  /// key was zeroed after we had written it. Tests inject zero.
  final Duration pollInterval;
  final int maxPolls;

  // Reads are tolerant: a missing /tmp file or an unset key is an ordinary state, not a fault, and
  // the join is written to degrade on either. Writes go through the strict path and throw.
  Future<String> _read(String cmd) async =>
      (await runRouterCommand(client, cmd, allowFailure: true, onLog: onLog)).stdout;

  Future<String> _run(String cmd) async => (await runRouterCommand(client, cmd, onLog: onLog)).stdout;

  /// A `service` call through the router's one-at-a-time queue, the way MANAGE makes them: a ghost
  /// marker cleared first, so the call is not silently dropped after 15 seconds, and the call
  /// finished before the next one is made (ID-214).
  Future<void> _service(String name) async {
    final queue = RouterServiceQueue(
      read: _read,
      run: _run,
      onLog: onLog,
      logRouter: (m) async => _read(buildLoggerCommand(m)),
      pollInterval: pollInterval,
      maxPolls: maxPolls,
    );
    await queue.clearIfStale();
    final skips = await queue.skipCount();
    await _run('service $name');
    await queue.awaitIdle();
    await queue.checkNotSkipped(skips, name);
  }

  // One marker-delimited round trip rather than seven. A phone on wifi pays for every round trip,
  // and none of these reads depends on another.
  static const String _sep = kSourceSeparator;

  /// Reads the router's lists and who is online now. [memory] is what earlier reads saw on Wi-Fi (ID-965).
  Future<AssignmentState> read({LivenessMemory? memory}) async {
    if (merlin) return _readMerlin();
    onLog?.call('Reading device list...');
    // Written out rather than looped: an `eval "\$C"` loop is shorter, but a lower-case shell
    // variable in a command string is indistinguishable from the escaped-Dart-constant mistake
    // that no_escaped_constants_test.dart exists to catch. Eight named commands are also easier
    // to read than a loop over a list of them.
    final parts = (await _read('echo "$_sep"; nvram get vpnc_clientlist; '
            'echo "$_sep"; nvram get vpnc_dev_policy_list; '
            'echo "$_sep"; nvram get vpnc_default_wan; '
            'echo "$_sep"; nvram get dhcp_staticlist; '
            'echo "$_sep"; nvram get custom_clientlist; '
            'echo "$_sep"; nvram get cfg_device_list; '
            'echo "$_sep"; cat /jffs/nmp_cl_json.js 2>/dev/null; '
            'echo "$_sep"; cat /tmp/nmp_cache.js 2>/dev/null; '
            'echo "$_sep"; $_parentalRead'
            'echo "$_sep"; ip rule show 2>/dev/null; '
            'echo "$_sep"; nvram get ipv6_service; '
            // Stock's AiMesh client list and paired nodes (ID-807): which devices are on, and which are nodes.
            'echo "$_sep"; cat /tmp/clientlist.json 2>/dev/null; '
            'echo "$_sep"; nvram get cfg_relist; '
            // Who is online now, in the same round trip (ID-965): parts 13 to 18, closed by its own separator.
            '$kLivenessCommand'))
        .split(_sep);

    String at(int i) => i + 1 < parts.length ? parts[i + 1].trim() : '';

    final clientlist = at(0);
    final policyList = at(1);
    final evidence = LivenessEvidence.fromParts([for (var i = 0; i < kLivenessParts; i++) at(13 + i)]);
    final devices = buildDeviceList(
      nmpClJson: at(6),
      nmpCache: at(7),
      customClientlist: at(4),
      dhcpStaticlist: at(3),
      cfgDeviceList: at(5),
      mesh: (clientlist: at(11), nodes: at(12)),
      liveSource: evidence == null ? null : LiveTables(evidence, memory: memory),
    );
    onLog?.call('Found ${devices.length} devices.');

    final parental = _parseParental(at(8));
    return AssignmentState(
      devices: devices,
      policies: parseDevicePolicyList(policyList),
      profiles: parseVpncClientlist(clientlist),
      defaultIndex: int.tryParse(at(2)),
      rawPolicyList: policyList,
      rawClientlist: clientlist,
      parental: parseParentalControls(parental),
      rawCustomClientlist: at(4),
      rawParental: _joinParental(parental),
      // Empty means the read failed, not that there are no rules: a router always has rule 0.
      guardRules: at(9).isEmpty ? null : at(9),
      ipv6Service: at(10),
      liveness: evidence,
    );
  }

  /// Whether the user has asked for pings out of the internet connection to be blocked for the
  /// whole network: SECURE STARTUP in SETTINGS ([kPingBlockKey], ID-348, ID-356).
  Future<bool> readPingBlock() async => (await _read('nvram get $kPingBlockKey')).trim() == '1';

  /// Whether any device is pinned to a tunnel. The guard holds the ping block only while one is.
  Future<bool> anyPinned() async => parseDevicePolicyList(await _read('nvram get vpnc_dev_policy_list'))
      .any((p) => p.isAssigned && (p.vpncIndex ?? 0) != 0);

  /// Turns the whole-network ping block on or off (ID-348), and has the guard apply it now.
  ///
  /// Returns what the router holds afterwards, read back: whether the filter's ICMP setting
  /// includes echo requests (type 8). The guard applies it only while a device is pinned, so
  /// "on" with nothing pinned reads back false.
  Future<bool> setPingBlock(bool on) async {
    await _run(on ? 'nvram set $kPingBlockKey=1' : 'nvram unset $kPingBlockKey');
    await _run('nvram commit');
    await FailClosedGuard(read: _read, run: _run, onLog: onLog).ensure(quiet: true);
    final types = (await _read('nvram get filter_lw_icmp_x')).trim().split(RegExp(r'\s+'));
    final held = types.contains('8');
    final pings = held ? 'blocked' : 'to be blocked while a device is pinned';
    await _read(buildLoggerCommand(on
        ? 'Pings out of the internet connection $pings (from the app)'
        : 'Pings out of the internet connection no longer blocked by the app'));
    return held;
  }

  // The five Time Scheduling keys as `KEY=value` lines, one read. `nvram get` prints nothing for an
  // unset key, so the name is echoed with it and a missing key still has its line.
  static final String _parentalRead = [for (final k in kParentalKeys) 'echo "$k=\$(nvram get $k)"; '].join();

  static Map<String, String> _parseParental(String block) {
    final out = <String, String>{};
    for (final line in block.split('\n')) {
      final eq = line.indexOf('=');
      if (eq > 0 && kParentalKeys.contains(line.substring(0, eq).trim())) {
        out[line.substring(0, eq).trim()] = line.substring(eq + 1).trim();
      }
    }
    return out;
  }

  static String _joinParental(Map<String, String> keys) => [for (final k in kParentalKeys) '$k=${keys[k] ?? ''}'].join('\n');

  /// Whether each of [slots] is up, and how long since its server last answered, in one round trip.
  ///
  /// For APPLY's confirmation. A tunnel that is down accepts an assignment and carries nothing, and one
  /// whose server has stopped answering looks up while carrying nothing either. Read at APPLY rather
  /// than at connect, because the list may have been open for a long time.
  Future<Map<int, TunnelHealth>> tunnelHealth(Set<int> slots) async {
    if (slots.isEmpty) return const {};
    final ordered = slots.toList()..sort();
    final parts = (await _read('${_healthCommand(ordered)}; echo "$_sep"')).split(_sep);
    return _healthFrom(parts, ordered);
  }

  /// The tunnel check's reads, each opened by a separator and none closing the last.
  static String _healthCommand(List<int> ordered) => [
        'echo "$_sep"; $kUpInterfacesCommand',
        'echo "$_sep"; date +%s',
        for (final slot in ordered) 'echo "$_sep"; wg show wgc$slot latest-handshakes 2>/dev/null',
      ].join('; ');

  static String _part(List<String> parts, int i) => i + 1 < parts.length ? parts[i + 1].trim() : '';

  static Map<int, TunnelHealth> _healthFrom(List<String> parts, List<int> ordered) => parseTunnelHealth(
        upInterfaces: _part(parts, 0),
        routerNow: _part(parts, 1),
        handshakes: {for (var i = 0; i < ordered.length; i++) ordered[i]: _part(parts, 2 + i)},
      );

  /// One quiet round trip for DEVICES' 15-second check: which of [slots] are up (as [tunnelHealth]) and, on stock, who is
  /// online now (ID-965). Writes nothing to either log. [evidence] is null on Merlin, where the live tables were not
  /// measured, and when the read gave nothing usable.
  Future<({Map<int, TunnelHealth> health, LivenessEvidence? evidence})> quietRead(Set<int> slots) async {
    final ordered = slots.toList()..sort();
    final withLiveness = !merlin;
    final health = ordered.isEmpty ? <String>[] : [_healthCommand(ordered)];
    final cmd = [...health, if (withLiveness) kLivenessCommand].join('; ');
    if (cmd.isEmpty) return (health: const <int, TunnelHealth>{}, evidence: null);
    // A health-only command still needs its closing separator, which kLivenessCommand carries itself.
    final parts = (await _read(withLiveness ? cmd : '$cmd; echo "$_sep"')).split(_sep);
    final first = ordered.isEmpty ? 0 : 2 + ordered.length;
    return (
      health: ordered.isEmpty ? const <int, TunnelHealth>{} : _healthFrom(parts, ordered),
      evidence: withLiveness
          ? LivenessEvidence.fromParts([for (var i = 0; i < kLivenessParts; i++) _part(parts, first + i)])
          : null,
    );
  }

  /// What the web interface's Refresh button does, as far as the app can (ID-965; ARCHITECTURE 6.11): sets `refresh_networkmap`
  /// and signals the scanner, then watches `networkmap_fullscan`. The scanner scans at most once in ten minutes, so the
  /// answer says whether it did. The flag the app set is unset if the scanner has not cleared it after ten seconds. Both logs
  /// get one line (CONTEXT.md section 1), and the caller reads the list again afterwards.
  Future<ScanOutcome> refreshScan() async {
    if ((await _read('pidof networkmap')).trim().isEmpty) {
      return _logScan(ScanOutcome.notRunning, 'the router\'s network scanner is not running, so nothing was sent');
    }
    try {
      return await _signalScanner();
    } catch (e) {
      await _afterFailedScan(e);
      rethrow;
    }
  }

  Future<ScanOutcome> _signalScanner() async {
    await _run('nvram set refresh_networkmap=1; killall -USR1 networkmap');
    // An accepted signal took the state off 2 within a second, and back to 2 after five seconds in one test and eight in
    // another (measured on stock, 2026-12-20), so the wait for the end allows fifteen.
    final accepted = await _pollNvram('networkmap_fullscan', (v) => v.isNotEmpty && v != '2', 4);
    if (accepted) await _pollNvram('networkmap_fullscan', (v) => v == '2', 15);
    final cleared = await _pollNvram('refresh_networkmap', (v) => v.isEmpty || v == '0', 10);
    if (!cleared) await _run('nvram unset refresh_networkmap');
    final left = cleared ? '' : ', and unset the flag it left set';
    return accepted
        ? _logScan(ScanOutcome.scanned, 'the router scanned its network$left')
        : _logScan(ScanOutcome.declined, 'the router declined to scan, as its firmware allows one only once every ten minutes$left');
  }

  /// A REFRESH that failed part way may have left `refresh_networkmap` set, and the router's web server answers from its old
  /// file while it is (ARCHITECTURE 6.11): unset it, and say so in both logs. Best effort: with the connection gone there is
  /// nothing more to do, and the caller still gets the first failure.
  Future<void> _afterFailedScan(Object error) async {
    try {
      final unset = (await _read('nvram get refresh_networkmap')).trim() == '1';
      if (unset) await _run('nvram unset refresh_networkmap');
      final line = 'DEVICES REFRESH: could not ask the router to scan${unset ? ' (unset the flag it had set)' : ''}: $error';
      onLog?.call(line, isError: true);
      await _read(buildLoggerCommand(line));
    } catch (_) {
      // the first failure is the one to report
    }
  }

  /// Waits, up to [polls] seconds, for `nvram get [key]` to satisfy [done]; whether it did.
  Future<bool> _pollNvram(String key, bool Function(String value) done, int polls) async {
    for (var i = 0; i < polls; i++) {
      if (done((await _read('nvram get $key')).trim())) return true;
      await Future<void>.delayed(scanPollInterval);
    }
    return false;
  }

  Future<ScanOutcome> _logScan(ScanOutcome outcome, String what) async {
    final line = 'DEVICES REFRESH: $what';
    onLog?.call(line, isSuccess: outcome == ScanOutcome.scanned, isWarning: outcome != ScanOutcome.scanned);
    await _read(buildLoggerCommand(line));
    return outcome;
  }

  /// Changes the default connection - the setting that decides where an unassigned device goes,
  /// and where an ASSIGNED device falls back to when its tunnel drops (ARCHITECTURE.md "vpnc_dev_policy_list - the assignment").
  ///
  /// Nothing about this sequence is guessable, and eleven probes on hardware were needed to find
  /// it. Every part of it is load-bearing:
  ///
  ///   1. `vpnc_unit` must name the TARGET's clientlist ROW, because that is the profile
  ///      `stop_vpnc` and `restart_vpnc` act on. Point it at the wrong row and the wrong tunnel is
  ///      restarted, the rule is never installed, and everything else looks like it worked.
  ///   2. `restart_default_wan` runs BEFORE the values are written. It tears the clients down and
  ///      resets `vpnc_default_wan` to 0 - which is why writing the key first always failed.
  ///   3. Only then are `vpnc_default_wan` (index 6) and `wgc_unit` (slot number) written. Three
  ///      different numbers name the same profile here; see ARCHITECTURE.md "Stock".
  ///   4. `restart_vpnc` starts the target, and THAT is what installs the pair of `ip rule`s at
  ///      priority 10000 - `from all iif br0 lookup <index 6>` and the same for br1. It runs only
  ///      when there IS a target: switching to Internet starts nothing, because the service would
  ///      otherwise start whatever profile `vpnc_unit` was last pointed at (ID-172).
  ///
  /// This is expensive: it stops and restarts tunnels, and takes about a minute. The caller must
  /// warn before calling it. Assigning a device costs nothing like this.
  Future<void> _setDefaultConnection(AssignmentState base, int index, {String from = '', String to = ''}) async {
    final row = base.profiles.indexWhere((p) => p.vpncStateIndex == index);
    final slot = row < 0 ? null : base.profiles[row].slot;
    // Internet is not a profile, so there is no target row to aim the teardown at. The tunnel
    // being replaced is, so that is what gets named instead - see the unit comment below.
    final outgoing =
        base.defaultIndex == null ? -1 : base.profiles.indexWhere((p) => p.vpncStateIndex == base.defaultIndex);
    final unit = row >= 0 ? row : outgoing;

    // Named in both logs. The default connection decides where every unassigned device goes AND
    // where an assigned one falls back to when its tunnel drops, so a change to it explains an
    // outage days later - and until now the router log said nothing at all about it, while the app
    // log said only "default connection changed", which does not say from what or to what.
    final change = from.isEmpty || to.isEmpty ? '' : ' from $from to $to';
    onLog?.call('Changing the default connection$change - tunnels will restart...');
    await _read(buildLoggerCommand('default WAN connection set$change'));
    // `vpnc_unit` holds whatever the last action left in it, and BOTH `stop_vpnc` and
    // `restart_vpnc` act on the profile it names. A switch to Internet used to write neither and
    // run both, so both acted on a stale pointer. Measured 2026-09-21: a MANAGE DISABLE had left
    // it on wgc1's row, and the restart at the end of this sequence started the tunnel the user
    // had just switched off - interface, routes and DNS rules all up, while `vpnc_clientlist` still
    // read disabled and the router's own WebUI still said Disconnected (ID-172).
    if (unit >= 0) {
      await _run('nvram set vpnc_unit=$unit');
      await _service('stop_vpnc');
      final stopping = base.profiles[unit].slot;
      if (stopping != null) await _awaitInterface('wgc$stopping', up: false);
    }

    // Waiting for this one is not optional. `restart_default_wan` resets the key to 0 as it runs,
    // so writing the values before it has finished means writing them into the path of the thing
    // that clears them.
    await _service('restart_default_wan');
    await _awaitKeyCleared();

    if (index != 0 && slot != null) {
      await _run('nvram set vpnc_default_wan=$index');
      await _run('nvram set wgc_unit=$slot');
      await _run('nvram commit');
    }

    // Only a tunnel needs starting, and `restart_vpnc` starts whichever profile `vpnc_unit` names.
    // Internet has none, so the call is skipped rather than left to act on the pointer.
    if (slot != null) {
      await _service('restart_vpnc');
      await _awaitInterface('wgc$slot', up: true);
    }
    await _restartOutgoingDefault(base, outgoing: outgoing, row: row);
    await _reportDefaultSet(index, change);
  }

  /// The tunnel that WAS the default has to be running again at the end, if it is still switched on.
  /// Switching to Internet stopped it and nothing started it: its watchdog found it down two minutes
  /// later and rebuilt it, and without one it stayed down with its pinned devices offline (ID-220).
  /// Switching to another tunnel, `restart_default_wan` stops the default's own tunnel, so there it is
  /// checked rather than assumed - that case has not been measured. A switched-off one stays off
  /// (ID-172).
  Future<void> _restartOutgoingDefault(AssignmentState base, {required int outgoing, required int row}) async {
    if (outgoing < 0 || outgoing == row || !base.profiles[outgoing].active || base.profiles[outgoing].slot == null) return;
    final restarting = base.profiles[outgoing].slot!;
    if (row < 0 || !(await _read(kUpInterfacesCommand)).contains('wgc$restarting')) {
      await _run('nvram set vpnc_unit=$outgoing');
      await _service('restart_vpnc');
      await _awaitInterface('wgc$restarting', up: true);
    }
  }

  /// Read back before saying so (ID-333). The waits log and carry on, and a service call can be
  /// dropped, so "set" is claimed only when vpnc_default_wan names it and the priority-10000 rule sends
  /// the LAN to it - or, for Internet, when no such rule is left.
  Future<void> _reportDefaultSet(int index, String change) async {
    final key = int.tryParse((await _read('nvram get vpnc_default_wan')).trim()) ?? 0;
    final rules = await _read(kIpRuleCommand);
    final lanRule = RegExp(r'^10000:.*iif br0 lookup (\S+)', multiLine: true).firstMatch(rules)?.group(1);
    final ok = index == 0 ? (key == 0 && lanRule == null) : (key == index && lanRule == '$index');
    if (ok) {
      onLog?.call('Default connection set$change.', isSuccess: true);
    } else {
      onLog?.call(
        "The default connection was changed$change, but the router doesn't show it yet "
        '(vpnc_default_wan is $key; the LAN rule ${lanRule == null ? 'is missing' : 'points at $lanRule'}). '
        'Check the Default connection panel, and change it again if it is wrong.',
        isWarning: true,
      );
    }
  }

  /// Waits for [iface] to appear in, or vanish from, `wg show interfaces`.
  Future<void> _awaitInterface(String iface, {required bool up}) async {
    for (var i = 0; i < maxPolls; i++) {
      final present = (await _read(kUpInterfacesCommand)).contains(iface);
      if (present == up) return;
      await Future<void>.delayed(pollInterval);
    }
    // Not fatal: the caller verifies by re-reading, and a slot that is slow to come up is better
    // reported by the list than by an exception here.
    onLog?.call('$iface did not come ${up ? 'up' : 'down'} in time; continuing.', isError: true);
  }

  /// Waits for `restart_default_wan` to do its reset, which is the observable sign it has run.
  Future<void> _awaitKeyCleared() async {
    for (var i = 0; i < maxPolls; i++) {
      if ((await _read('nvram get vpnc_default_wan')).trim() == '0') return;
      await Future<void>.delayed(pollInterval);
    }
    onLog?.call('The router did not report the default connection being reset; continuing.', isError: true);
  }

  /// Removes the policy routing rules stock leaves behind when a device's assignment changes.
  ///
  /// Without this the whole feature is cosmetic: measured 2026-09-10, a device moved from wgc1 to
  /// wgc5 kept BOTH rules at priority 100, the older one matched first, and its traffic carried on
  /// leaving through wgc1 while every list on the router said wgc5. See [staleRuleTables] for the
  /// evidence and for why none of the service calls clear it.
  ///
  /// Deleting the rules directly is the light fix. `restart_net_and_phy` also works - it is what
  /// the web interface reaches for - but it bounces every switch port and re-leases the WAN, which
  /// drops every wireless client on the network. That is far too much for moving one device.
  ///
  /// Runs AFTER `restart_vpnc_dev_policy`, so it sweeps up whatever that call left in place, and
  /// repeats while it still finds something: the service is queued by `notify_rc`, so the first
  /// read can land before it has finished installing the new rule.
  ///
  /// [expected] is every device the policy list knows about and the one rule each should have -
  /// see [expectedRuleTargets]. An address the list does not mention is left alone: a rule this app
  /// cannot explain is not a rule it should delete.
  /// What the router's rules say after an APPLY, compared with what was written (ID-332).
  Future<({List<String> problems, List<String> unheld})> _readBack(List<DevicePolicy> policies, List<VpncRecord> profiles) async {
    final rules = await _read(kIpRuleCommand);
    // Table index to slot, for the WireGuard profiles: the guard's rule 90 names the slot's own table.
    final slotFor = {
      for (final p in profiles)
        if (p.protocol == 'WireGuard' && p.vpncStateIndex != null && p.slot != null) p.vpncStateIndex!: p.slot!,
    };
    final problems = <String>[], unheld = <String>[];
    expectedRuleTargets(policies).forEach((ip, index) {
      if (staleRuleTables(rules, ip: ip, keepIndex: index).isNotEmpty) problems.add('$ip still has an old routing rule');
      final slot = slotFor[index];
      if (slot != null && !guardHeld(rules, ip, slot)) unheld.add(ip);
    });
    return (problems: problems, unheld: unheld);
  }

  Future<void> _clearStaleRules(Map<String, int?> expected) async {
    for (var pass = 0; pass < 3; pass++) {
      final rules = await _read(kIpRuleCommand);
      final deletions = <String>[];
      expected.forEach((ip, index) {
        for (final table in staleRuleTables(rules, ip: ip, keepIndex: index)) {
          // The priority is named because the guard holds a rule of the same shape at 90, and an
          // unqualified delete removes whichever matching rule comes first - the guard's.
          deletions.add('ip rule del from $ip lookup $table priority $kFirmwareRulePriority');
        }
      });
      if (deletions.isEmpty) return;
      onLog?.call('Clearing ${deletions.length} stale routing rule(s)...');
      // Tolerant: a rule that has already gone between the read and the delete is the outcome we
      // wanted, not a failure worth stopping an apply for.
      for (final cmd in deletions) {
        await _read(cmd);
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  /// Applies staged changes in one pass, in a fixed order: the stale-write check, reservations,
  /// names, disabling, then device moves and the default connection, the guard, and the read-back.
  ///
  /// Reservations: a device with no DHCP reservation gets one written here, because the policy
  /// record is keyed by IP and an unpinned address will eventually move. Measured 2026-09-08 -
  /// writing the reservation ourselves and calling only the light service pair applies the change
  /// with nothing bouncing, so the app never takes the whole-network restart the web interface
  /// does for the same job. A reservation is removed only when the user ticks it in the popup as its device leaves a tunnel
  /// (ID-811, Andrew's decision 2026-12-03, which replaced "never removed on unassign"); the device keeps its address until
  /// its lease renews.
  Future<void> apply({required AssignmentState base, required ApplyRequest request}) async {
    if (request.isEmpty) return;
    if (base.merlin) return _applyMerlin(base, request);
    final guard = FailClosedGuard(read: _read, run: _run, onLog: onLog);
    await _checkUnchanged(base, request);
    await _createReservations(request.reservationsToCreate);
    await _removeReservations(request.reservationsToRemove);
    await _applyRenames(base, request);
    await _applyBlocks(base, request);
    final written = await _applyChanges(base, request, guard);
    // After the unpin, the enable and the reservation removal above have taken what each deleted device held, and before the default
    // connection's minute of restarts (ID-971).
    await _applyDeletions(request);
    if (request.newDefaultIndex != null) {
      await _setDefaultConnection(base, request.newDefaultIndex!, from: request.defaultFrom, to: request.defaultTo);
    }
    // Again after everything else, so it sees the final state: it changes nothing when the early
    // run already did the work, and reports. A device just unpinned loses its guard, or it would be
    // blocked from the connection it was moved to (ID-213).
    final held = await guard.ensure();
    // Nothing to say when no device moved: the default connection's own line reports that change,
    // and "applied" after it would claim what the read-back may just have denied.
    final unheld = written == null ? const <String>[] : await _reportApplied(written, base);
    await _requireHeld(held, unheld, base);
  }

  /// The end of every APPLY (ID-931). The pins are written by now and can't be undone quietly, so a device the guard
  /// doesn't hold is an error that names it, in both logs and on the screen. [unheld] is what the read-back found, by
  /// address; the guard's own answer names the rest.
  Future<void> _requireHeld(GuardResult held, List<String> unheld, AssignmentState base) async {
    if (held.complete && unheld.isEmpty) return;
    final who = held.unheld.isNotEmpty ? held.unheld : _namedByAddress(unheld, base);
    final why = held.complete ? "the guard doesn't hold ${who.length} of the pinned devices" : held.shortfall;
    final said = 'The device changes are written, but $why${who.isEmpty ? '' : '. Not held: ${who.join(', ')}'}. '
        'Until it does, a device that is not held can reach the internet outside its tunnel. APPLY again, or look at DEVICES.';
    onLog?.call(said, isError: true);
    await _read(buildLoggerCommand(said));
    throw GuardIncompleteException(said);
  }

  /// Each of [addresses] with its device's name in front, or alone when no device has it.
  List<String> _namedByAddress(List<String> addresses, AssignmentState base) {
    final names = {for (final d in base.devices) if (d.ip != null) d.ip!: d.displayName};
    return [for (final ip in addresses) names[ip] == null ? ip : '${names[ip]} ($ip)'];
  }

  /// The stale-write check. Re-read and compare BEFORE touching anything, so a conflict costs
  /// nothing and the user is told rather than quietly overwritten.
  Future<void> _checkUnchanged(AssignmentState base, ApplyRequest request) async {
    onLog?.call('Checking the router has not changed...');
    if ((await _read('nvram get vpnc_dev_policy_list')).trim() != base.rawPolicyList) {
      throw const AssignmentConflictException('device assignments were changed elsewhere');
    }
    if ((await _read('nvram get vpnc_clientlist')).trim() != base.rawClientlist) {
      throw const AssignmentConflictException('the VPN profile list was changed elsewhere');
    }
    // The same for the two lists a rename and a disable rewrite whole (ID-261); a delete takes a name out of the first (ID-971).
    if ((request.renames.isNotEmpty || request.deletions.isNotEmpty) &&
        (await _read(_kReadNames)).trim() != base.rawCustomClientlist) {
      throw const AssignmentConflictException('device names were changed elsewhere');
    }
    if (request.blocks.isNotEmpty && _joinParental(_parseParental(await _read(_parentalRead))) != base.rawParental) {
      throw const AssignmentConflictException("the router's Time Scheduling was changed elsewhere");
    }
  }

  Future<void> _createReservations(Map<String, String> reservationsToCreate) async {
    if (reservationsToCreate.isEmpty) return;
    final current = await _read(_kReadStaticlist);
    var list = current.trim();
    for (final entry in reservationsToCreate.entries) {
      if (parseDhcpStaticlist(list).containsKey(entry.key.toUpperCase())) continue;
      list = '$list<${entry.key.toUpperCase()}>${entry.value}>>';
    }
    onLog?.call('Creating ${reservationsToCreate.length} DHCP reservation(s)...');
    await _run('nvram set dhcp_staticlist=${shellSingleQuote(list)}');
  }

  /// Removes the reservations the user ticked as their devices leave a tunnel (ID-811), from the list as the router holds it now,
  /// every other record byte for byte, and reads it back. Both logs name them. The service calls the device moves make apply it:
  /// on stock `restart_dnsmasq` always follows; on Merlin the caller asks for it when reservations change.
  Future<void> _removeReservations(Map<String, String> toRemove) async {
    if (toRemove.isEmpty) return;
    final current = (await _read(_kReadStaticlist)).trim();
    final next = withoutReservations(current, toRemove.keys.toSet());
    if (next == current) return;
    await _run('nvram set dhcp_staticlist=${shellSingleQuote(next)}');
    await _run('nvram commit');
    final left = parseDhcpStaticlist(await _read(_kReadStaticlist));
    final gone = [for (final e in toRemove.entries) if (!left.containsKey(e.key.toUpperCase())) e.value];
    final line = 'Removed ${gone.length} DHCP reservation${gone.length == 1 ? '' : 's'}: ${gone.join(', ')}';
    onLog?.call(line);
    await _read(buildLoggerCommand(line));
    if (gone.length < toRemove.length) {
      final kept = [for (final e in toRemove.entries) if (left.containsKey(e.key.toUpperCase())) e.value];
      onLog?.call('These DHCP reservations are still on the router: ${kept.join(', ')}.', isWarning: true);
    }
  }

  /// Names first: one key, and no service call - the web interface makes none either, and the new
  /// name shows straight away (measured 2026-09-28). Logged in both logs, as a reassignment is.
  Future<void> _applyRenames(AssignmentState base, ApplyRequest request) async {
    if (request.renames.isEmpty) return;
    var list = base.rawCustomClientlist;
    request.renames.forEach((mac, name) => list = setCustomName(list, mac: mac, name: name, type: request.deviceTypes[mac]));
    await _run('nvram set custom_clientlist=${shellSingleQuote(list)}');
    await _run('nvram commit');
    for (final d in request.renameDescriptions) {
      onLog?.call(d);
      await _read(buildLoggerCommand(d));
    }
  }

  /// Deleting stale device records, stock (ID-971): their records out of the scanner's database file and the web server's cache of it
  /// in one bounded command on the router ([buildDeleteRecordsCommand]), then their names out of `custom_clientlist`, then the wait
  /// for the router to start its scanner again if it was stopped. Every exit writes to both logs. The scanner is never started by hand:
  /// that path was not tested, and a router that does not restart it says so and has to be restarted.
  Future<void> _applyDeletions(ApplyRequest request) async {
    if (request.deletions.isEmpty) return;
    try {
      await _deleteRecords(request.deletions);
    } on Object catch (e) {
      final line = e is DeviceDeleteException ? e.message : 'Could not delete the device records: $e';
      onLog?.call(line, isError: true);
      await _read(buildLoggerCommand(line));
      rethrow;
    }
  }

  Future<void> _deleteRecords(Map<String, String> deletions) async {
    final macs = [for (final m in deletions.keys) m.toUpperCase()];
    onLog?.call('Deleting ${macs.length} stale device record${macs.length == 1 ? '' : 's'}...');
    final result = parseDeleteResult(await _read(buildDeleteRecordsCommand(macs)));
    switch (result.outcome) {
      case DeleteOutcome.refused:
        throw DeviceDeleteException("Nothing was deleted from the router's device records: its device file was not as expected (${result.detail}).");
      case DeleteOutcome.stuck:
        throw const DeviceDeleteException("Nothing was deleted from the router's device records: its network scanner would not stop. Try again.");
      case DeleteOutcome.nofile || DeleteOutcome.done:
        break;
    }
    await _removeNames(macs);
    for (final name in deletions.values) {
      await _logBoth('Deleted the stale device record: $name');
    }
    if (!result.scannerStopped) return;
    final how = result.stopped == 'kill' ? 'SIGKILL, after it did not stop on SIGTERM' : 'SIGTERM';
    await _logBoth("Stopped the router's network scanner ($how) to drop ${result.inInventory} record${result.inInventory == 1 ? '' : 's'} from its table");
    await _waitForScanner();
  }

  /// Removes [macs]' records from `custom_clientlist`, read again now, every other record untouched.
  Future<void> _removeNames(List<String> macs) async {
    final list = (await _read(_kReadNames)).trim();
    // Only a record that is there is removed: setCustomName writes the whole list in its own shape, so comparing the result with
    // what was read would call a list that merely lacks the leading separator "changed" and write it for nothing (seen 2026-12-21).
    final held = [for (final mac in macs) if (list.toUpperCase().contains(mac.toUpperCase())) mac];
    if (held.isEmpty) return;
    var next = list;
    for (final mac in held) {
      next = setCustomName(next, mac: mac, name: '');
    }
    await _run('nvram set custom_clientlist=${shellSingleQuote(next)}');
    await _run('nvram commit');
  }

  /// Up to [kScannerBackPolls] looks, five scan-poll intervals apart (90 seconds), for the scanner the router starts again.
  Future<void> _waitForScanner() async {
    for (var i = 0; i < kScannerBackPolls; i++) {
      if ((await _read(_kScannerPid)).trim().isNotEmpty) {
        await _logBoth("The router started its network scanner again");
        return;
      }
      await Future<void>.delayed(scanPollInterval * 5);
    }
    throw const DeviceDeleteException(
        'The records are deleted, but the router has not started its network scanner again after 90 seconds, so its own client list and '
        "the ASUS app's will be out of date until it does. Restart the router; this app starts nothing by hand.");
  }

  Future<void> _logBoth(String line) async {
    onLog?.call(line);
    await _read(buildLoggerCommand(line));
  }

  /// Disabling and enabling a device: the router's own Time Scheduling, then `restart_firewall`,
  /// which is what turns an entry into the MAC rules that drop its traffic (measured 2026-09-28).
  Future<void> _applyBlocks(AssignmentState base, ApplyRequest request) async {
    if (request.blocks.isEmpty) return;
    final after = applyBlocks(base.parental, request.blocks, names: request.blockNames);
    for (final e in after.toNvram().entries) {
      await _run('nvram set ${e.key}=${shellSingleQuote(e.value)}');
    }
    await _run('nvram commit');
    for (final d in request.blockDescriptions) {
      onLog?.call(d);
      await _read(buildLoggerCommand(d));
    }
    await _service('restart_firewall');
  }

  /// Writes the policy list and applies it, returning what was written, or null when no device
  /// moved. Only when something actually moved: a default-connection change on its own has no
  /// business rewriting the policy list, and rewriting it would put our copy over anything that
  /// arrived between the read and here.
  Future<List<DevicePolicy>?> _applyChanges(AssignmentState base, ApplyRequest request, FailClosedGuard guard) async {
    final changes = request.changes;
    if (changes.isEmpty) return null;
    var policies = base.policies;
    changes.forEach((ip, index) => policies = setDevicePolicy(policies, ip: ip, vpncIndex: index));
    await _run(kSavePolicyListTmpCommand);
    await _run('nvram set vpnc_dev_policy_list=${shellSingleQuote(serialiseDevicePolicyList(policies))}');
    await _run('nvram commit');

    // The light pair, per ARCHITECTURE.md "Device assignment (stock)". `restart_net_and_phy` - what the web interface
    // uses for the same job - bounces every switch port and re-leases the WAN, and is not needed.
    // What is being applied, by name, one per line. "Applying..." told the reader nothing, and
    // the app log is the only record of an assignment once the screen has moved on.
    onLog?.call('Applying ${changes.length} device change${changes.length == 1 ? '' : 's'}:');
    for (final d in request.changeDescriptions) {
      onLog?.call('  $d');
      // The same line in the ROUTER log. The app log is wiped when the app exits; a reassignment
      // that explains a device's traffic weeks later has to be somewhere that survives.
      await _read(buildLoggerCommand('$d reassigned'));
    }
    // The guard straight away, before the firmware is asked for its rules (ID-292). It reads the
    // list just written, and its rules win over the firmware's, so a moved device is on its new
    // tunnel - or blocked - from here. Run last, it came about five seconds after the firmware's
    // rules (measured 2026-09-29), and meanwhile the old tunnel's guard still held the device, or
    // a device newly pinned from Internet had no guard at all. Quiet: the run at the end reports.
    await guard.ensure(quiet: true);
    await _service('restart_dnsmasq');
    await _service('restart_vpnc_dev_policy');
    // Sweep against the WHOLE policy list, not just what moved: the service re-installs a rule
    // for every record it holds, so anything left out of the sweep gains a duplicate per apply
    // (ID-183).
    await _clearStaleRules(expectedRuleTargets(policies));
    return policies;
  }

  /// Said only when the router holds it (ID-332): the firmware's rules with no stale ones left, and
  /// the guard's for every device pinned to a tunnel. The sweep gives up after three passes, and the
  /// guard can fail, and until then either still ended in "applied". Returns the devices the guard doesn't hold, which
  /// are for [_requireHeld] to report.
  Future<List<String>> _reportApplied(List<DevicePolicy> written, AssignmentState base) async {
    final (:problems, :unheld) = await _readBack(written, base.profiles);
    if (problems.isEmpty && unheld.isEmpty) {
      onLog?.call('Device assignments applied.', isSuccess: true);
    } else if (problems.isNotEmpty) {
      onLog?.call(
        "Device assignments written, but the router's rules do not match yet: ${problems.join('; ')}. "
        'APPLY again, or look at DEVICES.',
        isWarning: true,
      );
    }
    return unheld;
  }

  // ----- Merlin (ID-557) -----

  /// The same state as [read], from VPN Director's rules and the `wgcN_*` keys, in one round trip.
  Future<AssignmentState> _readMerlin() async {
    onLog?.call('Reading device list...');
    final parts = (await _read('echo "$_sep"; $kMerlinSlotsCommand; '
            'echo "$_sep"; cat $kVpnDirectorRulelistPath 2>/dev/null; '
            'echo "$_sep"; nvram get lan_ipaddr; '
            'echo "$_sep"; nvram get lan_netmask; '
            'echo "$_sep"; nvram get dhcp_staticlist; '
            'echo "$_sep"; nvram get custom_clientlist; '
            'echo "$_sep"; nvram get cfg_device_list; '
            'echo "$_sep"; cat /jffs/nmp_cl_json.js 2>/dev/null; '
            'echo "$_sep"; cat /tmp/nmp_cache.js 2>/dev/null; '
            'echo "$_sep"; $_parentalRead'
            'echo "$_sep"; ip rule show 2>/dev/null; '
            'echo "$_sep"; nvram get ipv6_service; '
            'echo "$_sep"'))
        .split(_sep);
    String at(int i) => i + 1 < parts.length ? parts[i + 1].trim() : '';

    final rulelist = at(1);
    final rules = parseVpnDirectorRules(rulelist);
    final subnet = lanSubnet(at(2), at(3));
    final devices = buildDeviceList(
      nmpClJson: at(7),
      nmpCache: at(8),
      customClientlist: at(5),
      dhcpStaticlist: at(4),
      cfgDeviceList: at(6),
    );
    onLog?.call('Found ${devices.length} devices.');
    final parental = _parseParental(at(9));
    return AssignmentState(
      devices: devices,
      policies: merlinPolicies(rules),
      profiles: parseMerlinSlots(at(0)),
      defaultIndex: merlinDefaultIndex(rules, subnet),
      rawPolicyList: rulelist,
      rawClientlist: at(0),
      parental: parseParentalControls(parental),
      rawCustomClientlist: at(5),
      rawParental: _joinParental(parental),
      guardRules: at(10).isEmpty ? null : at(10),
      ipv6Service: at(11),
      merlin: true,
      lanSubnet: subnet,
    );
  }

  /// [apply] on Merlin: the same order, with VPN Director's rules file in place of VPN Fusion's list,
  /// `service restart_vpnrouting0` to apply it (measured 2026-11-14), and [MerlinGuard] in place of
  /// the stock guard. A refused pin is refused before anything is written.
  Future<void> _applyMerlin(AssignmentState base, ApplyRequest request) async {
    // The method was measured on stock only; Merlin has its own item (ID-973), and the screen offers no DELETE there.
    if (request.deletions.isNotEmpty) throw UnsupportedError('Deleting a device record is not built for Merlin yet (ID-973).');
    final guard = MerlinGuard(read: _read, run: _run, onLog: onLog);
    await _checkUnchangedMerlin(base, request);
    if (request.newDefaultIndex != null && base.lanSubnet.isEmpty) throw const MerlinNoSubnetException();
    final names = {for (final d in base.devices) if (d.ip != null) d.ip!: d.displayName};
    // The rules the user switched or deleted first, by their place in the file as it was read, then DEVICES' own changes.
    final rules = applyMerlinChanges(applyRuleActions(parseVpnDirectorRules(base.rawPolicyList), request.ruleActions),
        changes: request.changes, newDefaultIndex: request.newDefaultIndex, subnet: base.lanSubnet, names: names);
    final above = pinsAboveDefault(rules, base.lanSubnet);
    if (above.isNotEmpty) throw MerlinPrecedenceException([for (final ip in above) names[ip] ?? ip]);

    await _createReservations(request.reservationsToCreate);
    await _removeReservations(request.reservationsToRemove);
    if (request.reservationsToCreate.isNotEmpty || request.reservationsToRemove.isNotEmpty) await _service('restart_dnsmasq');
    await _applyRenames(base, request);
    await _applyBlocks(base, request);
    final moved = request.changes.isNotEmpty || request.newDefaultIndex != null || request.ruleActions.isNotEmpty;
    if (moved) {
      await _writeRules(rules);
      await _logMoves(request);
      await _service('restart_vpnrouting0');
    }
    final held = await guard.ensure();
    final unheld = moved ? await _reportAppliedMerlin(rules, base.lanSubnet) : const <String>[];
    await _requireHeld(held, unheld, base);
  }

  /// Each move, by name, in both logs, as on stock: the app log goes when the app exits, and a move
  /// that explains a device's traffic weeks later has to be in the router's.
  Future<void> _logMoves(ApplyRequest request) async {
    final n = request.changes.length;
    if (n > 0) onLog?.call('Applying $n device change${n == 1 ? '' : 's'}:');
    for (final d in request.changeDescriptions) {
      onLog?.call('  $d');
      await _read(buildLoggerCommand('$d reassigned'));
    }
    for (final d in request.ruleDescriptions) {
      onLog?.call('  $d');
      await _read(buildLoggerCommand('$d (a rule of VPN Director\'s that the app did not make)'));
    }
    if (request.newDefaultIndex != null) {
      final change = request.defaultFrom.isEmpty ? '' : ' from ${request.defaultFrom} to ${request.defaultTo}';
      onLog?.call('Default connection set$change.');
      await _read(buildLoggerCommand('default connection set$change'));
    }
  }

  /// The stale-write check on Merlin: the rules file and the slots, then the two lists a rename and a
  /// disable rewrite, as on stock.
  Future<void> _checkUnchangedMerlin(AssignmentState base, ApplyRequest request) async {
    onLog?.call('Checking the router has not changed...');
    if ((await _read('cat $kVpnDirectorRulelistPath 2>/dev/null')).trim() != base.rawPolicyList) {
      throw const AssignmentConflictException("VPN Director's rules were changed elsewhere");
    }
    if ((await _read(kMerlinSlotsCommand)).trim() != base.rawClientlist) {
      throw const AssignmentConflictException('the VPN slots were changed elsewhere');
    }
    if (request.renames.isNotEmpty && (await _read('nvram get custom_clientlist')).trim() != base.rawCustomClientlist) {
      throw const AssignmentConflictException('device names were changed elsewhere');
    }
    if (request.blocks.isNotEmpty && _joinParental(_parseParental(await _read(_parentalRead))) != base.rawParental) {
      throw const AssignmentConflictException("the router's Time Scheduling was changed elsewhere");
    }
  }

  /// The rules file, written and read back ([writeVpnDirectorRules]).
  Future<void> _writeRules(List<VpnDirectorRule> rules) => writeVpnDirectorRules(rules, read: _read, run: _run);

  /// Said only when the kernel holds it (ID-332): each device's VPN Director rule to its tunnel or
  /// the WAN, the app's hold for each pinned one, and the whole-network rule for the default. Returns the devices the app
  /// doesn't hold, for [_requireHeld].
  Future<List<String>> _reportAppliedMerlin(List<VpnDirectorRule> rules, String subnet) async {
    final now = await _read(kIpRuleCommand);
    final problems = merlinRuleProblems(rules, subnet, now);
    if (problems.isEmpty) {
      onLog?.call('Device assignments applied.', isSuccess: true);
    } else {
      onLog?.call(
        "Device assignments written, but the router's rules do not match yet: ${problems.join('; ')}. APPLY again, or "
        'look at DEVICES.',
        isWarning: true,
      );
    }
    return [
      for (final r in rules)
        if (r.isDeviceRule && r.enabled && r.wgSlot != null && !merlinGuardHeld(now, r.local, r.wgSlot!)) r.local,
    ];
  }
}
