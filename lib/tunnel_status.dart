// tunnel_status.dart - each tunnel's status from `wg show`, and a speed test through it, for the NETWORK
// screen (ID-600, ID-604).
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
// The status is one read of the router, the same `wg show` the app already uses for handshake ages
// (kHandshakeAgesCommand), plus the watchdog's own log for its restarts. The speed test is the router's own
// throughput to a test server through one tunnel, which depends on the router's CPU (it does the WireGuard
// encryption), the PIA server's load and the distance; it is not the speed a device gets over Wi-Fi
// (plan_network-tunnel-status.md). It is aimed through the tunnel as NETWORK's lookup is, so a request is
// never sent by the WAN and counted as the tunnel's.

import 'l10n.dart';

/// The marker that starts each tunnel's part of [tunnelStatusCommand]'s output.
const String kTunnelStatusMarker = '@@STATUS wgc';

/// What `wg show` and the watchdog's log say about one tunnel. A field is null when the router didn't say.
class TunnelStatus {
  const TunnelStatus({this.handshakeAgeSeconds, this.bytesIn, this.bytesOut, this.endpoint = '', this.restarts});

  /// Seconds since the latest handshake; null when there has been none, or the router's clock wasn't read.
  final int? handshakeAgeSeconds;

  /// Received and sent since the interface came up (`wg show wgcN transfer`).
  final int? bytesIn, bytesOut;

  /// The server's address and port (`wg show wgcN endpoints`), or ''.
  final String endpoint;

  /// The restarts in the watchdog's log for the slot, which the router empties each midnight; null when
  /// the slot has no watchdog log.
  final int? restarts;

  /// Whether the router said anything at all.
  bool get isEmpty => handshakeAgeSeconds == null && bytesIn == null && endpoint.isEmpty && restarts == null;
}

/// The log lines that say the watchdog restarted slot N: Merlin's stop of the tunnel, stock's restart through
/// VPN Fusion, and stock's restart of the interface on a slot with no VPN Fusion row. Read from the
/// watchdog's own script (`_kRestartMerlin`, `_kRestartStock`), not yet measured on a router.
List<String> restartLogPatterns(int slot) =>
    ['Stopping wgc$slot', 'Restarting wgc$slot through VPN Fusion', 'No vpnc_clientlist row for wgc$slot'];

/// One router command that reads each of [slots]' status. Read only.
///
/// For each slot it prints a marker, then `now` (the router's clock), `hs` (the latest handshake as epoch
/// seconds, 0 for none), `xfer` (bytes received and sent), `ep` (the server's address and port) and `rb` (the
/// watchdog log's restarts, empty when there is no log).
///
/// [logDir] is where the watchdog's logs are, the router's `/tmp`; a test points it at a folder of its own.
String tunnelStatusCommand(List<int> slots, {String logDir = '/tmp'}) {
  for (final s in slots) {
    if (s < 1 || s > 5) throw ArgumentError.value(s, 'slots');
  }
  if (!RegExp(r'^[A-Za-z0-9_./:-]+$').hasMatch(logDir)) throw ArgumentError.value(logDir, 'logDir');
  final patterns = [for (final s in slots) restartLogPatterns(s).map((p) => "-e '$p'").join(' ')];
  final perSlot = [
    for (var i = 0; i < slots.length; i++)
      '''
echo
echo "$kTunnelStatusMarker${slots[i]}"
echo "now \$(date +%s)"
echo "hs \$(wg show wgc${slots[i]} latest-handshakes 2>/dev/null | awk '{print \$2}' | head -1)"
echo "xfer \$(wg show wgc${slots[i]} transfer 2>/dev/null | awk '{print \$2, \$3}' | head -1)"
echo "ep \$(wg show wgc${slots[i]} endpoints 2>/dev/null | awk '{print \$2}' | head -1)"
echo "rb \$([ -f $logDir/watchdog_wgc${slots[i]}.log ] && grep -c ${patterns[i]} $logDir/watchdog_wgc${slots[i]}.log 2>/dev/null)"''',
  ];
  return perSlot.join('\n');
}

/// Each slot's [TunnelStatus] from [tunnelStatusCommand]'s output. A slot missing from it is an empty status.
Map<int, TunnelStatus> parseTunnelStatuses(String raw, List<int> slots) {
  final found = <int, TunnelStatus>{};
  for (final part in raw.split(kTunnelStatusMarker).skip(1)) {
    final slot = int.tryParse(part.isEmpty ? '' : part[0]);
    if (slot != null) found[slot] = _statusFrom(part.substring(1));
  }
  return {for (final s in slots) s: found[s] ?? const TunnelStatus()};
}

