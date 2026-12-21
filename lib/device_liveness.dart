// device_liveness.dart - which devices are online now, from the router's live tables (ID-965).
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
// DEVICES used to take "online" from the router's cache file, which only the web server rewrites, and only when a page
// asks for the client list (ARCHITECTURE 6.11, measured on stock 3.0.0.4.388_24386 on 2026-12-20: untouched for 35 minutes
// with no page open). These are the tables that follow a device within seconds: the Wi-Fi station lists, the AiMesh client
// list's Wi-Fi bands, the neighbour table, and an ARP request to a device whose neighbour entry has gone stale. Stock only:
// nothing here was measured on Merlin (ID-965 keeps that as its remainder).
import 'dart:convert';

import 'device_assignment.dart' show LiveDeviceSource, kSourceSeparator, parseDeviceJson;

/// The cache file counts only while it is younger than this, in seconds, and only for a device nothing else covers.
const int kCacheFreshSeconds = 120;

/// A device last seen in a Wi-Fi list and missing from both now is off at once, for this many seconds, whatever its
/// neighbour entry says: the entry outlives the association by up to a minute (ARCHITECTURE 6.11).
const int kWifiMemorySeconds = 600;

/// The router's live tables in one command, six parts separated by [kSourceSeparator] (the separator also opens and closes
/// it): the router's clock and the cache's time; the AiMesh client list; each radio's station list; the neighbour table; an
/// ARP request to every STALE, DELAY or PROBE wired entry that no Wi-Fi list holds, as `ok <address>` or `no <address>` (BusyBox's
/// arping exits 0 on a reply and 1 on none, read on stock 2026-12-20); and the cache file. A device in a station list or on
/// an AiMesh Wi-Fi band is never asked, so no phone's radio is woken: the AiMesh list's `wired_mac` objects are dropped
/// first (`sed`, measured on stock 2026-12-20: 13 MACs, 3 of them wired, 10 left). Nothing here changes the router.
/// `date -r` is used because BusyBox on stock has no `stat`.
const String kLivenessCommand = 'echo "$kSourceSeparator"; date +%s; date -r /tmp/nmp_cache.js +%s 2>/dev/null; '
    'echo "$kSourceSeparator"; '
    r'C=$(cat /tmp/clientlist.json 2>/dev/null); echo "$C"; '
    'echo "$kSourceSeparator"; '
    r'W=$(for i in $(nvram get wl_ifnames); do wl -i $i assoclist 2>/dev/null; done); echo "$W"; '
    'echo "$kSourceSeparator"; '
    r'N=$(ip neigh show 2>/dev/null); echo "$N"; '
    'echo "$kSourceSeparator"; '
    r'''K=$(echo "$C" | sed 's/"wired_mac":{\("[^"]*":{[^}]*},*\)*}//g'); '''
    r'echo "$N" | { while read A X D Y M S; do [ "$D" = br0 ] || continue; case "$S" in STALE|DELAY|PROBE) ;; *) continue;; esac; '
    r'case "$A" in *:*) continue;; esac; echo "$W$K" | grep -qi "$M" && continue; '
    r'{ arping -I br0 -c1 -f -w1 "$A" >/dev/null 2>&1; case $? in 0) echo "ok $A";; 1) echo "no $A";; esac; } & done; wait; }; '
    'echo "$kSourceSeparator"; cat /tmp/nmp_cache.js 2>/dev/null; '
    'echo "$kSourceSeparator"';

/// How many of [kLivenessCommand]'s parts a read returns.
const int kLivenessParts = 6;

final RegExp _mac = RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$');
final RegExp _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

/// What a neighbour entry says about a device, from `ip neigh`.
enum NeighbourState {
  /// REACHABLE: the router has had an answer from it lately.
  fresh,

  /// STALE, DELAY or PROBE: not confirmed lately. STALE is the normal state of an idle device, so it says nothing either way,
  /// and DELAY and PROBE are what a device's entry passes through in the seconds after it stops answering, so they say nothing
  /// yet (ID-965: they were counted as on, and a device that had just gone could show online for one read).
  stale,

  /// FAILED or INCOMPLETE: the router asked and nothing answered.
  failed,
}

