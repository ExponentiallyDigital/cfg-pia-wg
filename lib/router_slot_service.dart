// router_slot_service.dart - SSH-driven WireGuard slot operations for ASUS / Merlin routers.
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
// Extracted from router_push.dart's _fetchSlots / _pushToRouter and extended for the
// "Manage router PIA WireGuard configuration" screen (spec 2.1.2): CREATE (write but leave
// disabled), ENABLE (with a connectivity check + revert-on-failure), DISABLE, DELETE, and the
// full slot-parameter read/write used by the EDIT screen (spec 3.3). The connection itself is
// owned by the caller (mirroring RouterWatchdog), so RecordingSSHClient drives these in tests.

import 'dart:async';
import 'package:dartssh2/dartssh2.dart';
import 'router_command.dart';
import 'router_ops.dart';
import 'router_service_queue.dart';
import 'firmware.dart';
import 'binary_installer.dart' show kJqBinary, kMailsendBinary;
import 'device_assignment.dart';
import 'merlin_guard.dart';
import 'merlin_vpn_director.dart';
import 'fail_closed_guard.dart';
import 'router_host_keys.dart';
import 'router_watchdog.dart' show buildLoggerCommand, isValidIpv4, shellSingleQuote;

// The per-slot WireGuard NVRAM keys (without the `wgcN_` prefix), in the order router_push.dart
// wrote them. Used for backup/restore, delete, and the parameter editor.
const List<String> kSlotNvramKeys = [
  'addr', // This is the local tunnel IP address assigned to the router by the VPN server in CIDR notation (e.g., `10.x.x.x/32`). This field is user editable.
  'alive', // The persistent keepalive interval, set to 25 (seconds) by default. This field is user editable.
  'desc', // The slot's PIA region name. This must match the actual PIA region name for the watchdog function to operate. _(include that as a comment next to this field)_. This field is user editable.
  'dns', // The two DNS servers to use. Optional, but defaults to `"9.9.9.9, 149.112.112.112"`. This field is user editable.
  'enable', // When set to `1` this enables this slot; when set to `0` this slot is disabled. This field is not user editable and its value is set by the ENABLE and DISABLE buttons in 2.1.2.
  'enforce', // When set to `1` this enables the killswitch on this slot; when set to `0` it is disabled. The killswitch blocks routed clients if the tunnel goes down. This field is user editable.
  'ep_addr', // The domain name (FQDN) or public IP address of the remote PIA WireGuard server (peer endpoint) you are connecting to. This field is user editable.
  'ep_addr_r', // If `wgcN_ep_addr` contains either a DNS name or an IP address, this is the resolved numeric IP address; if `wgcN_ep_addr` contains a direct IP address, this field will hold an identical value. This field is not user editable and is set when the interface is initialised.
  'ep_port', // The endpoint port, defaulting to `1337` for PIA. This field is user editable.
  'fw', // Set to `1` to enable the inbound firewall on this slot; set to `0` to disable it. This field is user editable.
  'mtu', // The MTU (Maximum Transmission Unit), set to `1420` by default. This field is user editable.
  'nat', // Set to `1` to enable network address translation (NAT); set to `0` to disable NAT. This field is user editable.
  'ppub', // The PIA VPN server public key. This field is user editable.
  'priv', // The PIA user's private key. This field should be rendered as an obscured input (like a password field) with a show/hide toggle, consistent with how SSH and PIA credentials are handled elsewhere in the app. This field is user editable.
  'psk', // This value is not used by PIA and is read-only for the user (reserved for a preshared key). This field is not user editable.
  'rip', // Stores the router's current external public IP address as seen by the internet. This field is not user editable.
  'aips', //The allowed IP addresses, defaults to `0.0.0.0/0`. This field is user editable.
];

// The five keys Merlin exposes that stock firmware does not (ARCHITECTURE.md). `desc` is
// absent from stock too, but the app writes it anyway as a private key of its own — the router-side
// watchdog needs the region name somewhere it can read with a bare `nvram get`, exactly as it
// already does for the extra `wgcN_wd_*` keys. Stock therefore skips only these three.
const List<String> kMerlinOnlySlotKeys = ['enforce', 'fw', 'rip'];

/// VPN Fusion runtime state the firmware writes per slot while a profile is up, and leaves behind
/// when it stops. Indexed by SLOT (`vpnc5_*` for wgc5), unlike `vpnc_unit`, which indexes the
/// vpnc_clientlist row. Stock only - Merlin does not drive WireGuard through VPN Fusion (ARCHITECTURE
/// 6.10, measured on Merlin 3004.388.13_0, 2026-11-12 to 2026-11-14).
///
/// `vpncN_dns` is deliberately not here: it survives a stop too, but was left out of the DELETE
/// sweep by choice.
const List<String> kVpncRuntimeKeys = ['dut_disc', 'sbstate_t', 'state_t'];

/// Where the app records the `vpnc_max_conn` it found before it first raised the cap, so an
/// uninstall can put that value back (ID-098). Absent means the app never touched the cap, and an
/// uninstall leaves it alone.
const String kMaxActiveVpnsPreviousKey = 'cfg_pia_wg_max_conn_prev';

/// Concurrent-tunnel cap assumed on stock when `vpnc_max_conn` cannot be read. Raising it on the
/// router is possible, but values above 2 are documented to break boot.
const int kDefaultStockMaxActiveSlots = 2;

// ─── Slot description / label ─────────────────────────────────────────────────────────
// A router can hold VPNs this app knows nothing about, so every description it writes carries a
// prefix. The description is ALSO the PIA region id the router-side watchdog looks up, so the
// script strips the prefix again before its jq `select(.id==$id)` - see regionIdFromDesc and the
// REGION line in _kWatchdogScriptTemplate. Change one and you must change the other.

/// Marks a slot description as written by this app.
const String kSlotDescPrefix = 'pia-';

/// The description to store for [regionId]. Idempotent, so re-saving a slot never compounds the
/// prefix into 'pia-pia-...'.
String slotDescFor(String regionId) {
  final id = regionId.trim();
  return (id.isEmpty || id.startsWith(kSlotDescPrefix)) ? id : '$kSlotDescPrefix$id';
}

/// The bare PIA region id behind a stored description - the inverse of [slotDescFor], and tolerant
/// of descriptions written before the prefix existed. Mirrors `${DESC#pia-}` in the router script.
String regionIdFromDesc(String desc) {
  final d = desc.trim();
  return d.startsWith(kSlotDescPrefix) ? d.substring(kSlotDescPrefix.length) : d;
}

/// How a slot is named in every app-log and router-syslog line: 'wgcN', or `wgcN:<description>`
/// once one is known, so a message says which VPN it is about.
String slotLabel(int slot, String desc) => desc.trim().isEmpty ? 'wgc$slot' : 'wgc$slot:${desc.trim()}';

/// Reads a slot's description from the router and formats it with [slotLabel].
///
/// Stock keeps the authoritative description in vpnc_clientlist index 0 - a profile created in the
/// router WebUI has no `wgcN_desc` mirror at all. Merlin has no clientlist, so `wgcN_desc` is it
/// (ARCHITECTURE 5.1 and 6.10, as above).
///
/// Best-effort by design: a label is decoration, so a failed lookup degrades to the bare 'wgcN'
/// rather than breaking the action being logged or masking the real error.
Future<String> fetchSlotLabel(int slot, Future<String> Function(String cmd) run) async {
  try {
    var desc = '';
    if (isStockFirmware) {
      for (final r in parseVpncClientlist(await run('nvram get vpnc_clientlist'))) {
        if (r.slot == slot) {
          desc = r.desc;
          break;
        }
      }
    } else {
      desc = await run('nvram get wgc${slot}_desc');
    }
    return slotLabel(slot, desc);
  } catch (_) {
    return 'wgc$slot';
  }
}

// The per-slot NVRAM keys worth writing on [firmware]: all 17 on Merlin, 13 on stock.
List<String> slotKeysFor(RouterFirmware firmware) => firmware == RouterFirmware.stock
    ? [
        for (final k in kSlotNvramKeys)
          if (!kMerlinOnlySlotKeys.contains(k)) k,
      ]
    : kSlotNvramKeys;

// ─── vpnc_clientlist (stock only; ARCHITECTURE 5.2) ───────────────────────────────────
// Stock consolidates the region name and the active flag into one delimited nvram string holding
// up to five profiles: records separated by '<' (no leading delimiter), fields by '>'.
// See ARCHITECTURE.md "Stock vpnc_clientlist" for the field schema.

// One `vpnc_clientlist` profile. Field numbers in the ARCHITECTURE.md are 1-based; [fields] is **0-based**.
class VpncRecord {
  static const int fieldCount = 12;
  static const int _descIdx = 0,
      _protocolIdx = 1,
      _slotIdx = 2,
      _routerPwd = 4,
      _activeIdx = 5,
      _iptablesIdx = 6,
      _tunnelIdx = 9,
      _wanIdx = 10,
      _tailIdx = 11;

  final List<String> fields;

  VpncRecord(List<String> fields) : fields = List.unmodifiable(_sized(fields));

  // Pads short records so field access is total; longer records keep their extra fields, since
  // the app must never discard something a future firmware appended.
  static List<String> _sized(List<String> f) =>
      f.length >= fieldCount ? List.of(f) : [...f, ...List.filled(fieldCount - f.length, '')];

  String get desc => fields[_descIdx];
  String get protocol => fields[_protocolIdx];
  int? get slot => int.tryParse(fields[_slotIdx].trim());
  bool get active => fields[_activeIdx] == '1';

  /// Index 6. Documented as an "iptables ID", but it is also what VPN Fusion uses to index this
  /// profile's runtime state keys - `vpnc9_state_t` for a record whose index 6 is 9.
  /// See [vpncStateIndexForSlot].
  int? get vpncStateIndex => int.tryParse(fields[_iptablesIdx].trim());

  // Rewrites only the two fields the app owns; everything else is carried through untouched.
  VpncRecord copyWith({String? desc, bool? active}) {
    final next = List.of(fields);
    if (desc != null) next[_descIdx] = desc;
    if (active != null) next[_activeIdx] = active ? '1' : '0';
    return VpncRecord(next);
  }

  String serialise() => fields.join('>');
}

