// default_connection.dart - which tunnel is the router's default connection, and whether it is answering (ID-844).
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
// On 2026-12-12 PIA rotated the credentials of wgc5, the default connection, and for five minutes it was up and not
// answering. Every device not pinned to another tunnel had no internet, this phone included, and the app blamed PIA.
// What the app says about a failed request is right only when it knows this, so NETWORK, PIA's login and the widget
// read it here, from the router's own state, never guessed.
//
// Stock names the default connection by `vpnc_default_wan`, the index 6 of a `vpnc_clientlist` profile; Merlin by a
// whole-network VPN Director rule (merlin_vpn_director.dart). Up is `ip -o link show up`, and answering is a
// handshake within kAnsweringWithinSeconds, the bar ENABLE, the watchdog and the widget use. A tunnel switched off
// takes its rule with it ("a stopped tunnel's rule goes with it", ARCHITECTURE, 2026-09-08), so unpinned devices then
// use the internet connection: only a tunnel that is up and not answering leaves them with no internet.

import 'dart:async';
import 'l10n.dart';

import 'package:dartssh2/dartssh2.dart';

import 'merlin_vpn_director.dart';
import 'router_slot_service.dart';
import 'session_controller.dart';

const String _marker = '@@CFGPIAWG-DEFAULT@@';

/// One round trip: the firmware, both firmwares' ways of naming the default connection, and what is up and answering.
const String kDefaultConnectionCommand = "echo '$_marker'; nvram get 3rd-party; "
    "echo '$_marker'; nvram get vpnc_default_wan; "
    "echo '$_marker'; nvram get vpnc_clientlist; "
    "echo '$_marker'; cat $kVpnDirectorRulelistPath 2>/dev/null; "
    "echo '$_marker'; nvram get lan_ipaddr; "
    "echo '$_marker'; nvram get lan_netmask; "
    "echo '$_marker'; $kMerlinSlotsCommand; "
    "echo '$_marker'; $kUpInterfacesCommand; "
    "echo '$_marker'; $kHandshakeAgesCommand; "
    "echo '$_marker'";

/// The tunnel that is the router's default connection.
class DefaultTunnel {
  const DefaultTunnel({required this.slot, this.region = '', required this.up, this.handshakeAgeSeconds});

  final int slot;
  final String region;

  /// The interface is up.
  final bool up;

  /// Seconds since its last handshake; null when it has had none.
  final int? handshakeAgeSeconds;

  /// `wgc5:pia-aus_melbourne`.
  String get label => slotLabel(slot, region);

  /// Up, with a handshake within [kAnsweringWithinSeconds].
  bool get answering => up && handshakeAgeSeconds != null && handshakeAgeSeconds! <= kAnsweringWithinSeconds;

  /// Up and not answering: every device not pinned to another tunnel has no internet, name lookups included.
  bool get deadEnd => up && !answering;

  /// "wgc5:pia-aus_melbourne, the router's default connection, isn't answering", when [deadEnd]; null otherwise.
  String? get problem => deadEnd ? currentL10n.defaultDeadEnd(label) : null;
}

/// The slot of the default connection from its parts, or null for the internet connection or when it can't be read.
/// [defaultWan] is stock's `vpnc_default_wan`; Merlin's is the whole-network rule in [rulelist] for the LAN.
int? defaultSlotFrom({
  required bool merlin,
  String defaultWan = '',
  String clientlist = '',
  String rulelist = '',
  String lanIp = '',
  String lanMask = '',
}) {
  if (merlin) return defaultRuleFor(parseVpnDirectorRules(rulelist), lanSubnet(lanIp, lanMask))?.wgSlot;
  final index = int.tryParse(defaultWan.trim());
  if (index == null || index == 0) return null;
  for (final p in parseVpncClientlist(clientlist)) {
    if (p.vpncStateIndex == index && p.slot != null) return p.slot;
  }
  return null;
}

/// The default connection's tunnel from [kDefaultConnectionCommand]'s output, or null when the default is the
/// internet connection, or the output can't be read.
DefaultTunnel? parseDefaultConnection(String raw) {
  final parts = raw.split(_marker);
  String at(int i) => i + 1 < parts.length ? parts[i + 1].trim() : '';
  final merlin = at(0) == 'merlin';
  final slot = defaultSlotFrom(
    merlin: merlin,
    defaultWan: at(1),
    clientlist: at(2),
    rulelist: at(3),
    lanIp: at(4),
    lanMask: at(5),
  );
  if (slot == null) return null;
  final profiles = merlin ? parseMerlinSlots(at(6)) : parseVpncClientlist(at(2));
  final region = profiles.where((p) => p.slot == slot).map((p) => p.desc).firstOrNull ?? '';
  return DefaultTunnel(
    slot: slot,
    region: region,
    up: RegExp('wgc$slot(?![0-9])').hasMatch(at(7)),
    handshakeAgeSeconds: parseHandshakeAges(at(8))[slot],
  );
}

/// Whether [slot] is the default connection, from [kDefaultConnectionCommand]'s output, or null when that can't be told:
/// a reply cut short, or values that make no sense. Unlike [parseDefaultConnection], which only explains a failure,
/// this one decides a warning, so what can't be read is never taken for the internet connection (ID-1302).
bool? parseIsDefault(String raw, int slot) {
  final parts = raw.split(_marker);
  if (parts.length != _marker.allMatches(kDefaultConnectionCommand).length + 1) return null;
  String at(int i) => parts[i + 1].trim();
  if (at(0) == 'merlin') {
    final rules = parseVpnDirectorRules(at(3));
    if (rules.isEmpty) return false;
    final subnet = lanSubnet(at(4), at(5));
    return subnet.isEmpty ? null : defaultRuleFor(rules, subnet)?.wgSlot == slot;
  }
  if (at(1).isEmpty) return false; // never set: the internet connection
  final index = int.tryParse(at(1));
  if (index == null) return null;
  return index != 0 && index == vpncStateIndexForSlot(parseVpncClientlist(at(2)), slot);
}

/// [parseIsDefault], read over [client]; null when it can't be read in [limit].
Future<bool?> isDefaultConnection(SSHClient client, int slot, {Duration limit = const Duration(seconds: 10)}) async {
  try {
    return parseIsDefault(String.fromCharCodes(await client.run(kDefaultConnectionCommand).timeout(limit)), slot);
  } catch (_) {
    return null;
  }
}

/// The session's router's default connection, for PiaService.defaultConnection, as the session is when asked; null
/// when it has no router login to reuse, since asking for one to explain a failure would be worse than the failure.
/// [connect] is a test seam.
Future<DefaultTunnel?> defaultConnectionOf(SessionController c, {Future<SSHClient> Function()? connect}) async {
  if (!c.canReuseRouterSession) return null;
  return readDefaultConnection(
      c.routerSession(connect ?? () => openSshClient(c.routerIp.trim(), c.sshUsername.trim(), c.sshPassword)));
}

/// Reads the default connection over [client]. Null when it can't be read in [limit], or is the internet connection:
/// a caller asks this to explain a failure, and never waits long for it or fails because of it.
Future<DefaultTunnel?> readDefaultConnection(SSHClient client, {Duration limit = const Duration(seconds: 10)}) async {
  try {
    final raw = String.fromCharCodes(await client.run(kDefaultConnectionCommand).timeout(limit));
    return parseDefaultConnection(raw);
  } catch (_) {
    return null;
  }
}