/// One slot's [TunnelStatus] from its `now`, `hs`, `xfer`, `ep` and `rb` lines.
TunnelStatus _statusFrom(String body) {
  final fields = <String, String>{};
  for (final line in body.split('\n')) {
    final t = line.trim();
    final space = t.indexOf(' ');
    if (space > 0) fields[t.substring(0, space)] = t.substring(space + 1).trim();
  }
  final bytes = (fields['xfer'] ?? '').split(RegExp(r'\s+'));
  return TunnelStatus(
    handshakeAgeSeconds: _handshakeAge(int.tryParse(fields['now'] ?? ''), int.tryParse(fields['hs'] ?? '')),
    bytesIn: bytes.length == 2 ? int.tryParse(bytes[0]) : null,
    bytesOut: bytes.length == 2 ? int.tryParse(bytes[1]) : null,
    endpoint: _plainEndpoint(fields['ep'] ?? ''),
    restarts: int.tryParse(fields['rb'] ?? ''),
  );
}

/// Seconds from the latest handshake to [now]; null when there has been none or the clocks disagree.
int? _handshakeAge(int? now, int? handshake) =>
    now != null && handshake != null && handshake > 0 && now >= handshake ? now - handshake : null;

/// The endpoint as `wg show` prints it, or '' for "(none)" or anything that isn't an address and a port.
String _plainEndpoint(String text) => RegExp(r'^[0-9a-fA-F.:\[\]]+:\d{1,5}$').hasMatch(text) ? text : '';

/// "42 s ago", "5 min ago", "3 h ago", "2 days ago": how long since a handshake.
String formatAge(int seconds) {
  if (seconds < 120) return currentL10n.ageSeconds(seconds);
  if (seconds < 7200) return currentL10n.ageMinutes(seconds ~/ 60);
  if (seconds < 172800) return currentL10n.ageHours(seconds ~/ 3600);
  return currentL10n.ageDays(seconds ~/ 86400);
}

/// "310 B", "1.2 KB", "310 MB", "1.2 GB": bytes in powers of 1000, as a speed is.
String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  if (unit == 0) return '$bytes B';
  final number = value >= 100 ? value.round().toString() : value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return '$number ${units[unit]}';
}

// ---- the speed test (ID-604) ----

/// The server the speed test uses: Andrew's choice, Cloudflare's free speed test, which through a tunnel sees
/// only that tunnel's PIA address, never the home address (plan_network-tunnel-status.md).
class SpeedService {
  const SpeedService();
  String get name => 'Cloudflare';
  String get host => 'speed.cloudflare.com';
  String get sourceUrl => 'https://speed.cloudflare.com';

  /// An address to aim at when the phone's DNS gives none below 128.0.0.0, which stock's tunnel table
  /// needs. speed.cloudflare.com resolves to 162.159.x.x and 172.66.x.x, both above it (measured
  /// 2026-11-24), but Cloudflare's published 104.16.0.0/13 answers for it too, given the name as
  /// SNI and in the URL, which `--resolve` does.
  String get fallbackAddress => '104.16.0.1';

  /// Streams at once, in each direction, because one stream often falls short of a fast line.
  int get streams => 4;

  /// Bytes in each request. Cloudflare refuses a download of 100 MB or more (HTTP 403, measured 2026-11-25),
  /// so a stream repeats requests until the time is up. An upload is held in the router's memory while it
  /// is sent, so it is kept smaller.
  int get downBytesPerRequest => 90000000;
  int get upBytesPerRequest => 20000000;
  String get downPath => '/__down?bytes=$downBytesPerRequest';
  String get upPath => '/__up';

  /// A request that answers at once with nothing, for the latency (ID-703).
  String get pingPath => '/__down?bytes=0';
}

/// The service in use. Change this, and only this, to change server.
const SpeedService kSpeedService = SpeedService();

/// What the confirmation says about the data used, which depends on the speed: a test is a time, not an
/// amount. Cloudflare's own test in a browser is the same, and takes about 40 seconds.
String speedTestDataUse({bool connection = false}) =>
    currentL10n.speedDataUse(connection ? currentL10n.carrierConnection : currentL10n.carrierTunnel, kSpeedSeconds,
        formatBytes(125000 * kSpeedSeconds), formatBytes(12500000 * kSpeedSeconds));

/// The marker that starts the speed test's reply for one tunnel.
const String kSpeedMarker = '@@SPEED wgc';

/// The policy rule priority the stock path uses, its own: 1000 is the watchdog's, 1002 ENABLE's and 1003
/// NETWORK's lookup.
const int kSpeedPriority = 1004;

/// Seconds each direction runs for. A tunnel's speed ramps up (Cloudflare's own graph shows it climbing for
/// seconds), so a short test reads low: 6 MB took a few seconds and gave a fraction of the line's speed.
const int kSpeedSeconds = 20;