// Builds a record for a slot that has none yet. Fields 4, 5, 8 and 9 are left empty; the
// iptables ID (index 6) follows the `10 - slot` pattern observed on stock hardware.
VpncRecord buildVpncRecord({required int slot, required String desc, required bool active}) {
  final fields = List.filled(VpncRecord.fieldCount, '');
  fields[VpncRecord._descIdx] = desc;
  fields[VpncRecord._protocolIdx] = 'WireGuard';
  fields[VpncRecord._slotIdx] = '$slot';
  fields[VpncRecord._routerPwd] = 'password';
  fields[VpncRecord._activeIdx] = active ? '1' : '0';
  fields[VpncRecord._iptablesIdx] = '${10 - slot}';
  fields[VpncRecord._tunnelIdx] = '0';
  fields[VpncRecord._wanIdx] = '0';
  fields[VpncRecord._tailIdx] = 'cfg-pia-wg';
  return VpncRecord(fields);
}

List<VpncRecord> parseVpncClientlist(String raw) => [
      for (final chunk in raw.trim().split('<'))
        if (chunk.isNotEmpty) VpncRecord(chunk.split('>')),
    ];

String serialiseVpncClientlist(List<VpncRecord> records) => records.map((r) => r.serialise()).join('<');

/// Updates the record for [slot] in place, or appends a fresh one when the slot has none.
List<VpncRecord> upsertVpncRecord(List<VpncRecord> records, {required int slot, String? desc, bool? active}) {
  final out = List.of(records);
  final idx = out.indexWhere((r) => r.slot == slot);
  if (idx >= 0) {
    out[idx] = out[idx].copyWith(desc: desc, active: active);
  } else {
    out.add(buildVpncRecord(slot: slot, desc: desc ?? '', active: active ?? false));
  }
  return out;
}

List<VpncRecord> removeVpncRecord(List<VpncRecord> records, int slot) => [
      for (final r in records)
        if (r.slot != slot) r,
    ];

/// The index VPN Fusion uses for [slot]'s runtime state keys (`vpnc<N>_state_t` and friends), taken
/// from the profile's vpnc_clientlist index 6.
///
/// NOT the slot number, and not [vpncUnitForSlot] - three different indexes on the same profile.
/// Measured: wgc1, whose index 6 is 9, leaves `vpnc9_*` behind. An earlier reading of "slot number"
/// came from wgc5, where slot and index 6 are both 5 and so cannot tell the two apart.
///
/// Falls back to `10 - slot` when the slot has no record - what [buildVpncRecord] and the WebUI
/// both write. Reading the field rather than always computing it is a strict generalisation: the
/// two agree on every record seen so far, and reading stays right if one ever carries something
/// else.
int vpncStateIndexForSlot(List<VpncRecord> records, int slot) {
  for (final r in records) {
    if (r.slot == slot) return r.vpncStateIndex ?? (10 - slot);
  }
  return 10 - slot;
}

/// The 0-based position of [slot]'s record in vpnc_clientlist — what stock's `vpnc_unit` selects.
/// Null when the slot has no profile.
///
/// Measured against the WebUI, which is the reference implementation: with rows
/// `[slot 5, slot 1]`, enabling the slot-1 profile makes the WebUI write `vpnc_unit=1`.
///
/// This is NOT `5 - slot`. The WebUI can only create profiles in slot order 5,4,3,2,1, so for any
/// list it built the row index and `5 - slot` are the same number — which is how the wrong rule
/// went unnoticed. The app lets the user pick any slot, so its lists can be out of that order, and
/// there only the row index holds. Row index is a strict generalisation: it agrees with `5 - slot`
/// on every WebUI-ordered list, so it cannot regress the case that already worked.
int? vpncUnitForSlot(List<VpncRecord> records, int slot) {
  final idx = records.indexWhere((r) => r.slot == slot);
  return idx < 0 ? null : idx;
}

// Opens a real SSH client to the router. Screens inject a test factory instead in tests.
/// Interfaces that are actually UP, as opposed to merely configured.
///
/// `wg show interfaces` lists every WireGuard DEVICE regardless of link state, so an interface
/// taken down with `ifconfig wgcN down` still appears there. Measured 2026-09-09: the app badged a
/// slot ACTIVE while the router's own web interface showed it as "connecting" and no traffic was
/// passing. Every liveness question in the app goes through this command instead.
///
/// The `state` word is no use either - a WireGuard device reads `state UNKNOWN` when it is up,
/// because it is POINTOPOINT/NOARP - so the UP flag is what matters, and `show up` filters on it:
///
/// ```text
/// up    51: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP> ... state UNKNOWN
/// down  51: wgc1: <POINTOPOINT,NOARP>             ... state DOWN
/// ```
const String kUpInterfacesCommand = 'ip -o link show up';

/// The WebUI's DNS-over-TLS Server List, and whether DNS Privacy is switched on (ID-005).
///
/// `dnspriv_rulelist` holds `<IP>port>hostname>` records, `<` between them and `>` between fields:
/// `<9.9.9.9>853>dns.quad9.net><149.112.112.112>853>dns.quad9.net>`. `dnspriv_enable` is `1` while
/// DoT is on; with it off the list is still stored but nothing uses it, so an overlap means nothing.
const String kDotServerListCommand = 'nvram get dnspriv_enable; echo ---; nvram get dnspriv_rulelist; echo ---; '
    r'U=0; [ "$(nvram get wan1_primary)" = 1 ] && U=1; nvram get wan${U}_dns';

/// The addresses in [kDotServerListCommand]'s output, or an empty set when DNS Privacy is off.
///
/// These are the addresses the router's own encrypted lookups go to. When a slot uses one of them,
/// the firmware routes those lookups - and every unpinned device's - through that slot's tunnel
/// (ID-001). The app only ever SAYS so: the user's DNS settings are the user's (CONTEXT).
///
/// With DNS-over-TLS off nothing uses the list, and the answer is empty, as it always was; on Merlin
/// ([dnsServerWhenOff]) the router's own lookups use the DNS Server setting then, `wanN_dns` of the WAN carrying the traffic (ID-721), so those are the
/// addresses (measured 2026-11-22, with the setting and the list at different addresses, ID-636).
Set<String> parseDotServerList(String raw, {bool dnsServerWhenOff = false}) {
  final parts = raw.split('---');
  if (parts.length < 2) return {};
  if (parts.first.trim() != '1') return dnsServerWhenOff && parts.length > 2 ? dnsAddressesIn(parts[2]) : {};
  return {
    for (final record in parts[1].split('<'))
      if (record.trim().isNotEmpty)
        if (record.split('>').first.trim().isNotEmpty) record.split('>').first.trim(),
  };
}

/// The addresses in a DNS field, which people write with commas, spaces, or both.
Set<String> dnsAddressesIn(String raw) => {
      for (final part in raw.split(RegExp(r'[,\s]+')))
        if (part.trim().isNotEmpty) part.trim(),
    };

/// The addresses [slotDns] shares with the router's own encrypted-DNS servers (ID-005). Empty is
/// the ordinary case and means there is nothing to say.
Set<String> dnsSharedWithRouter(String slotDns, Set<String> routerDotServers) =>
    dnsAddressesIn(slotDns).intersection(routerDotServers);

/// Each slot's watchdog's encrypted-DNS address, `wgcN_wd_doh_ip`, one per line with `---` between
/// (ID-609). Written out rather than looped: this BusyBox has no `seq`.
const String kWatchdogDohServersCommand = 'nvram get wgc1_wd_doh_ip; echo ---; nvram get wgc2_wd_doh_ip; echo ---; '
    'nvram get wgc3_wd_doh_ip; echo ---; nvram get wgc4_wd_doh_ip; echo ---; nvram get wgc5_wd_doh_ip';

/// [kWatchdogDohServersCommand]'s output as slot to addresses, for the slots that have any.
Map<int, Set<String>> parseWatchdogDohServers(String raw) {
  final parts = raw.split('---');
  return {
    for (var i = 0; i < parts.length && i < 5; i++)
      if (dnsAddressesIn(parts[i]).isNotEmpty) i + 1: dnsAddressesIn(parts[i]),
  };
}

/// The addresses [slotDns] shares with a watchdog's encrypted DNS, each with the slots whose
/// watchdog uses it, lowest first (ID-609). Both firmwares route the router's own traffic to a
/// slot's DNS servers into a slot (Merlin by main-table routes, stock by its `iif lo` rules), so
/// such a watchdog's lookups go through that slot and stop when it does: measured on Merlin
/// 388.13_0, 2026-11-15, with wgc1's DNS on the address wgc5's watchdog used.
Map<String, List<int>> dnsSharedWithWatchdogs(String slotDns, Map<int, Set<String>> watchdogDohServers) {
  final out = <String, List<int>>{};
  for (final address in dnsAddressesIn(slotDns)) {
    final slots = [
      for (final e in watchdogDohServers.entries)
        if (e.value.contains(address)) e.key,
    ]..sort();
    if (slots.isNotEmpty) out[address] = slots;
  }
  return out;
}

/// What the DNS field says under an address a watchdog also uses ([dnsSharedWithWatchdogs]).
String dnsMatchesWatchdogNote(String address, List<int> slots) {
  final one = slots.length == 1;
  final whose = slots.map((s) => "wgc$s's").join(' and ');
  return '$address: $whose ${one ? 'watchdog uses' : 'watchdogs use'} this address for ${one ? 'its' : 'their'} own encrypted '
      'DNS. While this slot is running, those lookups travel through it - and stop if it stops answering.';
}

/// How recent a handshake has to be for a tunnel to count as answering (ID-123).
///
/// The same 300 seconds the watchdog script uses, and for the same reason: WireGuard renews a
/// handshake about every two minutes while anything is flowing, and every slot this app creates
/// carries `alive=25`, so a healthy tunnel handshakes even with no traffic on it.
const int kAnsweringWithinSeconds = 300;