/// One IPv4 line of `ip neigh show`.
class NeighbourEntry {
  const NeighbourEntry(this.ip, this.state);
  final String ip;
  final NeighbourState state;
}

NeighbourState _stateOf(String word) => switch (word) {
      'REACHABLE' => NeighbourState.fresh,
      'STALE' || 'DELAY' || 'PROBE' => NeighbourState.stale,
      _ => NeighbourState.failed,
    };

/// The IPv4 lines of `ip neigh show`: entries with a MAC by MAC, and the addresses on `br0` that have none (a FAILED entry
/// carries no MAC). A line's last word is its state; `eth0`'s and the guest bridges' entries are read and their MACs
/// match nothing on the LAN.
({Map<String, NeighbourEntry> byMac, Set<String> failedIps}) parseNeighbours(String raw) {
  final byMac = <String, NeighbourEntry>{};
  final failedIps = <String>{};
  for (final line in raw.split('\n')) {
    final w = line.trim().split(RegExp(r'\s+'));
    if (w.length < 4 || !_ipv4.hasMatch(w[0])) continue;
    final state = _stateOf(w.last);
    final at = w.indexOf('lladdr');
    final mac = at > 0 && at + 1 < w.length ? w[at + 1].toUpperCase() : '';
    if (_mac.hasMatch(mac)) {
      // A device that changed address can have an entry for both: the reachable one is the address it uses now (ID-986).
      if (byMac[mac]?.state != NeighbourState.fresh || state == NeighbourState.fresh) byMac[mac] = NeighbourEntry(w[0], state);
    } else if (state == NeighbourState.failed && w.contains('br0')) {
      failedIps.add(w[0]);
    }
  }
  return (byMac: byMac, failedIps: failedIps);
}

/// The MACs in `wl assoclist` output: one `assoclist <MAC>` line for each station of each radio.
Set<String> parseStationList(String raw) => {
      for (final m in RegExp(r'([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}').allMatches(raw)) m.group(0)!.toUpperCase(),
    };

/// The MACs the AiMesh client list holds on a Wi-Fi band (`2G`, `5G`), leaving out its `wired_mac` entries: only the Wi-Fi
/// bands were measured to follow a device within 14 to 26 seconds (ARCHITECTURE 6.11).
Set<String> parseMeshWifiMacs(String raw) {
  final Object? decoded;
  try {
    decoded = raw.trim().isEmpty ? null : jsonDecode(raw);
  } catch (_) {
    return {};
  }
  if (decoded is! Map) return {};
  return {for (final node in decoded.values) ..._wifiMacsOfNode(node)};
}

/// The MACs on the Wi-Fi bands of one AiMesh node's entry: `{ "2G": { "<MAC>": {...} }, "wired_mac": {...} }`.
Set<String> _wifiMacsOfNode(Object? node) {
  if (node is! Map) return {};
  final out = <String>{};
  for (final band in node.entries) {
    final devices = band.value;
    if ('${band.key}'.startsWith('wired') || devices is! Map) continue;
    out.addAll([for (final k in devices.keys) '$k'.toUpperCase()].where(_mac.hasMatch));
  }
  return out;
}

/// `ok <address>` and `no <address>` lines to address to whether it answered.
Map<String, bool> parseProbes(String raw) {
  final out = <String, bool>{};
  for (final line in raw.split('\n')) {
    final w = line.trim().split(RegExp(r'\s+'));
    if (w.length == 2 && (w[0] == 'ok' || w[0] == 'no')) out[w[1]] = w[0] == 'ok';
  }
  return out;
}

/// What one run of [kLivenessCommand] read.
class LivenessEvidence {
  const LivenessEvidence({
    required this.now,
    required this.cacheTime,
    required this.wifi,
    required this.neighbours,
    required this.failedIps,
    required this.probes,
    required this.cache,
  });

  /// The router's clock and the cache file's modification time, in seconds; the second is null when the file is missing.
  final int now;
  final int? cacheTime;

  /// Every MAC in a station list or on an AiMesh Wi-Fi band.
  final Set<String> wifi;
  final Map<String, NeighbourEntry> neighbours;
  final Set<String> failedIps;

  /// Address to whether it answered the ARP request.
  final Map<String, bool> probes;