/// Samples (about one a second) a direction needs before its figure is their 90th percentile; fewer, or counters
/// that gave nothing, and it is the bytes moved over the window.
const int kSpeedMinSamples = 5;

/// Requests timed for the latency, after one more that opens the connection and is dropped: on a reused
/// connection a request costs one round trip, and the first also pays for the connection (measured
/// 2026-11-25: 187 ms for the first, 62 to 73 ms for the rest).
const int kSpeedLatencyProbes = 20;

/// Pings sent through the tunnel to its inside gateway before the latency probes, one a second (ID-749). They
/// never touch Cloudflare, so they are the baseline its figures are read against.
const int kSpeedPingCount = 8;

/// The router's shell: the `Server-Timing` of every latency probe, as `S <edge> <worker>` lines in the order the probes
/// were made (ID-749). Cloudflare's service says how long it spent on each request (`cfSpeedEdge` and `cfSpeedWorker`,
/// 3 to 800 ms, measured 2026-11-29), and that time is inside the request's own, so a latency that keeps it measures
/// Cloudflare's worker and not the path. Cloudflare's own test takes it off, as the app now does.
const String _kServerTimingShell = r'''awk '/^[Ss]erver-[Tt]iming: cfSpeedEdge/ { e = $0; sub(/.*cfSpeedEdge;dur=/, "", e); sub(/[^0-9.].*/, "", e); w = $0; sub(/.*cfSpeedWorker;dur=/, "", w); sub(/[^0-9.].*/, "", w); print "S " e + 0 " " w + 0 }' "$LH" 2>/dev/null; rm -f "$LH"''';

/// One router command that tests slot [slot]'s speed against [service] at [address] (an IPv4 address below
/// 128.0.0.0 on stock, where a tunnel's table carries only `0.0.0.0/1`).
///
/// Stock aims a rule for the one address into the tunnel's table (10 minus the slot), reads it back with
/// `ip route get`, and takes it out after, answering `@@NOROUTE` and sending nothing when the route isn't
/// through the tunnel. Merlin binds to the tunnel with `--interface`. Download is [SpeedService.streams]
/// curls at once, then upload the same with zeros piped in; each curl prints `D` or `U`, the bytes moved and
/// the seconds it took. Not yet measured on either router.
String tunnelSpeedCommand(int slot, String address, {required bool stock, SpeedService service = kSpeedService}) {
  if (slot < 1 || slot > 5) throw ArgumentError.value(slot, 'slot');
  return _speedCommand(address,
      service: service,
      marker: '$kSpeedMarker$slot',
      iface: 'wgc$slot',
      bind: stock ? '' : ' --interface "wgc$slot"',
      stockSlot: stock ? slot : null);
}

/// Where the speed test keeps what it has printed so far, for the app to read while it runs (ID-745). Removed when it
/// starts and when it ends.
const String kSpeedProgressFile = '/tmp/cfg_speed_progress';

/// The marker that starts the speed test's reply for the internet connection (ID-736).
const String kSpeedWanMarker = '@@SPEED wan';

/// The count-only iptables chains that hold the test's own packets (ID-806): from the speed server into the router, and
/// from the router to it. Measured 2026-12-12 on 3.0.0.4.388_24386 (iptables 1.4.12.2): a chain with a rule and no
/// target only counts, `-nvx` lists its exact counts, and it goes with `-F` and `-X`.
const String kSpeedChainIn = 'CFGSPD_IN', kSpeedChainOut = 'CFGSPD_OUT';

/// The router's shell for the chains (ID-806): `spd_clean` takes them out, as the test starts (a test cut short leaves
/// them) and ends; `spd_rules` puts them in at the top of INPUT and OUTPUT, for the address in `$IP` on port 443;
/// `spd_sample <chain> <tag>` prints `C <tag> <uptime> <packets> <bytes>`. The uptime is read straight after the counts,
/// with the shell's own `read`, so the time between two samples is the time between the two counts. `TS` is
/// tcp_timestamps, for the size of a packet's headers.
const String _kSpeedChainShell = '''spd_clean() {
  while iptables -D INPUT -j $kSpeedChainIn 2>/dev/null; do :; done
  while iptables -D OUTPUT -j $kSpeedChainOut 2>/dev/null; do :; done
  iptables -F $kSpeedChainIn 2>/dev/null; iptables -X $kSpeedChainIn 2>/dev/null
  iptables -F $kSpeedChainOut 2>/dev/null; iptables -X $kSpeedChainOut 2>/dev/null
}
spd_rules() {
  iptables -N $kSpeedChainIn && iptables -A $kSpeedChainIn -s "\$IP" -p tcp --sport 443 && iptables -I INPUT 1 -j $kSpeedChainIn
  iptables -N $kSpeedChainOut && iptables -A $kSpeedChainOut -d "\$IP" -p tcp --dport 443 && iptables -I OUTPUT 1 -j $kSpeedChainOut
  echo "TS \$(cat /proc/sys/net/ipv4/tcp_timestamps 2>/dev/null)"
}
spd_sample() {
  SC=\$(iptables -nvxL "\$1" 2>/dev/null)
  read SU _ < /proc/uptime
  echo "\$SC" | awk -v g="\$2" -v t="\$SU" 'NR == 3 { print "C", g, t, \$1, \$2 }'
}
''';