/// One command for every interface's newest handshake, with the router's clock after it. Read
/// together so the ages cannot be computed against this phone's clock, which may be minutes out.
/// The router's side of ENABLE's ping on stock (ID-396), with `N` set to the slot and `IP` to the
/// target before it. Prints OK, FAIL, or NOROUTE when the ping couldn't be aimed through the tunnel.
///
/// The ping goes through the tunnel by a rule for the one target address into the tunnel's own
/// routing table - stock numbers it 10 minus the slot - added for the ping and taken out after, as
/// the watchdog's DNS probe does it. Measured on stock: from the tunnel's address as the source, the
/// router routes by its main table and the ping left by the WAN, 3 packets out of eth0 and none out
/// of wgc4, and answered (2026-10-15) - so until build 498 this check passed with the tunnel dead;
/// bound to the tunnel device, a connection got no answer at all (2026-10-15); and through such a
/// rule a 5 MB download went through wgc4 (2026-10-15). The route is read back before the ping, and
/// a route that isn't through the tunnel is NOROUTE, never a ping that might answer another way.
///
/// `scripts/check-claims.sh` carries this text word for word in its `enable_ping`, so the hardware
/// check runs exactly what the app runs; router_slot_service_test.dart fails if the two drift.
const String kStockTunnelPingBody = r'''TBL=$((10 - N))
while ip rule del to "$IP" iif lo lookup "$TBL" priority 1002 2>/dev/null; do :; done
ip rule add to "$IP" iif lo lookup "$TBL" priority 1002 2>/dev/null
if ip route get "$IP" 2>/dev/null | grep -qE " dev wgc$N( |$)"; then
  if ping -c 1 -w 5 "$IP" >/dev/null 2>&1; then R=OK; else R=FAIL; fi
else
  R=NOROUTE
fi
while ip rule del to "$IP" iif lo lookup "$TBL" priority 1002 2>/dev/null; do :; done
echo "$R"''';

const String kHandshakeAgesCommand = 'wg show all latest-handshakes 2>/dev/null; echo ---; date +%s';

/// Seconds since each slot's newest handshake, from [kHandshakeAgesCommand]'s output.
///
/// `wg show all latest-handshakes` prints `<iface>\t<peer key>\t<epoch seconds>` per peer, and 0
/// for a peer that has never completed one - which is exactly the state an expired PIA
/// registration leaves behind, so a 0 is dropped rather than read as "just now".
Map<int, int> parseHandshakeAges(String raw) {
  final parts = raw.split('---');
  if (parts.length < 2) return {};
  final now = int.tryParse(parts.last.trim());
  if (now == null) return {};
  final newest = <int, int>{};
  for (final line in parts.first.split('\n')) {
    final fields = line.trim().split(RegExp(r'\s+'));
    if (fields.length < 3) continue;
    final slot = int.tryParse(RegExp(r'^wgc(\d)$').firstMatch(fields.first)?.group(1) ?? '');
    final stamp = int.tryParse(fields.last);
    if (slot == null || stamp == null || stamp <= 0) continue;
    final age = now - stamp;
    final clamped = age < 0 ? 0 : age;
    if (!newest.containsKey(slot) || clamped < newest[slot]!) newest[slot] = clamped;
  }
  return newest;
}

/// Splits a router address into host and port. `192.168.1.1` gives port 22; `192.168.1.1:2222`
/// gives 2222.
///
/// The router's SSH daemon does not have to listen on 22 - `sshd_port_x` is settable in the
/// WebUI, which even suggests moving it ("Due to security concerns, we suggest using a port from
/// 1024 to 65535"). The app assumed 22 until build 412 and simply could not reach a router that
/// had taken that advice. The port cannot be discovered first: reading `sshd_port_x` needs a
/// working SSH session, so it has to come from the user.
///
/// A malformed or out-of-range port falls back to 22 rather than throwing - the connect attempt
/// then fails with a normal connection error, which is a better message than a parse error.
({String host, int port}) splitHostPort(String value) {
  final v = value.trim();
  final colon = v.lastIndexOf(':');
  if (colon <= 0 || colon == v.length - 1) return (host: v, port: 22);
  final port = int.tryParse(v.substring(colon + 1));
  if (port == null || port < 1 || port > 65535) return (host: v, port: 22);
  return (host: v.substring(0, colon), port: port);
}

/// The key exchanges the app offers the router, in the order it prefers them (ID-1019): dartssh2's defaults without
/// group exchange, the one method that lets the router choose a Diffie-Hellman group, which dartssh2 accepts down to
/// 1024 bits. Every SSH connection the app makes passes this.
const SSHAlgorithms kRouterSshAlgorithms = SSHAlgorithms(
  kex: [
    SSHKexType.mlkem768x25519,
    SSHKexType.x25519Rfc,
    SSHKexType.x25519,
    SSHKexType.nistp521,
    SSHKexType.nistp384,
    SSHKexType.nistp256,
    SSHKexType.dh14Sha256,
  ],
  // dartssh2's defaults without HMAC-SHA1 (ID-1028).
  mac: [SSHMacType.hmacSha256Etm, SSHMacType.hmacSha512Etm, SSHMacType.hmacSha256, SSHMacType.hmacSha512],
);

/// Opens an authenticated SSH connection to the router, checking its host key (ID-308).
///
/// The first successful login records the key's fingerprint; after that a different key is refused
/// during the key exchange, BEFORE the password is asked for, and [RouterHostKeyChanged] says what
/// to do. [hostKeys] and [onWarning] are test seams; [onWarning] defaults to [routerHostKeyWarning].
Future<SSHClient> openSshClient(String ip, String user, String pass,
    {RouterHostKeys? hostKeys, void Function(String message)? onWarning}) async {
  final target = splitHostPort(ip);
  final id = '${target.host}:${target.port}';
  final keys = hostKeys ?? routerHostKeys;
  final recorded = await keys.recorded(id);
  final check = HostKeyCheck(id, recorded);
  final socket = await SSHSocket.connect(target.host, target.port, timeout: const Duration(seconds: 5));
  final client = SSHClient(
    socket,
    username: user,
    algorithms: kRouterSshAlgorithms,
    onPasswordRequest: () => pass,
    onVerifyHostKeyBlob: (type, fingerprint, hostKey) => check.verify(fingerprint, hostKey),
  );
  try {
    await client.authenticated;
  } catch (_) {
    // dartssh2 reports the refusal as "Connection closed before authentication" - an
    // SSHAuthAbortError, which the connect screen would have called a wrong password (measured
    // against a router 2026-09-30). The verifier's own verdict is what counts.
    final refused = check.failure();
    if (refused != null) throw refused;
    rethrow;
  }
  // Only after the login worked, as the router address itself is remembered: a wrong address or
  // password must not leave a key recorded.
  await recordFirstHostKey(keys, id, recorded: recorded, presented: check.presented, onWarning: onWarning);
  return client;
}

/// After a successful login, records the key [presented] for [id] when none was [recorded] yet, and
/// says so when it could not be stored: a key that was not stored leaves the next connection
/// unchecked, and SECURITY.md says the key is recorded.
Future<void> recordFirstHostKey(RouterHostKeys keys, String id,
    {required String? recorded,
    required String? presented,
    void Function(String message)? onWarning,
    void Function(String message)? onRecorded}) async {
  if (recorded != null || presented == null) return;
  if (await keys.record(id, presented)) {
    // There is no prompt, as `ssh` has, so this line is the one sign the key was taken on trust.
    (onRecorded ?? routerHostKeyNote)?.call("Router SSH key recorded ($presented). Later connections to $id are "
        'checked against it, and refused before any password is sent if it changes.');
    return;
  }
  (onWarning ?? routerHostKeyWarning)?.call("The router's SSH key could not be recorded on this phone, so the "
      'next connection will not be checked against it. Connecting again tries to record it again.');
}

// Per-slot summary shown in the slot modal.
class SlotInfo {
  final int index;
  final String desc; // wgcN_desc (region name); empty => unconfigured
  final bool killSwitch; // wgcN_enforce == 1 (Merlin only; always false on stock)
  final bool enabled; // wgcN_enable == 1 on Merlin, vpnc_clientlist index 5 on stock
  final bool watchdogActive; // cru has watchdog_wgcN - i.e. it is SCHEDULED
  // wgcN_wd_check_interval is set: the watchdog's settings are on the router even if its cron
  // entry is not. That is what DISABLE leaves behind, and what ENABLE needs to put it back.
  final bool watchdogConfigured;
  final bool emailAlerting; // wgcN_wd_email_enabled == 1 (only meaningful while watchdogActive)
  // wgcN_dns, read for a configured slot only: the watchdog form warns when its encrypted DNS
  // shares an address with any slot's DNS, not just its own (ID-221).
  final String dns;
  const SlotInfo({
    required this.index,
    required this.desc,
    required this.killSwitch,
    required this.enabled,
    required this.watchdogActive,
    this.watchdogConfigured = false,
    this.emailAlerting = false,
    this.dns = '',
  });

  bool get isEmpty => desc.trim().isEmpty;
}

// Result of [RouterSlotService.fetchSlots].
class RouterSlots {
  final Map<int, SlotInfo> slots; // keys 1..5
  // Every slot whose interface is up per `wg show interfaces`. A Set, not a single index: stock
  // permits more than one tunnel at a time (vpnc_max_conn), and reporting only the first hid that.
  final Set<int> activeSlots;

  /// The addresses the router uses for its OWN encrypted DNS, from `dnspriv_rulelist` (ID-005), on
  /// both firmwares. Empty whenever DNS Privacy is switched off. Read once with the slots so the
  /// CREATE and EDIT forms can compare without a round trip of their own. Until build 581 it was
  /// never read on Merlin, which was taken to have no such list; it has (ID-609).
  final Set<String> routerDotServers;

  /// Each slot's watchdog's encrypted-DNS addresses, for the same forms' other note (ID-609).
  final Map<int, Set<String>> watchdogDohServers;

  /// Of [activeSlots], the ones whose server has answered within [kAnsweringWithinSeconds]
  /// (ID-123). A slot that is up but NOT in here is the state an expired PIA registration leaves:
  /// the device exists and sends, and nothing comes back. The badge tells the two apart rather
  /// than calling both of them ACTIVE.
  final Set<int> answeringSlots;
  // Informational only — branching reads the session flag in firmware.dart. Kept so the two do not
  // silently disagree; folding them together is a job for the planned firmware abstraction.
  // How many tunnels may run at once, or null for no limit. Stock enforces a cap (vpnc_max_conn,
  // normally 2); Merlin has no equivalent setting and is left unlimited (stock's: exercised by
  // TESTING.md SET-5; Merlin's: measured 2026-11-17, see RouterOps.maxActiveSlots, ID-619).
  final int? maxActiveSlots;
  final bool isMerlin;
  const RouterSlots({
    required this.slots,
    required this.activeSlots,
    required this.isMerlin,
    this.answeringSlots = const {},
    this.routerDotServers = const {},
    this.watchdogDohServers = const {},
    this.maxActiveSlots,
  });
}

class RouterSlotService {
  final SSHClient client;
  final void Function(String, {bool isError, bool isSuccess, bool isWarning})? onLog;

  // Interface-up verification cadence (injectable so unit tests don't wait real time).
  final Duration verifyPollInterval;
  final int verifyMaxAttempts;

  RouterSlotService(
    this.client, {
    this.onLog,
    this.verifyPollInterval = const Duration(seconds: 2),
    // how many times to try to connect on this interface before pronouncing it dead
    this.verifyMaxAttempts = 5,
  });