  /// `/tmp/nmp_cache.js`, MAC to its record.
  final Map<String, Map<String, dynamic>> cache;

  /// The cache was written under [kCacheFreshSeconds] ago on the router's clock.
  bool get cacheFresh {
    final t = cacheTime;
    return t != null && now - t < kCacheFreshSeconds;
  }

  /// The six parts of [kLivenessCommand]'s output, or null when the read did not work: no clock, or none of the three tables
  /// said anything, which is a command that failed and not a router with nobody on it.
  static LivenessEvidence? fromParts(List<String> parts) {
    if (parts.length < kLivenessParts) return null;
    final clock = parts[0].split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final now = int.tryParse(clock.isEmpty ? '' : clock[0]);
    if (now == null) return null;
    final wifi = {...parseStationList(parts[2]), ...parseMeshWifiMacs(parts[1])};
    final neigh = parseNeighbours(parts[3]);
    if (wifi.isEmpty && neigh.byMac.isEmpty && neigh.failedIps.isEmpty) return null;
    return LivenessEvidence(
      now: now,
      cacheTime: int.tryParse(clock.length > 1 ? clock[1] : ''),
      wifi: wifi,
      neighbours: neigh.byMac,
      failedIps: neigh.failedIps,
      probes: parseProbes(parts[4]),
      cache: parseDeviceJson(parts[5]),
    );
  }

  /// The cache says [mac] is on.
  bool cacheSaysOnline(String mac) => '${cache[mac]?['isOnline'] ?? ''}'.trim() == '1';
}

/// Which devices were last seen in a Wi-Fi list, and when by the router's clock. A phone leaves its radio list at once but
/// keeps a REACHABLE neighbour entry for up to a minute, so without this it would read off and then on again.
class LivenessMemory {
  final Map<String, int> _wifiSeen = {};

  /// Seen in a Wi-Fi list within [kWifiMemorySeconds] before [now].
  bool wasOnWifi(String mac, int now) => (_wifiSeen[mac] ?? -kWifiMemorySeconds - 1) >= now - kWifiMemorySeconds;

  /// Notes who is in a Wi-Fi list in [e].
  void observe(LivenessEvidence e) {
    for (final mac in e.wifi) {
      _wifiSeen[mac] = e.now;
    }
  }
}

/// [LivenessEvidence] as [buildDeviceList] reads it: [deviceOnlineNow] for "online", and the neighbour table for an address.
class LiveTables implements LiveDeviceSource {
  const LiveTables(this.evidence, {this.memory});

  final LivenessEvidence evidence;
  final LivenessMemory? memory;

  @override
  bool online(String mac, String? ip) => deviceOnlineNow(mac, ip, evidence, memory: memory);

  @override
  String? address(String mac) => evidence.neighbours[mac]?.ip;
}

/// Whether [mac], at [ip] if known, is online by [e]. First match wins:
///
///   1. In a Wi-Fi station list or on an AiMesh Wi-Fi band: on. Missing from both after being in one within
///      [kWifiMemorySeconds]: off.
///   2. A neighbour entry that is REACHABLE: on. FAILED, or no entry for the MAC and a FAILED one for its address: off.
///   3. A STALE, DELAY or PROBE entry: the ARP request's answer, when it was sent.
///   4. The cache's `isOnline`, only while the file is under [kCacheFreshSeconds] old, for a device nothing above covers.
///   5. Otherwise off. The inventory's `online` is never used: it lags by five to ten minutes (ARCHITECTURE 6.11).
bool deviceOnlineNow(String mac, String? ip, LivenessEvidence e, {LivenessMemory? memory}) {
  if (e.wifi.contains(mac)) return true;
  if (memory?.wasOnWifi(mac, e.now) ?? false) return false;
  final entry = e.neighbours[mac];
  if (entry == null) {
    if (ip != null && e.failedIps.contains(ip)) return false;
  } else if (entry.state == NeighbourState.fresh) {
    return true;
  } else if (entry.state == NeighbourState.failed) {
    return false;
  } else if (e.probes.containsKey(entry.ip)) {
    return e.probes[entry.ip]!;
  }
  return e.cacheFresh && e.cacheSaysOnline(mac);
}