/// The same speed test as [tunnelSpeedCommand], over the internet connection and not a tunnel (ID-736): nothing is
/// bound to a tunnel, so the router's own traffic leaves by the WAN. The chains count it wherever it goes (ID-806), so
/// which interface the WAN is no longer matters. Cloudflare sees the connection's own address here, not a PIA one.
String wanSpeedCommand(String address, {SpeedService service = kSpeedService}) =>
    _speedCommand(address, service: service, marker: kSpeedWanMarker, iface: 'wan', bind: '', stockSlot: null);

/// The speed test's script. [iface] is the tunnel (`wgcN`, whose inside gateway is pinged) or `wan`, and [bind] what
/// ties each curl to it. [stockSlot] is the slot whose table a stock router needs a rule for, or null where nothing is
/// needed.
String _speedCommand(
  String address, {
  required SpeedService service,
  required String marker,
  required String iface,
  required String bind,
  required int? stockSlot,
}) {
  if (!RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(address)) throw ArgumentError.value(address, 'address');
  final h = service.host;
  final curl = 'curl -s -f -o /dev/null --max-time "\$REM" --resolve "$h:443:\$IP"';
  // Each stream repeats its request until the window is over, the last one cut short at the end of it. A
  // curl that failed outright (exit 28 is only the cut, and --fail makes an HTTP error such as Cloudflare's 429 for too many tests one) ends its stream, so a dead or refused tunnel is not retried.
  // The router's ash (BusyBox 1.25) can't parse `$(( ... $(date) ... ))`, so the time is read on its own line.
  //
  // Each direction reads its own count-only iptables chain once a second, `C <tag> <uptime> <packets> <bytes>`, so
  // the figure can be the 90th percentile of the per-second rates, as Cloudflare's is, and not an average that the
  // ramp-up drags down (ID-806). Until then it read the interface's byte counter and took each reading as one
  // second, which overstated a 550/55 line as 580/58: a reading took a second plus the programs it started, the
  // counter held every packet's headers and every other device's traffic, and Cloudflare counts only the data.
  // The chain holds only this test's packets, each is timed by the router's own clock, and the parser takes the
  // headers off by the packet count.
  String streams(String tag, String chain, String request) => '''
    spd_sample $chain $tag
    NOW=\$(date +%s)
    END=\$((NOW + $kSpeedSeconds))
    K=0
    while [ \$K -lt ${service.streams} ]; do
      (
        while :; do
          NOW=\$(date +%s)
          REM=\$((END - NOW))
          [ "\$REM" -ge 1 ] || break
          $request
          ST=\$?
          [ "\$ST" -eq 0 ] || [ "\$ST" -eq 28 ] || break
        done
      ) &
      K=\$((K + 1))
    done
    J=0
    while [ \$J -lt $kSpeedSeconds ]; do
      sleep 1
      spd_sample $chain $tag
      J=\$((J + 1))
    done
    wait''';
  final down = streams('D', kSpeedChainIn, '$curl$bind -w \'D %{size_download} %{time_total}\\n\' "https://$h${service.downPath}"');
  final up = streams('U', kSpeedChainOut, 'head -c ${service.upBytesPerRequest} /dev/zero | $curl$bind -X POST --data-binary @- '
      '-H \'Content-Type: application/octet-stream\' -w \'U %{size_upload} %{time_total}\\n\' "https://$h${service.upPath}"');
  // The latency comes first, while the tunnel is idle: run during the transfer it would measure the queue the
  // transfer builds. One curl, so the requests share a connection; each `-o` is for the URL after it.
  final ping = '-o /dev/null "https://$h${service.pingPath}"';
  final latency = '    curl -s -f --max-time 15 --resolve "$h:443:\$IP"$bind -D "\$LH" -w \'L %{time_starttransfer} %{time_pretransfer}\\n\' '
      '${List.filled(kSpeedLatencyProbes + 1, ping).join(' ')}';
  // The tunnel's own ping, the baseline for the latency below it (ID-749): the tunnel's inside gateway, which on PIA is
  // the first address of the tunnel's own /16 (answered on all five tunnels, measured 2026-11-29). Nothing is printed
  // where it doesn't answer, and the screen then leaves the line out. On stock the ping needs a rule into the tunnel's
  // table, as the test's own address does ($TBL, set below on stock only): without it the gateway did not answer on
  // 3.0.0.4.388_24386 (measured 2026-11-29, ID-712), and with it the ping was 47 ms against a latency of 48 ms.
  final gwRuleAdd = stockSlot == null ? '' : '      ip rule add to "\$GWA" iif lo lookup "\$TBL" priority $kSpeedPriority 2>/dev/null\n';
  final gwRuleDel = stockSlot == null ? '' : '      while ip rule del to "\$GWA" iif lo lookup "\$TBL" priority $kSpeedPriority 2>/dev/null; do :; done\n';
  final pingShell = iface.startsWith('wgc')
      ? '''    GWA=\$(nvram get ${iface}_addr | cut -d, -f1 | cut -d/ -f1 | awk -F. '{print \$1"."\$2".0.1"}')
    if [ -n "\$GWA" ]; then
$gwRuleAdd      ping -c $kSpeedPingCount -W 2 -I $iface "\$GWA" 2>/dev/null | awk '/time=/ { sub(/.*time=/, ""); sub(/ ms.*/, ""); print "T " \$0 + 0 }'
$gwRuleDel    fi
'''
      : '';
  // A first request says whether Cloudflare will take the test at all. A refusal (HTTP 429 for too many tests
  // from one address, measured 2026-11-25, with `Retry-After: 1967`) has an empty body, so the status and the
  // wait are all there is to show, and nothing more is sent. `000` is no answer. It has to ask for the real
  // download: on that address 1 MB was answered and 10 MB refused, and a tiny request was answered either way.
  // The status comes with the headers, so the rate limit cuts the body at 100 KB/s and 2 s, about 200 KB.
  final gate = '''    HDR=/tmp/cfg_speed_hdr
    CODE=\$(curl -s -o /dev/null -D "\$HDR" --max-time 2 --limit-rate 100k --resolve "$h:443:\$IP"$bind -w '%{http_code}' "https://$h${service.downPath}")
    echo "H \$CODE"
    if [ "\$CODE" = 200 ]; then
$pingShell    LH=/tmp/cfg_speed_lhdr
$latency
    $_kServerTimingShell
    spd_rules
$down
$up
    else
      echo "RA \$(grep -i '^retry-after:' "\$HDR" 2>/dev/null | tr -dc '0-9')"
    fi
    rm -f "\$HDR"''';
  final run = gate;
  final slot = stockSlot;
  final body = slot != null
      ? '''TBL=\$((10 - $slot))
  while ip rule del to "\$IP" iif lo lookup "\$TBL" priority $kSpeedPriority 2>/dev/null; do :; done
  ip rule add to "\$IP" iif lo lookup "\$TBL" priority $kSpeedPriority 2>/dev/null
  if ip route get "\$IP" 2>/dev/null | grep -qE " dev wgc$slot( |\\\$)"; then$run
  else
    echo "@@NOROUTE"
  fi
  while ip rule del to "\$IP" iif lo lookup "\$TBL" priority $kSpeedPriority 2>/dev/null; do :; done'''
      : run;
  // Every line the test prints is also appended to [kSpeedProgressFile], which the app reads while the test runs
  // (ID-745). A `while read` loop and not `tee`, which this router's BusyBox doesn't have.
  // The chains go before and after, whatever happened in between (ID-806).
  return '''IP=$address
${_kSpeedChainShell}rm -f $kSpeedProgressFile
spd_clean
{
echo "$marker"
$body
} | while IFS= read -r L; do echo "\$L"; echo "\$L" >> $kSpeedProgressFile; done
spd_clean
rm -f $kSpeedProgressFile''';
}