  /// Runs [cmd] on the router and returns its **stdout only**, trimmed.
  ///
  /// Throws [RouterCommandException] on a non-zero exit unless [allowFailure] is set. See
  /// router_command.dart for why writes are strict and reads are not: a silent `nvram set` failure
  /// leaves the router in a state the app then reports as success, while a non-zero `cru d` or
  /// `grep -c` is routine and throwing on it would bury the failures that matter.
  ///
  /// A tolerated failure is still logged with its exit code and stderr, so it is diagnosable from
  /// the app log and the router syslog without interrupting anyone.
  Future<String> _run(String cmd, {bool allowFailure = false}) async {
    final r = await runRouterCommand(client, cmd, allowFailure: allowFailure, onLog: onLog);
    return r.stdout;
  }

  /// A read: returns stdout and never throws, whatever the exit code.
  Future<String> _read(String cmd) => _run(cmd, allowFailure: true);

  /// A command, as this service's own: for [RouterOps], which holds the calls that differ by firmware.
  Future<String> run(String cmd) => _run(cmd);

  /// A read, as this service's own: stdout, never throwing. For [RouterOps].
  Future<String> read(String cmd) => _read(cmd);

  // 'wgcN:<description>' for log lines. Cached per service instance - one is built per user
  // action, so the description is read at most once however many lines it appears in. (The SSH
  // connection underneath is shared and long-lived; the service on top of it is not.)
  final Map<int, String> _labelCache = {};
  Future<String> _label(int slot) async => _labelCache[slot] ??= await fetchSlotLabel(slot, _run);

  // Best-effort router syslog entry (mirrors RouterWatchdog._logRouter); never fails the action.
  Future<void> _logRouter(String msg) async {
    try {
      await _run(buildLoggerCommand(msg));
    } catch (_) {}
  }