/// Where a speed test has got to (ID-745).
enum SpeedPhase { starting, contacting, latency, download, upload }

/// How far a speed test has got, from what it has printed so far: the stage, and for a transfer the seconds done and
/// the latest second's rate.
class SpeedProgress {
  const SpeedProgress(this.phase, {this.second = 0, this.mbit});
  final SpeedPhase phase;
  final int second;
  final double? mbit;

  /// What the screen says while the test runs.
  String get text => switch (phase) {
        SpeedPhase.starting => currentL10n.speedStarting,
        SpeedPhase.contacting => currentL10n.speedContacting(kSpeedService.name),
        SpeedPhase.latency => currentL10n.speedLatency,
        SpeedPhase.download => _transfer(currentL10n.speedDownload),
        SpeedPhase.upload => _transfer(currentL10n.speedUpload),
      };

  String _transfer(String direction) =>
      mbit == null
          ? currentL10n.speedTransfer(direction, second, kSpeedSeconds)
          : currentL10n.speedTransferNow(direction, second, kSpeedSeconds, formatMbit(mbit!));
}

/// [raw] is [kSpeedProgressFile]'s text so far. Nothing printed yet is "starting"; the status answer is "contacting";
/// latency probes follow, then the two directions, each with a `C` sample of its chain as it starts and one about
/// every second of the window (ID-806).
SpeedProgress parseSpeedProgress(String raw) {
  final lines = raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  SpeedProgress transfer(String tag, SpeedPhase phase) {
    final rates = chainRates(_chainSamples(lines.join('\n'), tag), speedHeaderBytes(raw));
    return SpeedProgress(phase, second: rates.length, mbit: rates.isEmpty ? null : rates.last);
  }

  if (lines.any((l) => l.startsWith('C U '))) return transfer('U', SpeedPhase.upload);
  if (lines.any((l) => l.startsWith('C D '))) return transfer('D', SpeedPhase.download);
  if (lines.any((l) => l.startsWith('L ') || l.startsWith('T '))) return const SpeedProgress(SpeedPhase.latency);
  if (lines.any((l) => RegExp(r'^H \d{3}$').hasMatch(l))) return const SpeedProgress(SpeedPhase.contacting);
  return const SpeedProgress(SpeedPhase.starting);
}

/// How one speed test ended.
enum SpeedOutcome {
  /// Both directions gave a figure.
  done,

  /// The router had no route through the tunnel, so nothing was sent.
  noRoute,

  /// Sent through the tunnel, and a direction gave no figure.
  failed,

  /// Cloudflare answered the first request with an HTTP error, such as 429 for too many tests, so no test was run.
  refused,
}

/// A speed test's figures. Mbps, or null for a direction that gave none.
class SpeedResult {
  const SpeedResult(this.outcome,
      {this.downMbit,
      this.upMbit,
      this.latencyMs,
      this.jitterMs,
      this.stalledProbes,
      this.pingMs,
      this.pingJitterMs,
      this.httpStatus,
      this.retryAfterSeconds});
  final SpeedOutcome outcome;
  final double? downMbit, upMbit;

  /// The ping through the tunnel to its own inside gateway, and its jitter (ID-749): the baseline for [latencyMs], which
  /// is Cloudflare's. Null for a test over the internet connection, or when the gateway did not answer.
  final double? pingMs, pingJitterMs;

  /// For [SpeedOutcome.refused]: the HTTP status Cloudflare gave, and how many seconds it said to wait, if it did.
  final int? httpStatus, retryAfterSeconds;

  /// The median time to the first byte of a request on a reused connection, and the mean difference between
  /// consecutive requests (ID-703). Null when the timing gave too few answers; the speed stands without them.
  final double? latencyMs, jitterMs;

  /// How many of the latency probes took over three times the median, left out of [jitterMs] (ID-746).
  final int? stalledProbes;
}

/// The 90th percentile (nearest rank) of [values], which Cloudflare's own test reports so the ramp-up and the
/// odd slow second don't set the figure. Null for none.
double? percentile90(List<double> values) {
  if (values.isEmpty) return null;
  final sorted = [...values]..sort();
  return sorted[(sorted.length * 0.9).ceil() - 1];
}

/// The result from [tunnelSpeedCommand]'s output. A direction fails if no request moved a byte (a request
/// that moved nothing, or took no time, is left out). Otherwise its figure is the 90th percentile of its
/// chain's data rates in the window ([chainRates], ID-806), in Mbps; with fewer than [kSpeedMinSamples] samples,
/// or every one of them 0, it is the bytes the requests moved over the [kSpeedSeconds].
SpeedResult parseSpeedResult(String raw) {
  if (raw.contains('@@NOROUTE')) return const SpeedResult(SpeedOutcome.noRoute);
  final refused = _refusal(raw);
  if (refused != null) return refused;
  final down = _Direction.read(raw, 'D').figure(), up = _Direction.read(raw, 'U').figure();
  final (latency, jitter) = parseLatency(raw);
  final (ping, pingJitter) = parseTunnelPing(raw);
  return SpeedResult(down == null || up == null ? SpeedOutcome.failed : SpeedOutcome.done,
      downMbit: down,
      upMbit: up,
      latencyMs: latency,
      jitterMs: jitter,
      stalledProbes: stalledProbes(raw),
      pingMs: ping,
      pingJitterMs: pingJitter);
}