  // ── Firmware detection (spec: once per app session, on entry to either router screen) ────
  // Raw `nvram get 3rd-party` output for firmware.dart's classifyFirmwareTag. Throws on a non-zero
  // exit, an SSH failure, or a stalled channel; the caller treats any of those as "not detected".
  Future<String> readFirmwareTag() async => _read('nvram get 3rd-party').timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw Exception('Timed out after 5s reading the router firmware type.'),
      );

  // Which of the stock helper binaries are absent, in probe order. [needMailsend] is false on the
  // manage screen, which never sends email.
  Future<List<String>> missingStockBinaries({required bool needMailsend}) async {
    final missing = <String>[];
    for (final path in [kStockJqPath, if (needMailsend) kStockMailsendPath]) {
      if ((await _run("[ -x '$path' ] && echo 1 || echo 0")) != '1' || await _isOlderHelper(path)) missing.add(path);
    }
    return missing;
  }

  /// True for a helper other than the one the app pins (ID-305 for mailsend-go, ID-834 for jq), which is then offered again as
  /// an update: the same dialog, the same download, checked against the pinned hash.
  Future<bool> _isOlderHelper(String path) async {
    final probe = helperVersionProbe(path);
    if (probe == null) return false;
    final (flag, wanted) = probe;
    return !(await _run("'$path' $flag 2>&1 | grep -c -w -F '$wanted' || true")).trim().startsWith('1');
  }

  /// The version of each of [paths] the router has, for the helper dialog to say what an update replaces (ID-838). A path with
  /// no program, or whose version can't be read, is left out: the dialog then offers it as missing.
  Future<Map<String, String>> installedHelperVersions(List<String> paths) async {
    final out = <String, String>{};
    for (final path in paths) {
      final probe = helperVersionProbe(path);
      if (probe == null) continue;
      final version = installedHelperVersion(path, await _run("[ -x '$path' ] && '$path' ${probe.$1} 2>&1 | head -1 || true"));
      if (version != null) out[path] = version;
    }
    return out;
  }

  /// Reads vpnc_clientlist and indexes it by slot number (stock only).
  Future<Map<int, VpncRecord>> readVpncBySlot() => _readVpncBySlot();

  /// For [StockOps.clearProfile]: lets go of what names stock profile [stateIdx], [slot]'s: the devices
  /// pinned to it, and the default connection if it is that profile.
  Future<void> releaseProfileIndex(int stateIdx, int slot) async {
    await _releasePinnedDevices(stateIdx);
    await _clearDefaultConnectionIfThisSlot(stateIdx, slot);
  }

  /// For [StockOps.clearProfile]: [slot]'s row out of vpnc_clientlist.
  Future<void> removeProfileRow(int slot) => _editVpncClientlist((recs) => removeVpncRecord(recs, slot));

  Future<Map<int, VpncRecord>> _readVpncBySlot() async {
    final records = parseVpncClientlist(await _read('nvram get vpnc_clientlist'));
    return {
      for (final r in records)
        if (r.slot != null) r.slot!: r,
    };
  }

  // Stock's cap on simultaneous tunnels. Falls back to [kDefaultStockMaxActiveSlots] when the key
  // is missing or unparseable.
  Future<int> _readMaxActiveSlots() async {
    final raw = int.tryParse(await _read('nvram get vpnc_max_conn'));
    return (raw == null || raw < 1) ? kDefaultStockMaxActiveSlots : raw;
  }

  /// Stock's cap on simultaneous VPNs as the router holds it, or the ASUS default when the key is unset.
  Future<int> readMaxActiveVpns() => _readMaxActiveSlots();

  /// Sets stock's cap on simultaneous VPNs to [count], from 2 to 5.
  ///
  /// A USER DECISION, taken on the settings screen behind a plain warning, and deliberately not written
  /// up anywhere outside the code. ASUS supports nothing above its default of 2, the key caps every VPN
  /// on the router rather than only this app's slots, and values above 2 are documented to break boot
  /// on some routers. The app honours the choice; it does not recommend it.
  Future<void> setMaxActiveVpns(int count) async {
    if (count < 2 || count > 5) throw ArgumentError.value(count, 'count', 'must be from 2 to 5');
    // Remember what the router had BEFORE the app first raised the cap, so an uninstall can put it
    // back - and only when the app is what moved it (ID-098). Written once: a second raise must not
    // overwrite the original with the app's own earlier value.
    if (count > kDefaultStockMaxActiveSlots) {
      if (int.tryParse((await _read('nvram get $kMaxActiveVpnsPreviousKey')).trim()) == null) {
        final before = int.tryParse((await _read('nvram get vpnc_max_conn')).trim()) ?? kDefaultStockMaxActiveSlots;
        await _run('nvram set $kMaxActiveVpnsPreviousKey=$before');
      }
    } else {
      // Back at the default by the user's own hand: there is nothing left for an uninstall to undo.
      await _run('nvram unset $kMaxActiveVpnsPreviousKey');
    }
    await _run('nvram set vpnc_max_conn=$count');
    await _run('nvram commit');
    // Read back before it is reported set (ID-338).
    final now = int.tryParse((await _read('nvram get vpnc_max_conn')).trim());
    if (now != count) {
      throw Exception('The router still has its maximum active VPNs at ${now ?? 'an unreadable value'}, not $count. Try again.');
    }
    await _logRouter('Maximum active VPNs set to $count');
  }

  /// For [MerlinOps.clearProfile] (ID-606): lets go of what VPN Director sends to [slot]. Each
  /// device with a rule of its own for it goes to the Internet, as DELETE's confirmation says and as
  /// stock does, and the whole-network rule is switched off if [slot] carried the default. Applied
  /// as DEVICES applies a change: the file, `restart_vpnrouting0`, the guard, then the kernel's rules
  /// read back. Until build 581 nothing was changed, so each device kept its rule and the guard's
  /// `prohibit`, and stayed offline behind a slot that was gone.
  Future<void> releaseSlotRules(int slot) async {
    final rules = parseVpnDirectorRules(await _read('cat $kVpnDirectorRulelistPath 2>/dev/null'));
    final subnet = lanSubnet(await _read('nvram get lan_ipaddr'), await _read('nvram get lan_netmask'));
    final released = releaseMerlinSlot(rules, slot, subnet);
    if (serialiseVpnDirectorRules(released) == serialiseVpnDirectorRules(rules)) return;

    await _logMovedToInternet(devicesSentTo(rules, slot));
    if (defaultRuleFor(rules, subnet)?.wgSlot == slot) {
      onLog?.call('This VPN was the default connection; setting the default back to Internet...');
      await _logRouter('default connection reset to Internet - wgc$slot was deleted');
    }
    await writeVpnDirectorRules(released, read: _read, run: (cmd) => _run(cmd));
    await _queuedService('restart_vpnrouting0');
    // The guard held these devices to the slot. They are on the internet now, by design, so its
    // rule for each goes too, or they would be blocked from where they were just sent.
    await MerlinGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog).ensure(quiet: true);
    final problems = merlinRuleProblems(released, subnet, await _read(kIpRuleCommand));
    if (problems.isNotEmpty) {
      onLog?.call("The router's rules do not match yet: ${problems.join('; ')}. Look at DEVICES.", isWarning: true);
    }
  }

  /// Names each device a DELETE moves to the Internet, in both logs, the way DEVICES does. It used
  /// to take names from `custom_clientlist` alone, so any device the user had not renamed in the web
  /// interface showed up in the log as a bare address while the screen named it (ID-154).
  Future<void> _logMovedToInternet(List<String> pinned) async {
    if (pinned.isEmpty) return;
    final names = deviceNamesByIp(parseDeviceSources(await _read(kDeviceSourcesCommand)));
    onLog?.call('Moving ${pinned.length} device${pinned.length == 1 ? '' : 's'} to Internet:');
    for (final ip in pinned) {
      final name = names[ip];
      final label = name == null ? ip : '$name ($ip)';
      onLog?.call('  $label');
      await _logRouter('$label moved to Internet - its VPN was deleted');
    }
  }

  // Read/modify/write of vpnc_clientlist. The caller commits.
  /// Sends every device pinned to [vpncIndex] to the plain internet, and removes the routing rules
  /// that pointed at it. Each is named as it goes ([_logMovedToInternet]).
  Future<void> _releasePinnedDevices(int vpncIndex) async {
    final policies = parseDevicePolicyList(await _read('nvram get vpnc_dev_policy_list'));
    final pinned = devicesPinnedTo(policies, vpncIndex);
    if (pinned.isEmpty) return;

    await _logMovedToInternet(pinned);
    final updated = serialiseDevicePolicyList(releaseDevicesFrom(policies, vpncIndex));
    await _run(kSavePolicyListTmpCommand);
    await _run('nvram set vpnc_dev_policy_list=${shellSingleQuote(updated)}');
    await _run('nvram commit');
    await _queuedService('restart_vpnc_dev_policy');

    // Stock leaves the old rule behind on a reassignment and does the same here, so the device
    // would keep using the deleted profile's routing table until something else cleared it.
    // keepIndex 0 because these devices are now pinned to the internet, and THAT rule - the
    // `lookup main` the firmware writes for index 0 - is the one they are supposed to keep.
    final rules = await _read(kIpRuleCommand);
    // The addresses come from the router's own list, but they go into a command line: only a real
    // address does (ID-237).
    for (final ip in pinned.where(isValidIpv4)) {
      for (final table in staleRuleTables(rules, ip: ip, keepIndex: 0)) {
        await _run('ip rule del from $ip lookup $table priority $kFirmwareRulePriority', allowFailure: true);
      }
    }
    // The guard held these devices while the tunnel was stopping. They are on the internet now, by
    // design, so their guard goes too - or they would be blocked from where they were just sent.
    await _guard.ensure();
  }

  FailClosedGuard get _guard => FailClosedGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog);

  /// The names of the devices pinned to [slot], for the DISABLE warning. Empty when there are none
  /// and null when they could not be read - the caller then warns without names rather
  /// than saying nothing.
  Future<List<String>?> pinnedDeviceNames(int slot) async {
    try {
      final List<String> pinned;
      if (isStockFirmware) {
        final index = vpncStateIndexForSlot(parseVpncClientlist(await _read('nvram get vpnc_clientlist')), slot);
        pinned = devicesPinnedTo(parseDevicePolicyList(await _read('nvram get vpnc_dev_policy_list')), index);
      } else {
        // Merlin: the devices VPN Director sends to this slot by a rule of their own (ID-567).
        pinned = devicesSentTo(parseVpnDirectorRules(await _read('cat $kVpnDirectorRulelistPath 2>/dev/null')), slot);
      }
      if (pinned.isEmpty) return const [];
      final names = deviceNamesByIp(parseDeviceSources(await _read(kDeviceSourcesCommand)));
      return [for (final ip in pinned) names[ip] ?? ip];
    } catch (_) {
      return null;
    }
  }

  /// Puts the default connection back to Internet when the profile being deleted IS the default.
  ///
  /// `vpnc_default_wan` is a key of its own, not a policy record, so releasing the per-device pins
  /// does not touch it. Deleting the slot it names left it pointing at a profile that no longer
  /// existed: every device following the default then rendered as "profile 9", and the firmware was
  /// being told to send unassigned traffic somewhere that was not there. Reported 2026-09-11.
  ///
  /// `restart_default_wan` RESETS the key to 0 as it runs, so Internet needs no write at all - only
  /// the teardown half of the sequence the assignment screen uses.
  Future<void> _clearDefaultConnectionIfThisSlot(int stateIdx, int slot) async {
    final current = int.tryParse((await _read('nvram get vpnc_default_wan')).trim()) ?? 0;
    if (current == 0 || current != stateIdx) return;

    onLog?.call('This VPN was the default connection; setting the default back to Internet...');
    await _logRouter('default WAN connection reset to Internet - wgc$slot was deleted');
    await _queuedService('restart_default_wan');
    for (var i = 0; i < verifyMaxAttempts; i++) {
      if ((await _read('nvram get vpnc_default_wan')).trim() == '0') break;
      await Future<void>.delayed(verifyPollInterval);
    }
    // No `restart_vpnc` after it. Internet is not a profile, and the service starts whatever
    // `vpnc_unit` names - which here is the row of the slot being deleted, set by the stop above.
    // It restarted the tunnel this DELETE had just stopped, and left it running with no profile
    // once the row went (ID-209; the same fault as ID-172, found by the ID-206 model).
    onLog?.call('Default connection is now Internet.', isSuccess: true);
  }

  Future<void> _editVpncClientlist(List<VpncRecord> Function(List<VpncRecord>) edit) async {
    final current = parseVpncClientlist(await _read('nvram get vpnc_clientlist'));
    await _run('nvram set vpnc_clientlist=${shellSingleQuote(serialiseVpncClientlist(edit(current)))}');
  }

  /// Writes the slot's description and/or active flag into `vpnc_clientlist`. A no-op on Merlin,
  /// which keeps both in per-slot NVRAM keys instead.
  ///
  /// Public because the watchdog deploy path needs it too: on stock this list is where
  /// [fetchSlots] reads the region name from, so a slot missing its row reads as unconfigured and
  /// the modal greys out every button that needs a description.
  Future<void> writeVpncProfile(int slot, {String? desc, bool? active}) async {
    if (!isStockFirmware) return;
    await _editVpncClientlist((recs) => upsertVpncRecord(recs, slot: slot, desc: desc, active: active));
  }

  // Mirrors an enable/disable into the stock active flag; a no-op on Merlin.
  //
  // Carries the description as well: upsert APPENDS a row for a slot that has none, and a row
  // without a description shows as an empty slot in both this app and the router's own WebUI.
  // wgcN_desc is written by every path that creates a slot on stock, so it is the source to
  // repair from.
  Future<void> _setVpncActive(int slot, bool active) async {
    if (!isStockFirmware) return;
    final desc = (await _read('nvram get wgc${slot}_desc')).trim();
    await writeVpncProfile(slot, desc: desc.isEmpty ? null : desc, active: active);
  }

  // Stock drives WireGuard through VPN Fusion: point `vpnc_unit` at the profile's ROW in
  // vpnc_clientlist (see vpncUnitForSlot), then issue the service command.
  //
  // Callers must get the ordering right: read the unit AFTER any upsert that could append the
  // row (enable), and BEFORE any removal that drops it (delete).
  //
  // Returns false when the slot has no profile. [required] turns that into an error — enabling a
  // slot that VPN Fusion does not know about cannot work, whereas stopping one is already a no-op.
  /// Public so `RouterWatchdog` starts and stops a stock tunnel exactly as MANAGE does.
  /// Guards every service call against the router's own queue. See router_service_queue.dart.
  ///
  /// Built per call rather than held: it is stateless, and the poll interval is the one this
  /// service was constructed with, so tests get the same zero-wait behaviour everything else does.
  RouterServiceQueue get serviceQueue => RouterServiceQueue(
        read: (cmd) => _read(cmd),
        run: (cmd) => _run(cmd),
        onLog: onLog,
        logRouter: _logRouter,
        pollInterval: verifyPollInterval,
        maxPolls: verifyMaxAttempts,
      );

  /// A service call that names no profile, through the router's queue as [runVpncService]'s are:
  /// a ghost marker cleared first, and the call finished before the next (ID-214).
  Future<void> _queuedService(String name) async {
    final queue = serviceQueue;
    await queue.clearIfStale();
    final skips = await queue.skipCount();
    await _run('service $name');
    await queue.awaitIdle();
    await queue.checkNotSkipped(skips, name);
  }

  Future<bool> runVpncService(int slot, String serviceCmd, {bool required = false}) async {
    final unit = vpncUnitForSlot(parseVpncClientlist(await _read('nvram get vpnc_clientlist')), slot);
    if (unit == null) {
      if (required) {
        throw Exception('wgc$slot has no vpnc_clientlist profile on the router. Create it with CREATE first.');
      }
      onLog?.call('wgc$slot has no vpnc_clientlist profile; nothing to stop.');
      return false;
    }
    final msg = '${await _label(slot)} is vpnc_clientlist row $unit; nvram set vpnc_unit=$unit, service $serviceCmd';
    onLog?.call(msg);
    await _logRouter(msg);
    await _run('nvram set vpnc_unit=$unit');
    // A ghost `rc_service` marker makes the router discard this call after a 15-second wait, and
    // the discard is silent - the command "succeeds" and nothing happens. Measured 2026-09-10:
    // ninety minutes of that, four watchdog reconfigures acted on by nothing. Clearing a ghost
    // first costs one round trip; not clearing it costs the whole action.
    final queue = serviceQueue;
    await queue.clearIfStale();
    final skips = await queue.skipCount();
    await _run('service $serviceCmd');
    // And wait for it to finish, rather than firing the next call into a queue that is still busy.
    await queue.awaitIdle();
    // A dropped call ends idle too; the router's log is what says it never ran (ID-334).
    await queue.checkNotSkipped(skips, serviceCmd);
    return true;
  }

  // ── Read ────────────────────────────────────────────────────────────────────────────
  Future<RouterSlots> fetchSlots() async {
    onLog?.call('Reading router configuration...');
    final isMerlin = (await _read('nvram get 3rd-party')) == 'merlin';
    final ops = routerOps();
    // The region name, the kill switch and whether it is switched on are where each firmware keeps them.
    final stateOf = await ops.slotStateReader(this);

    final slots = <int, SlotInfo>{};
    for (int i = 1; i <= 5; i++) {
      final (:desc, :killSwitch, :enabled) = await stateOf(i);
      // A cron entry alone is not a watchdog: a failed deploy left cru pointing at a script that
      // was never written, and the app called that ACTIVE. Both have to be there.
      final watchdog = (await _run("cru l | grep -qw watchdog_wgc$i && [ -s '${watchdogScriptPath(i)}' ] "
              '&& echo 1 || echo 0')) ==
          '1';
      // Settings can outlive the cron entry: DISABLE removes the schedule and keeps the config.
      final watchdogConfigured = (await _read('nvram get wgc${i}_wd_check_interval')).isNotEmpty;
      // Email alerting is a watchdog feature; only read it for an active watchdog.
      final emailAlerting = watchdog && (await _read('nvram get wgc${i}_wd_email_enabled')) == '1';
      final dns = desc.trim().isEmpty ? '' : await _read('nvram get wgc${i}_dns');
      slots[i] = SlotInfo(
        index: i,
        desc: desc,
        killSwitch: killSwitch,
        enabled: enabled,
        watchdogActive: watchdog,
        watchdogConfigured: watchdogConfigured,
        emailAlerting: emailAlerting,
        dns: dns,
      );
    }

    // allMatches, not firstMatch: more than one tunnel can be up, and taking only the first
    // silently badged an arbitrary one of them.
    final ifaceOutput = await _read(kUpInterfacesCommand);
    final activeSlots = RegExp(r'wgc(\d)').allMatches(ifaceOutput).map((m) => int.parse(m.group(1)!)).toSet();
    final answering = await _answeringSlots(activeSlots);

    // The router's own encrypted-DNS servers and each watchdog's, for the overlap notes on CREATE and
    // EDIT (ID-005, ID-609), on both firmwares; and its cap on tunnels at once, which only stock has
    // (on Merlin measured 2026-11-17, see RouterOps.maxActiveSlots, ID-619).
    final dotServers = await ops.routerDotServers(this);
    final dohServers = parseWatchdogDohServers(await _read(kWatchdogDohServersCommand));
    final maxActiveSlots = await ops.maxActiveSlots(this);

    if (slots.values.every((s) => s.isEmpty)) {
      onLog?.call('All WireGuard slots are unconfigured.');
    }
    onLog?.call('Successfully retrieved router config.', isSuccess: true);
    return RouterSlots(
        slots: slots,
        activeSlots: activeSlots,
        answeringSlots: answering,
        routerDotServers: dotServers,
        watchdogDohServers: dohServers,
        isMerlin: isMerlin,
        maxActiveSlots: maxActiveSlots);
  }

  /// Which of [activeSlots] have heard from their server lately, said in the app log for each that
  /// hasn't.
  Future<Set<int>> _answeringSlots(Set<int> activeSlots) async {
    // One more command, for the difference between a tunnel that is up and one that is working
    // (ID-123). Best-effort: a router that cannot answer it leaves every up slot reading as
    // answering, which is the behaviour this had before the distinction existed.
    Set<int> answering = activeSlots;
    var ages = <int, int>{};
    try {
      final raw = await _read(kHandshakeAgesCommand);
      ages = parseHandshakeAges(raw);
      // The command worked if it listed any tunnel, even one whose handshake time is 0, "never".
      // Judging by the ages alone read a lone tunnel that had never answered as a router that could
      // not be asked, and badged it as answering (ID-254).
      final listed = RegExp(r'^wgc\d\s', multiLine: true).hasMatch(raw);
      if (listed || ages.isNotEmpty || activeSlots.isEmpty) {
        answering = {
          for (final slot in activeSlots)
            if ((ages[slot] ?? kAnsweringWithinSeconds + 1) <= kAnsweringWithinSeconds) slot,
        };
      }
    } catch (_) {
      answering = activeSlots;
    }
    // Say what is known. A slot with no age has never had an answer, which "for over 5 minutes"
    // misdescribed for a tunnel that had come up a minute before (ID-254).
    for (final slot in activeSlots.difference(answering)) {
      onLog?.call(
          ages.containsKey(slot)
              ? 'wgc$slot is up but its server has not answered for over ${kAnsweringWithinSeconds ~/ 60} minutes.'
              : 'wgc$slot is up but its server has not answered since the tunnel came up.',
          isWarning: true);
    }
    return answering;
  }

  // Reads every per-slot NVRAM value (bare-keyed map) for the parameter editor. Keys the running
  // firmware does not have resolve to '' so the editor can key off presence without a null check.
  Future<Map<String, String>> readSlotParams(int slot) async {
    final live = slotKeysFor(routerFirmware);
    final m = {for (final k in kSlotNvramKeys) k: ''};
    for (final k in live) {
      m[k] = await _read('nvram get wgc${slot}_$k');
    }
    return m;
  }

  // ── Parse helper (from router_push.dart) ────────────────────────────────────────────
  Map<String, String> parseWgConfig(String conf) {
    final map = <String, String>{};
    for (final line in conf.split('\n')) {
      final parts = line.split('=');
      if (parts.length >= 2) {
        map[parts[0].trim()] = parts.sublist(1).join('=').trim();
      }
    }
    return map;
  }

  // ── Create (write to NVRAM, leave DISABLED, do not touch the active tunnel) ─────────
  // Mirrors router_push.dart Step 4 but sets enable=0 and skips the stop/start/verify.
  /// Returns true when the slot's tunnel was running and had to be stopped first.
  Future<bool> createConfigToSlot({required int slot, required String config, required String regionId}) async {
    // Stored descriptions carry the app's prefix so they stand out among any other VPNs on the
    // router; the router script strips it again before using the value as a PIA region id.
    final desc = slotDescFor(regionId);
    final values = _slotValuesFor(config, desc);
    final stock = isStockFirmware;
    final keys = slotKeysFor(routerFirmware);

    // Names the slot as it is NOW - the restore path puts this configuration back.
    final oldLabel = await _label(slot);
    final wasRunning = await _stopBeforeReplacing(slot, oldLabel);

    ({Map<String, String> keys, String? vpnc})? backup;
    try {
      backup = await _backupSlot(slot, keys, stock: stock);

      _labelCache[slot] = slotLabel(slot, desc); // later lines name the slot by its new region
      onLog?.call('Writing NVRAM for ${_labelCache[slot]}...');
      for (final key in keys) {
        await _run('nvram set wgc${slot}_$key=${values[key]}');
      }
      // Stock keeps the region name and active flag here, so the router web UI sees the slot too.
      if (stock) {
        await _editVpncClientlist((recs) => upsertVpncRecord(recs, slot: slot, desc: desc, active: false));
      }
      await _run('nvram commit');
      onLog?.call('NVRAM committed.', isSuccess: true);
      onLog?.call('Config written to ${await _label(slot)} (disabled).', isSuccess: true);
      await _logRouter('Created ${await _label(slot)} configuration');
      return wasRunning;
    } catch (e) {
      // Both go through _run, not client.run: a restore that itself fails must reach the CRITICAL line
      // rather than reporting success on a discarded exit code (build 413).
      if (backup != null) {
        await _restoreAfterFailedCreate(oldLabel, backup);
      } else {
        await _clearHalfWrittenSlot(slot, keys, stock: stock);
      }
      rethrow;
    }
  }

  /// CREATE's values for each wgcN_* key, from the generated [config], written in kSlotNvramKeys order.
  /// Single-quoted like every other write: DNS is typed by the user, and the rest comes from PIA's answer,
  /// and in double quotes a `$`, backtick or quote in either ran as shell (ID-237).
  Map<String, String> _slotValuesFor(String config, String desc) {
    final wgMap = parseWgConfig(config);
    final epParts = wgMap['Endpoint']?.split(':') ?? [];
    final epIp = epParts.isNotEmpty ? epParts[0] : '';
    final epPort = epParts.length > 1 ? epParts[1] : '1337';
    const q = shellSingleQuote;
    return {
      'addr': q(wgMap['Address'] ?? ''),
      'alive': '25',
      'desc': q(desc),
      'dns': q(wgMap['DNS'] ?? ''),
      'enable': '0', // created but not active (spec 2.1.2)
      'enforce': '0', // kill switch off on create (round-2)
      'ep_addr': q(epIp),
      'ep_addr_r': "''",
      'ep_port': q(epPort),
      'fw': '1',
      'mtu': q(wgMap['MTU'] ?? '1420'),
      'nat': '1',
      'ppub': q(wgMap['PublicKey'] ?? ''),
      'priv': q(wgMap['PrivateKey'] ?? ''),
      'psk': "''",
      'rip': "''",
      'aips': q(wgMap['AllowedIPs'] ?? '0.0.0.0/0'),
    };
  }

  /// A running tunnel is stopped BEFORE anything is written, and whether it was running is returned.
  /// Writing a new region's settings does not reach an interface that is already up, so the old server
  /// carried on under the new label. Measured on hardware 2026-09-14: wgc4 overwritten from us_alabama
  /// to aus_perth kept the Alabama peer key and tunnel address, while the app, the WebUI and the
  /// assignment screen all said aus_perth. Stopping first also means the backup records a disabled
  /// slot, which is what is on the router if a failed write has to put it back.
  Future<bool> _stopBeforeReplacing(int slot, String oldLabel) async {
    final wasRunning = (await _read(kUpInterfacesCommand)).contains('wgc$slot');
    if (wasRunning) {
      onLog?.call('$oldLabel is running; stopping it before its configuration is replaced.');
      // Used, not ignored (ID-336): a tunnel still up here keeps the old server running under the
      // new name - the 2026-09-14 fault above - so nothing is written until it is down.
      if (!await disableSlot(slot)) {
        throw Exception('$oldLabel did not stop, so its configuration was not replaced: the old server would '
            'have carried on under the new name. Nothing was changed. Try again in a minute.');
      }
    }
    return wasRunning;
  }

  /// What [slot] holds before CREATE writes over it, or null when it is empty. On stock the desc mirror
  /// is only present for slots this app created; a profile made in the router web UI shows up in
  /// vpnc_clientlist alone, and must still be backed up.
  Future<({Map<String, String> keys, String? vpnc})?> _backupSlot(int slot, List<String> keys, {required bool stock}) async {
    final existingDesc = await _read('nvram get wgc${slot}_desc');
    final existingVpnc = stock ? await _read('nvram get vpnc_clientlist') : '';
    final occupied = existingDesc.isNotEmpty || (stock && parseVpncClientlist(existingVpnc).any((r) => r.slot == slot));
    if (!occupied) return null;
    onLog?.call('Backing up existing ${await _label(slot)} config...');
    final backup = <String, String>{};
    for (final key in keys) {
      backup['wgc${slot}_$key'] = await _read('nvram get wgc${slot}_$key');
    }
    return (keys: backup, vpnc: stock ? existingVpnc : null);
  }

  /// A failed CREATE over an occupied slot: what was there, put back.
  Future<void> _restoreAfterFailedCreate(String oldLabel, ({Map<String, String> keys, String? vpnc}) backup) async {
    onLog?.call('Create failed, restoring $oldLabel config...', isError: true);
    try {
      for (final entry in backup.keys.entries) {
        await _run('nvram set ${entry.key}=${shellSingleQuote(entry.value)}');
      }
      if (backup.vpnc != null) {
        await _run('nvram set vpnc_clientlist=${shellSingleQuote(backup.vpnc!)}');
      }
      await _run('nvram commit');
      onLog?.call('$oldLabel config restored.', isSuccess: true);
    } catch (_) {
      onLog?.call('CRITICAL: could not restore $oldLabel. Check router manually.', isError: true);
    }
  }

  /// A failed CREATE into an EMPTY slot: nothing to restore, but everything written before the failure
  /// is still in NVRAM, and `nvram commit` never ran. That is the half-written slot seen on 2026-09-08:
  /// all 17 wgc5_* keys readable, no vpnc_clientlist row, so fetchSlots and the router web UI both
  /// showed the slot as unconfigured while the keys sat in RAM. Put back to genuinely empty.
  Future<void> _clearHalfWrittenSlot(int slot, List<String> keys, {required bool stock}) async {
    onLog?.call('Create failed, clearing the half-written wgc$slot...', isError: true);
    try {
      for (final key in keys) {
        await _run('nvram unset wgc${slot}_$key', allowFailure: true);
      }
      if (stock) await _editVpncClientlist((recs) => removeVpncRecord(recs, slot));
      await _run('nvram commit');
      _labelCache.remove(slot); // the region name never took; do not report it afterwards
      onLog?.call('wgc$slot cleared.', isSuccess: true);
    } catch (_) {
      onLog?.call('CRITICAL: could not clear wgc$slot. Check router manually.', isError: true);
    }
  }

  // ── Enable (with connectivity check + revert-on-failure) ────────────────────────────
  // Brings the interface up, waits for it to appear, then pings BOTH watchdog targets via
  // the slot interface (5s). Any failure reverts enable=0 and throws.
  Future<void> enableSlot(int slot, {required String primaryIp, required String secondaryIp}) async {
    final label = await _label(slot);
    onLog?.call('Enabling $label...');
    await _logRouter('Enabling $label...');
    await _run('nvram set wgc${slot}_enable=1');
    await _setVpncActive(slot, true);
    // Commit before the service call, so the service can never read a half-written slot.
    await _run('nvram commit');
    // Must follow _setVpncActive: on stock, upsert appends a row for a slot that had none, and the
    // unit is that row's index.
    await routerOps().startSlot(this, slot);

    if (!await _awaitInterfaceUp(slot, label)) {
      final stopped = await _revertEnable(slot);
      throw Exception('$label did not come up - the configuration may have expired. Recreate it with CREATE, then ENABLE.'
          '${_revertNote(label, stopped)}');
    }

    // The interface existing proves nothing: a PIA registration that has expired still produces a
    // wgcN device that sends and never receives, which is what leaves the router WebUI stuck on
    // "connecting". A handshake is the peer answering, so that is what ENABLE waits for.
    if (!await _awaitHandshake(slot, label)) {
      await _logRouter('$label came up but the peer never answered (no handshake)');
      final stopped = await _revertEnable(slot);
      throw Exception('$label came up but the PIA server never answered it (no WireGuard handshake). '
          'The configuration has most likely expired - DELETE the slot and CREATE it again.'
          '${_revertNote(label, stopped)}');
    }

    final primaryOk = await pingViaSlot(primaryIp, slot);
    final secondaryOk = await pingViaSlot(secondaryIp, slot);
    await _logRouter('$label ENABLE connectivity check: '
        'primary $primaryIp ${primaryOk ? 'OK' : 'FAIL'}, secondary $secondaryIp ${secondaryOk ? 'OK' : 'FAIL'}');
    // A real end-to-end test on both firmwares, so a failure blocks the enable on both. Until build
    // 498 the stock ping left by the WAN from the tunnel's address and answered for a dead tunnel, so
    // there the handshake above was the only gate and this was only logged (ID-339, ID-396).
    if (!primaryOk || !secondaryOk) {
      final stopped = await _revertEnable(slot);
      throw Exception('Connectivity check failed via $label '
          '(primary $primaryIp ${primaryOk ? 'OK' : 'FAIL'}, secondary $secondaryIp ${secondaryOk ? 'OK' : 'FAIL'}). '
          'Slot left disabled.${_revertNote(label, stopped)}');
    }
    await _logRouter('Enabled $label');
    // What was checked, and no more (ID-339): the handshake, and both pings through the tunnel.
    onLog?.call('$label enabled: up, its server has answered, and both check addresses answered through it.',
        isSuccess: true);
  }

  /// ENABLE's wait for [slot]'s interface to be up, each check said in both logs.
  Future<bool> _awaitInterfaceUp(int slot, String label) async {
    onLog?.call('Verifying $label interface comes up...');
    for (var retry = 0; retry < verifyMaxAttempts; retry++) {
      await Future.delayed(verifyPollInterval);
      // The interfaces that are UP, not the ones that exist. This loop is what decides the
      // ACTIVE badge, and asking `wg show interfaces` meant a slot taken down with
      // `ifconfig wgcN down` still reported active while the router's own web interface showed it
      // as connecting and nothing passed. Measured 2026-09-09.
      final raw = await _read(kUpInterfacesCommand);
      final out = RegExp(r'wg[cs][0-9]').allMatches(raw).map((m) => m.group(0)!).join(' ');
      onLog?.call('  interfaces up: ${out.isEmpty ? '(none)' : out}');
      await _logRouter('interfaces up: ${out.isEmpty ? '(none)' : out}');
      if (out.contains('wgc$slot')) {
        onLog?.call('  Check ${retry + 1}/$verifyMaxAttempts: $label is active');
        return true;
      }
      onLog?.call('  Check ${retry + 1}/$verifyMaxAttempts: $label not yet active');
    }
    return false;
  }

  /// ENABLE's wait for [slot]'s first handshake, the peer answering.
  Future<bool> _awaitHandshake(int slot, String label) async {
    onLog?.call('Waiting for a WireGuard handshake on $label...');
    for (var retry = 0; retry < verifyMaxAttempts; retry++) {
      final age = await handshakeAge(slot);
      if (age != null) {
        onLog?.call('  Handshake ${age}s ago.', isSuccess: true);
        await _logRouter('$label handshake ${age}s ago');
        return true;
      }
      onLog?.call('  Check ${retry + 1}/$verifyMaxAttempts: no handshake yet');
      await Future.delayed(verifyPollInterval);
    }
    return false;
  }

  /// What to add to a failed ENABLE's message when the revert could not stop the tunnel: without
  /// it the user is told the slot was left disabled while it is still running (ID-174).
  static String _revertNote(String label, bool stopped) => stopped
      ? ''
      : ' $label was switched off again, but its tunnel is still up on the router. Reboot the router if it stays '
          'that way.';

  /// Returns false when the interface was still up after the stop, as [disableSlot] does.
  Future<bool> _revertEnable(int slot) async {
    onLog?.call('Reverting ${await _label(slot)} to disabled...', isError: true);
    await _run('nvram set wgc${slot}_enable=0');
    await _setVpncActive(slot, false);
    await _run('nvram commit');
    await routerOps().stopSlot(this, slot);
    // Same reason as disableSlot: the caller refreshes as soon as this returns.
    return _awaitInterfaceDown(slot);
  }

  // ── Restart ─────────────────────────────────────────────────────────────────────────
  /// Restarts a running slot so the values EDIT has just saved take effect (ID-203), and checks it
  /// the way ENABLE does: the interface back up, talking to the peer now in NVRAM, and a handshake
  /// from that peer since the restart.
  ///
  /// The peer check is ID-214's: a restart the router throws away leaves the old peer running, and
  /// the old peer's handshakes would pass everything else. One retry, then it says so.
  ///
  /// Throws with a message for the user when a check fails. Nothing is reverted: the new values
  /// stay saved and the slot stays switched on, because the user chose them, and the message says
  /// what that means for anything pinned to it.
  Future<void> restartSlot(int slot) async {
    final label = await _label(slot);
    onLog?.call('Restarting $label with the new settings...');
    await _logRouter('Restarting $label with the new settings');
    final start = int.tryParse((await _read('date +%s')).trim()) ?? 0;
    final peer = (await _read('nvram get wgc${slot}_ppub')).trim();

    await routerOps().restartSlot(this, slot);
    if (!await _restartTook(slot, peer)) {
      onLog?.call('  The router did not restart $label; trying once more.', isWarning: true);
      await _logRouter('$label restart was skipped; trying once more');
      await routerOps().restartSlot(this, slot);
      if (!await _restartTook(slot, peer)) {
        throw Exception('The new settings for $label are saved, but the router did not restart it, so it is '
            'still running the old ones. Try SAVE again in a minute, or DISABLE and ENABLE it.');
      }
    }
    await _awaitHandshakeSince(slot, label, start);
  }

  /// Whether [slot]'s interface came back with its peer, [peer], within the verification polls.
  Future<bool> _restartTook(int slot, String peer) async {
    for (var retry = 0; retry < verifyMaxAttempts; retry++) {
      await Future.delayed(verifyPollInterval);
      if (!(await _read(kUpInterfacesCommand)).contains('wgc$slot')) continue;
      if (peer.isEmpty || (await _read('wg show wgc$slot peers 2>/dev/null')).split(RegExp(r'\s+')).contains(peer)) {
        return true;
      }
    }
    return false;
  }

  /// Waits for a handshake on [slot] newer than [start], the router's clock when the restart began, and
  /// throws, saying what to do, when none comes.
  Future<void> _awaitHandshakeSince(int slot, String label, int start) async {
    onLog?.call('Waiting for a WireGuard handshake on $label...');
    for (var retry = 0; retry < verifyMaxAttempts; retry++) {
      final age = await handshakeAge(slot);
      final now = int.tryParse((await _read('date +%s')).trim()) ?? 0;
      if (age != null && now - age >= start) {
        onLog?.call('  Handshake ${age}s ago.', isSuccess: true);
        await _logRouter('Restarted $label with the new settings; handshake ${age}s ago');
        onLog?.call('$label restarted with the new settings.', isSuccess: true);
        return;
      }
      onLog?.call('  Check ${retry + 1}/$verifyMaxAttempts: no handshake yet');
      await Future.delayed(verifyPollInterval);
    }
    await _logRouter('$label restarted with the new settings but the peer never answered (no handshake)');
    throw Exception('$label restarted with the new settings, but its server has not answered (no WireGuard '
        'handshake). Anything pinned to it has no internet until it does. Check what you changed in EDIT, or '
        'DISABLE it and assign its devices elsewhere.');
  }

  // ── Disable ─────────────────────────────────────────────────────────────────────────
  /// Returns false when the interface was still up after the stop, so the caller can say so
  /// rather than leave the ACTIVE badge to imply it (ID-124).
  ///
  /// [onceHeld] runs after the guard is known to hold every pinned device and before the tunnel stops: pausing the slot's
  /// watchdog, which must stay running if the DISABLE doesn't go ahead (ID-931).
  Future<bool> disableSlot(int slot, {Future<void> Function()? onceHeld}) async {
    onLog?.call('Disabling ${await _label(slot)}...');
    await _requireGuard(slot, 'DISABLE');
    await onceHeld?.call();
    await _run('nvram set wgc${slot}_enable=0');
    await _setVpncActive(slot, false);
    await _run('nvram commit');
    // On stock, `restart_vpnc` clears the nvram flags but leaves the interface up, which left a tunnel
    // running behind a WebUI that reported it disconnected; StockOps stops with stop_vpnc.
    await routerOps().stopSlot(this, slot);
    // Return only once the tunnel is really down. The stop is queued through notify_rc and returns
    // at once, so a caller that refreshes straight away reads `wg show interfaces` while the
    // interface is still listed and leaves the ACTIVE badge on a slot it just disabled.
    final down = await _awaitInterfaceDown(slot);
    await _logRouter('Disabled ${await _label(slot)}${down ? '' : ' (its interface is still up)'}');
    // Said as it was found (ID-336): "disabled" was logged as a success with the interface still up.
    if (down) {
      onLog?.call('${await _label(slot)} disabled.', isSuccess: true);
    } else {
      onLog?.call('${await _label(slot)} was switched off, but its interface is still up. Check MANAGE in a minute.',
          isWarning: true);
    }
    return down;
  }

  /// Puts the guard in place and throws, with nothing changed, when it doesn't hold every pinned device (ID-931).
  ///
  /// Before the tunnel stops, not after: a reboot clears the guard's rules, and a DISABLE is when
  /// they matter. Without them the devices pinned here would fall through to the default
  /// connection - in the clear when that is Internet (ID-213).
  /// On Merlin, its own kill switch goes with the slot, so the app's hold is what keeps the devices
  /// VPN Director sends here offline (ID-567). Put in place now, for rules made in the web page too.
  Future<void> _requireGuard(int slot, String action) async {
    final GuardResult held;
    if (isStockFirmware) {
      held = await _guard.ensure();
    } else {
      held = await MerlinGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog).ensure(quiet: true);
    }
    if (held.complete) return;
    final said = '$action stopped: ${held.shortfall}, so switching ${await _label(slot)} off could let '
        '${held.held == null ? 'them' : 'the others'} out.';
    onLog?.call(said, isError: true);
    await _logRouter(said);
    final names = held.unheld.isEmpty ? '' : ' Not held: ${held.unheld.join(', ')}.';
    throw GuardIncompleteException('$said$names Nothing was changed. Try again in a minute.');
  }

  // ── Delete (clear the slot's WireGuard config) ──────────────────────────────────────
  /// [onceHeld] is as for [disableSlot]: here it removes the slot's watchdog. [requireGuard] is false only for a slot that
  /// was empty until a failed deploy, which no device's pin relied on and which must not be left half-built.
  Future<void> deleteSlot(int slot, {Future<void> Function()? onceHeld, bool requireGuard = true}) async {
    // Read the label before the description is unset, so the later lines can still name the slot.
    final label = await _label(slot);
    onLog?.call('Deleting $label configuration...');
    if (requireGuard) await _requireGuard(slot, 'DELETE');
    await onceHeld?.call();
    await _run('nvram set wgc${slot}_enable=0');
    // Must precede removeVpncRecord below: on stock the unit is the row's index, so dropping the row
    // first would lose it.
    await routerOps().stopSlot(this, slot);
    // `service stop_vpnc` / `stop_wgc` return as soon as notify_rc is queued, and the firmware
    // writes slot state as it tears the tunnel down. Unsetting before that lands leaves keys
    // re-created behind us - wgcN_enable in particular - so wait for the interface to go first.
    await _awaitInterfaceDown(slot);

    for (final key in slotKeysFor(routerFirmware)) {
      await _run('nvram unset wgc${slot}_$key', allowFailure: true);
    }
    // also clear ping target keys
    await _run('nvram unset wgc${slot}_wd_primary_ip', allowFailure: true);
    await _run('nvram unset wgc${slot}_wd_secondary_ip', allowFailure: true);
    final ops = routerOps();
    await ops.clearProfile(this, slot);
    await _run('nvram commit');
    await _logRouter('Deleted $label configuration');
    // Read back before it is reported cleared (ID-338): the key that makes it a tunnel, and on stock
    // the profile row the web interface lists.
    final keyLeft = (await _read('nvram get wgc${slot}_priv')).trim().isNotEmpty;
    final rowLeft = await ops.profileLeft(this, slot);
    if (keyLeft || rowLeft) {
      onLog?.call(
          '$label was deleted, but the router still holds its ${keyLeft ? 'private key' : 'profile row'}. '
          'Check it in the web interface, and DELETE again if it is still there.',
          isWarning: true);
    } else {
      onLog?.call('$label configuration cleared.', isSuccess: true);
    }
    await _refreshHold();
  }

  // Bounded wait for [slot]'s interface to leave `wg show interfaces`. Checks before sleeping, so
  // an already-stopped slot costs one command and tests stay instant. Reuses the same injectable
  // cadence as the enable-side verification.
  /// True once the interface has gone, false if it is still up when the polling runs out.
  ///
  /// The caller decides what to do about a false: DELETE carries on clearing the configuration,
  /// because leaving it half-removed would be worse, while DISABLE has nothing left to do and says
  /// so on screen (ID-124). Either way this must not throw - the router has already been told.
  Future<bool> _awaitInterfaceDown(int slot) async {
    for (var attempt = 0; attempt < verifyMaxAttempts; attempt++) {
      if (!(await _read(kUpInterfacesCommand)).contains('wgc$slot')) return true;
      await Future.delayed(verifyPollInterval);
    }
    onLog?.call('${await _label(slot)} is still up after the stop.', isError: true);
    return false;
  }

  // ── Edit: write the user-editable slot parameters back ──────────────────────────────
  // [params] keys are bare (e.g. 'addr', 'priv'). Values are shell-escaped.
  Future<void> writeSlotParams(int slot, Map<String, String> params) async {
    onLog?.call('Saving ${await _label(slot)} parameters...');
    final live = slotKeysFor(routerFirmware);
    for (final e in params.entries) {
      if (!live.contains(e.key)) continue; // stock has no enforce / fw / rip (ARCHITECTURE 5.1; ep_addr_r is on both)
      await _run('nvram set wgc${slot}_${e.key}=${shellSingleQuote(e.value)}');
    }
    // On stock the region must stay in step with its vpnc_clientlist record, which is what the
    // router web UI and fetchSlots both read.
    if (params.containsKey('desc')) {
      _labelCache.remove(slot); // the slot may have just been renamed
      if (isStockFirmware) {
        await _editVpncClientlist((recs) => upsertVpncRecord(recs, slot: slot, desc: params['desc']));
      }
    }
    await _run('nvram commit');
    onLog?.call('${await _label(slot)} parameters saved.', isSuccess: true);
    await _refreshHold();
  }

  /// On Merlin, the guard re-reads which DNS addresses a slot shares with the router, after a slot's DNS was
  /// written or the slot deleted, so the hold follows (ID-636). Nothing to do on stock.
  Future<void> _refreshHold() async {
    if (isStockFirmware) return;
    await MerlinGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog).ensure(quiet: true);
  }

  // ── Watchdog ping-target NVRAM (shared with the ENABLE check & the watchdog script) ─
  Future<(String, String)> readWatchdogPingTargets(int slot) async {
    final primary = await _read('nvram get wgc${slot}_wd_primary_ip');
    final secondary = await _read('nvram get wgc${slot}_wd_secondary_ip');
    return (primary, secondary);
  }

  Future<void> writeWatchdogPingTargets(int slot, String primaryIp, String secondaryIp) async {
    await _run('nvram set wgc${slot}_wd_primary_ip=${shellSingleQuote(primaryIp)}');
    await _run('nvram set wgc${slot}_wd_secondary_ip=${shellSingleQuote(secondaryIp)}');
    await _run('nvram commit');
  }

  /// Seconds since the slot's most recent WireGuard handshake, or null if there has never been
  /// one (`wg` reports 0) or the interface is absent.
  ///
  /// This is the only liveness signal that means the same thing on both firmwares. `wg show
  /// interfaces` only says the device exists - an expired PIA registration still produces one that
  /// sends and never receives - and a ping bound to the tunnel is unreliable on stock, where the
  /// router's own traffic is not routed into wgcN.
  Future<int?> handshakeAge(int slot) async {
    try {
      final out = await _run("wg show wgc$slot latest-handshakes 2>/dev/null | "
          "awk '{if (\$2 > m) m = \$2} END {print m + 0}'");
      final stamp = int.tryParse(out.trim()) ?? 0;
      if (stamp <= 0) return null;
      final now = int.tryParse((await _read('date +%s')).trim());
      if (now == null) return null;
      final age = now - stamp;
      return age < 0 ? 0 : age;
    } catch (_) {
      return null;
    }
  }

// ── A ping through the tunnel, with a 5s timeout ──────────────────────────────────────
  /// True when [ip] answered a ping sent through wgc[slot]. On stock, through the tunnel's routing
  /// table ([kStockTunnelPingBody], ID-396); on Merlin, bound to the tunnel.
  Future<bool> pingViaSlot(String ip, int slot) async {
    final safeIp = shellSingleQuote(ip);
    final cmd = isStockFirmware
        ? 'N=$slot; IP=$safeIp\n$kStockTunnelPingBody'
        // Merlin firmware ping accepts interface name.
        : 'ping -I wgc$slot -c 1 -w 5 $safeIp >/dev/null 2>&1 && echo OK';

    try {
      final out = (await _run(cmd)).trim();
      if (out == 'NOROUTE') {
        onLog?.call('Could not aim the check ping at $ip through wgc$slot, so it was not sent.', isWarning: true);
      }
      return out == 'OK';
    } catch (_) {
      return false;
    }
  }

}

/// The option that makes a stock helper print its version, and the text its output holds for the pinned one (ID-305, ID-834).
/// Read on stock 3.0.0.4.388_24386, 2026-12-11: `-V` prints `@(#) mailsend-go v1.0.15` and `--version` prints `jq-1.8.2`. The
/// service matches it as a whole word, so a pin of 1.8.2 doesn't pass a 1.8.20.
(String, String)? helperVersionProbe(String path) => switch (path) {
      kStockMailsendPath => ('-V', kMailsendBinary.version),
      kStockJqPath => ('--version', 'jq-${kJqBinary.version}'),
      _ => null,
    };

/// The version in a helper's own version line, spelled as its pin is: `@(#) mailsend-go v1.0.13` is `v1.0.13`, and `jq-1.8.1` is
/// `1.8.1`. Null when the line names none.
String? installedHelperVersion(String path, String output) => switch (path) {
      kStockMailsendPath => RegExp(r'\bv\d+(?:\.\d+)+').firstMatch(output)?.group(0),
      kStockJqPath => RegExp(r'\bjq-(\d+(?:\.\d+)+)').firstMatch(output)?.group(1),
      _ => null,
    };