/// A refusal by the status request's `H <code>` line, with the `RA <seconds>` wait if there is one; null otherwise.
SpeedResult? _refusal(String raw) {
  final status = int.tryParse(RegExp(r'^H (\d{3})$', multiLine: true).firstMatch(raw)?.group(1) ?? '');
  if (status == null || status < 400) return null;
  final wait = int.tryParse(RegExp(r'^RA (\d+)$', multiLine: true).firstMatch(raw)?.group(1) ?? '');
  return SpeedResult(SpeedOutcome.refused, httpStatus: status, retryAfterSeconds: wait);
}

/// One `C <tag> <uptime> <packets> <bytes>` sample of a direction's chain (ID-806).
typedef SpeedSample = ({double at, int packets, int bytes});

/// The bytes of one packet's IP and TCP headers, which the chain counts and Cloudflare's figure doesn't: 20 for IP
/// and 20 for TCP, and 12 more for TCP's timestamps when `TS` is 1, as it is on the router (measured 2026-12-12).
/// A segment merged on the way in, or sent as one large segment, is one packet with one set of headers, so taking
/// them off by the packet count leaves the data.
int speedHeaderBytes(String raw) => RegExp(r'^TS 0$', multiLine: true).hasMatch(raw) ? 40 : 52;

/// The data rates between consecutive samples, in Mbps: the bytes less [headerBytes] for each packet, over the
/// seconds the router's clock says passed. A gap of no time is left out.
List<double> chainRates(List<SpeedSample> samples, int headerBytes) => [
      for (var i = 1; i < samples.length; i++)
        if (samples[i].at > samples[i - 1].at)
          ((samples[i].bytes - samples[i - 1].bytes) - headerBytes * (samples[i].packets - samples[i - 1].packets))
                  .clamp(0, double.infinity) *
              8 /
              (samples[i].at - samples[i - 1].at) /
              1e6,
    ];

/// [raw]'s `C` samples for [tag], in order.
List<SpeedSample> _chainSamples(String raw, String tag) => [
      for (final m in RegExp('^C $tag ([0-9.]+) ([0-9]+) ([0-9]+)\$', multiLine: true).allMatches(raw))
        (at: double.parse(m.group(1)!), packets: int.parse(m.group(2)!), bytes: int.parse(m.group(3)!)),
    ];

/// One direction's lines from [parseSpeedResult]'s input: the bytes its requests moved (`D`/`U` lines), and the
/// samples of its chain (`C`).
class _Direction {
  _Direction(this._bytes, this._rates);

  factory _Direction.read(String raw, String tag) {
    var bytes = 0;
    for (final m in RegExp('^$tag ([0-9]+) ([0-9.]+)\$', multiLine: true).allMatches(raw)) {
      // A request that moved nothing, or took no time, is left out.
      final b = int.parse(m.group(1)!), t = double.parse(m.group(2)!);
      if (b > 0 && t > 0) bytes += b;
    }
    return _Direction(bytes, chainRates(_chainSamples(raw, tag), speedHeaderBytes(raw)));
  }

  final int _bytes;
  final List<double> _rates;

  /// Null when no request moved a byte; the 90th percentile of the rates when there are enough samples and some are
  /// not 0; otherwise the bytes moved over the window.
  double? figure() {
    if (_bytes == 0) return null;
    if (_rates.length < kSpeedMinSamples || !_rates.any((r) => r > 0)) return _bytes * 8 / kSpeedSeconds / 1e6;
    return percentile90(_rates);
  }
}

/// The latency and jitter, in milliseconds, from the `L <first byte> <pretransfer>` lines: a request's time to the
/// first byte less the time before it was sent, which is the time to open a connection when curl had to open one
/// and nothing when it reused one (ID-737). Measured 2026-11-28 on the router: every third probe took 1.3 to 5.3
/// seconds, which as a latency made the jitter 1.5 seconds. A line with the first number only is read as it was.
/// The first line opened the connection and is dropped; the latency is the median of the rest and the jitter
/// the mean difference between consecutive ones, as Cloudflare's own test works it out. The median stays: a high
/// percentile of a latency reports the worst request, where for a speed it reports the best second. Both null with fewer
/// than [kSpeedMinSamples] left, since a median of two says little.
(double?, double?) parseLatency(String raw) {
  final times = _probeTimes(raw);
  if (times.length < kSpeedMinSamples) return (null, null);
  final median = _median(times);
  // The jitter is the mean difference between consecutive probes that were not stalls (ID-746): a request that took
  // seconds on a path that answers in tens of milliseconds is counted apart, by [stalledProbes], and not as a jitter
  // of seconds. Measured 2026-11-28 through wgc5: probes of 40 to 75 ms and two of 4 to 5 seconds gave a jitter of 827 ms.
  final steady = [for (final t in times) if (t <= median * kSpeedStallFactor) t];
  return (median, steady.length < 2 ? null : _meanGap(steady));
}

/// The mean difference between consecutive values, which is the jitter. Needs at least two.
double _meanGap(List<double> values) {
  var gaps = 0.0;
  for (var i = 1; i < values.length; i++) {
    gaps += (values[i] - values[i - 1]).abs();
  }
  return gaps / (values.length - 1);
}

/// The tunnel ping and its jitter, in milliseconds, from the `T <ms>` lines of the pings sent through the tunnel to its
/// inside gateway (ID-749). Both null with fewer than [kSpeedMinSamples] replies, or none: the gateway may not answer.
(double?, double?) parseTunnelPing(String raw) {
  final times = <double>[];
  for (final line in raw.split('\n')) {
    final p = line.trim().split(RegExp(r'\s+'));
    final t = p.length == 2 && p[0] == 'T' ? double.tryParse(p[1]) : null;
    if (t != null && t > 0) times.add(t);
  }
  return times.length < kSpeedMinSamples ? (null, null) : (_median(times), _meanGap(times));
}

/// A probe that took more than this many times the median is a stall: a request that waited, not a jitter of the path.
const double kSpeedStallFactor = 3;

/// How many probes were stalls (see [kSpeedStallFactor]), or null with too few probes to say (ID-746).
int? stalledProbes(String raw) {
  final times = _probeTimes(raw);
  if (times.length < kSpeedMinSamples) return null;
  final limit = _median(times) * kSpeedStallFactor;
  return times.where((t) => t > limit).length;
}

/// The times of the probes after the first, in milliseconds and in the order they were made; see [parseLatency].
///
/// Each probe's `S <edge> <worker>` line, when there is one for every probe, is Cloudflare's own time on the request
/// and comes off it (ID-749). Measured 2026-11-29 through all five tunnels, a probe's time less that was within 2 to 6 ms
/// of the ping to the same server, and its jitter 1 to 4 ms where the raw one was 13 to 281 ms. Without them, or with
/// a different number, the times stand as they were.
List<double> _probeTimes(String raw) {
  final lines = [for (final l in raw.split('\n')) l.trim().split(RegExp(r'\s+'))];
  final probes = [for (final p in lines) if (p[0] == 'L' && p.length >= 2 && p.length <= 3) p];
  final server = [
    for (final p in lines)
      if (p[0] == 'S' && p.length == 3) (double.tryParse(p[1]) ?? 0) + (double.tryParse(p[2]) ?? 0),
  ];
  final matched = server.length == probes.length;
  final times = <double>[];
  // The first probe opened the connection, whatever it reads as, so it is dropped before anything is judged.
  for (var i = 1; i < probes.length; i++) {
    final t = _probeMs(probes[i], matched ? server[i] : 0);
    if (t != null && t > 0) times.add(t);
  }
  return times;
}

/// One probe's time in milliseconds, less the setup time it reports and [server]'s own, or null when it did not read as a number.
double? _probeMs(List<String> probe, double server) {
  final first = double.tryParse(probe[1]);
  if (first == null) return null;
  final setup = probe.length == 3 ? double.tryParse(probe[2]) ?? 0 : 0;
  return ((first - setup) * 1000 - server).toDouble();
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

/// What a refused test says, starting with the HTTP status, then what it means, then the wait Cloudflare
/// asked for in its `Retry-After`: "429, test limit exceeded, try again after about 33 minutes". Cloudflare's
/// body is empty, so there is no message of its own to quote.
String speedRefusedText(SpeedResult r) {
  final reasons = {403: currentL10n.speedForbidden, 429: currentL10n.speedLimit, 503: currentL10n.speedUnavailable};
  final code = r.httpStatus ?? 0;
  final reason = reasons[code] ?? (code >= 500 ? currentL10n.speedServerError : '');
  final wait = r.retryAfterSeconds;
  return '$code${reason.isEmpty ? '' : ', $reason'}, '
      '${wait == null ? currentL10n.tryLater : currentL10n.tryAfter(formatWait(wait))}';
}

/// "40 seconds", "about 33 minutes", "about 3 hours": a wait to read, not to the second.
String formatWait(int seconds) {
  if (seconds < 90) return currentL10n.waitSeconds(seconds);
  if (seconds < 5400) return currentL10n.waitMinutes((seconds / 60).round());
  return currentL10n.waitHours((seconds / 3600).round());
}

/// "18 ms", or "2.3 ms" under 10.
String formatMs(double ms) => '${ms >= 10 ? ms.round().toString() : ms.toStringAsFixed(1)} ms';

/// "87 Mbps", or "3.1 Mbps" under 10.
String formatMbit(double mbit) => '${mbit >= 10 ? mbit.round().toString() : mbit.toStringAsFixed(1)} Mbps';
