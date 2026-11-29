// test/unit/tunnel_status_test.dart - NETWORK's tunnel status from `wg show` (ID-600) and the speed test
// (ID-604): the router commands for each firmware, and the reading of what they print.
import 'dart:io';

import 'package:cfg_pia_wg/tunnel_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart' show findShell;

const _status5 = '''

$kTunnelStatusMarker${5}
now 1000000
hs 999958
xfer 1200000000 310000000
ep 203.0.113.50:1337
rb 2
''';

void main() {
  group('tunnelStatusCommand', () {
    test('reads, for each slot, the clock, the handshake, the transfer, the endpoint and the watchdog log', () {
      final c = tunnelStatusCommand([5, 1]);
      for (final n in [5, 1]) {
        expect(c, contains('$kTunnelStatusMarker$n'));
        expect(c, contains('wg show wgc$n latest-handshakes'));
        expect(c, contains('wg show wgc$n transfer'));
        expect(c, contains('wg show wgc$n endpoints'));
        expect(c, contains('/tmp/watchdog_wgc$n.log'));
      }
      expect(c, contains('date +%s'));
    });

    test('reads only: nothing it sends changes the router', () {
      final c = tunnelStatusCommand([1, 2, 3, 4, 5]);
      expect(c, isNot(contains('nvram set')));
      expect(c, isNot(contains('ip rule')));
      expect(c, isNot(contains('rm ')));
      expect(c, isNot(contains('service ')));
    });

    test('counts the watchdog restarts of both firmwares', () {
      final c = tunnelStatusCommand([3]);
      expect(c, contains("-e 'Stopping wgc3'"));
      expect(c, contains("-e 'Restarting wgc3 through VPN Fusion'"));
      expect(c, contains("-e 'No vpnc_clientlist row for wgc3'"));
    });

    test('refuses a slot that is not 1 to 5', () {
      expect(() => tunnelStatusCommand([0]), throwsArgumentError);
      expect(() => tunnelStatusCommand([6]), throwsArgumentError);
    });
  });

  group('parseTunnelStatuses', () {
    test('reads the handshake age from the router\'s own clock, the bytes, the endpoint and the restarts', () {
      final s = parseTunnelStatuses(_status5, [5])[5]!;
      expect(s.handshakeAgeSeconds, 42);
      expect(s.bytesIn, 1200000000);
      expect(s.bytesOut, 310000000);
      expect(s.endpoint, '203.0.113.50:1337');
      expect(s.restarts, 2);
      expect(s.isEmpty, isFalse);
    });

    test('a handshake of 0 is none, and a slot the router said nothing of is empty', () {
      final s = parseTunnelStatuses('\n${kTunnelStatusMarker}2\nnow 100\nhs 0\nxfer 0 0\nep (none)\nrb \n', [2, 4]);
      expect(s[2]!.handshakeAgeSeconds, isNull);
      expect(s[2]!.endpoint, '');
      expect(s[2]!.restarts, isNull, reason: 'no watchdog log is no count, not none');
      expect(s[2]!.bytesIn, 0);
      expect(s[4]!.isEmpty, isTrue);
    });

    test('a clock behind the handshake gives no age rather than a negative one', () {
      final s = parseTunnelStatuses('\n${kTunnelStatusMarker}1\nnow 100\nhs 200\n', [1])[1]!;
      expect(s.handshakeAgeSeconds, isNull);
    });

    test('an IPv6 endpoint is kept, and text that is not an endpoint is not', () {
      expect(parseTunnelStatuses('\n${kTunnelStatusMarker}1\nep [2001:db8::1]:51820\n', [1])[1]!.endpoint, '[2001:db8::1]:51820');
      expect(parseTunnelStatuses('\n${kTunnelStatusMarker}1\nep wg: command not found\n', [1])[1]!.endpoint, '');
    });

    test('garbage gives an empty status, not an error', () {
      expect(parseTunnelStatuses('', [1])[1]!.isEmpty, isTrue);
      expect(parseTunnelStatuses('nonsense ${kTunnelStatusMarker}x', [1])[1]!.isEmpty, isTrue);
    });
  });

  group('formatting', () {
    test('formatAge', () {
      expect(formatAge(42), '42 s ago');
      expect(formatAge(119), '119 s ago');
      expect(formatAge(120), '2 min ago');
      expect(formatAge(7199), '119 min ago');
      expect(formatAge(7200), '2 h ago');
      expect(formatAge(172800), '2 days ago');
    });

    test('formatBytes', () {
      expect(formatBytes(310), '310 B');
      expect(formatBytes(1200), '1.2 KB');
      expect(formatBytes(310000000), '310 MB');
      expect(formatBytes(1200000000), '1.2 GB');
      expect(formatBytes(0), '0 B');
    });

    test('formatMbit', () {
      expect(formatMbit(87.4), '87 Mbps');
      expect(formatMbit(3.14), '3.1 Mbps');
    });
  });

  group('tunnelSpeedCommand', () {
    test('stock aims one rule at the tunnel, checks the route, sends nothing without it, and takes the rule out', () {
      final c = tunnelSpeedCommand(5, '104.18.40.93', stock: true);
      expect(c, contains('$kSpeedMarker${5}'));
      expect(c, contains('TBL=\$((10 - 5))'));
      expect(c, contains('priority $kSpeedPriority'));
      expect(c, contains('ip route get'));
      expect(c, contains('@@NOROUTE'));
      expect(c, contains(' dev wgc5( |\\\$)'));
      expect(c, isNot(contains('--interface')));
      expect(RegExp(r'ip rule del').allMatches(c).length, 3, reason: 'the test address cleared before adding and again after, and the gateway ping\'s');
      expect(c.lastIndexOf('ip rule del'), greaterThan(c.lastIndexOf('curl')), reason: 'the rule is removed after the last curl');
    });

    // ID-712, measured on stock 3.0.0.4.388_24386 on 2026-11-29: the tunnel's inside gateway did not answer a ping until a rule
    // sent it into the tunnel's table, so the "Tunnel ping" line, the baseline for the latency, was missing.
    test('stock gives the gateway ping its own rule into the tunnel\'s table, before the ping and removed after it', () {
      final c = tunnelSpeedCommand(1, '104.18.40.93', stock: true);
      final add = c.indexOf('ip rule add to "\$GWA" iif lo lookup "\$TBL" priority $kSpeedPriority');
      final ping = c.indexOf('ping -c');
      final del = c.indexOf('ip rule del to "\$GWA"');
      expect(add, greaterThan(0));
      expect(ping, greaterThan(add));
      expect(del, greaterThan(ping));
      expect(tunnelSpeedCommand(1, '104.18.40.93', stock: false), isNot(contains('\$GWA" iif lo')), reason: 'Merlin needs none');
    });

    test('Merlin binds to the tunnel and adds no rule', () {
      final c = tunnelSpeedCommand(2, '104.18.40.93', stock: false);
      expect(c, contains('--interface "wgc2"'));
      expect(c, isNot(contains('ip rule')));
      expect(c, isNot(contains('@@NOROUTE')));
    });

    test('downloads and uploads at once on every stream, to the service, with the hostname for TLS and the address for the route', () {
      const s = kSpeedService;
      final c = tunnelSpeedCommand(1, '104.18.40.93', stock: false);
      expect(c, contains('IP=104.18.40.93'));
      expect(c, contains('--resolve "${s.host}:443:\$IP"'));
      expect(c, contains('https://${s.host}${s.downPath}'));
      expect(c, contains('https://${s.host}${s.upPath}'));
      expect(c, contains('-lt ${s.streams}'));
      expect(c, contains('head -c ${s.upBytesPerRequest} /dev/zero'));
      expect(RegExp(r'\bwait\b').allMatches(c).length, 2, reason: 'each direction is waited for before the next');
    });

    // ID-701: 6 MB took a few seconds and read a fraction of the line's speed, since a tunnel ramps up.
    test('each stream repeats its request for the window, and the last is cut at the end of it', () {
      final c = tunnelSpeedCommand(1, '104.18.40.93', stock: false);
      expect(RegExp(r'END=\$\(\(NOW \+ 20\)\)').allMatches(c).length, 2, reason: 'a 20 s window for each direction');
      expect(c, isNot(contains(r'$($(')), reason: "the router's ash can't parse a command substitution inside arithmetic");
      expect(c, isNot(contains(r'$((END - $(')));
      expect(c, contains('--max-time "\$REM"'));
      expect(c, contains('curl -s -f '), reason: 'an HTTP error such as 429 ends the stream, not a loop of refused requests');
      expect(c, contains('[ "\$ST" -eq 28 ]'), reason: 'the cut is how a request ends, not a failure');
      expect(kSpeedService.downBytesPerRequest, lessThan(100000000), reason: 'Cloudflare refuses 100 MB and over with a 403');
    });

    // ID-704: Cloudflare's figure is a 90th percentile, and the plain average over a window that ramps up reads low.
    test('each direction reads the tunnel\'s own byte counter every second, after two baseline seconds', () {
      final c = tunnelSpeedCommand(5, '104.18.40.93', stock: false);
      expect(c, contains('/sys/class/net/wgc5/statistics/rx_bytes'));
      expect(c, contains('/sys/class/net/wgc5/statistics/tx_bytes'));
      expect(c, contains('echo "Z D '));
      expect(c, contains('echo "R U '));
      expect(c, contains('-lt $kSpeedBaselineSeconds ]'));
      expect(RegExp(r'sleep 1').allMatches(c).length, 4, reason: 'one in each baseline and each sampling loop, two directions');
    });

    // ID-703: measured on a Merlin router, 2026-11-25: 187 ms for the first request, 62 to 73 ms for the rest.
    test('the latency is one curl of twenty-one requests, before the transfers, on the same route', () {
      final c = tunnelSpeedCommand(2, '104.18.40.93', stock: false);
      final ping = RegExp(r'__down\?bytes=0').allMatches(c).length;
      expect(ping, kSpeedLatencyProbes + 1, reason: 'one opens the connection and is dropped');
      expect(c, contains(r"-w 'L %{time_starttransfer} %{time_pretransfer}\n'"), reason: 'the setup time comes too, to be taken off (ID-737)');
      expect(c.indexOf('bytes=0'), lessThan(c.lastIndexOf('bytes=90000000')), reason: 'while the tunnel is idle');
      final line = c.split('\n').firstWhere((l) => l.contains('time_starttransfer'));
      expect(line, contains('--interface "wgc2"'));
      expect(line, contains('--resolve "speed.cloudflare.com:443:\$IP"'));
      expect(RegExp(r'curl [^\n]*time_starttransfer').allMatches(c).length, 1, reason: 'a single curl, so the requests share a connection');
    });

    test('a first request checks the status, and the transfers run only on a 200', () {
      final c = tunnelSpeedCommand(2, '104.18.40.93', stock: false);
      expect(c, contains(r'-D "$HDR"'));
      expect(c, contains(r"-w '%{http_code}'"));
      expect(c, contains(r'echo "H $CODE"'));
      expect(c, contains(r'if [ "$CODE" = 200 ]; then'));
      expect(c, contains('retry-after'));
      expect(c.indexOf('echo "H '), lessThan(c.indexOf('time_starttransfer')));
      expect(RegExp('bytes=90000000').allMatches(c).length, 2, reason: 'the status request, and the streams');
      expect(c.indexOf(r'if [ "$CODE" = 200 ]'), lessThan(c.lastIndexOf('bytes=90000000')), reason: 'no stream runs on a refusal');
      expect(c, contains('--limit-rate 100k'), reason: 'the status request moves about 200 KB, not a download');
    });

    test('refuses a slot that is not 1 to 5 and an address that is not IPv4', () {
      expect(() => tunnelSpeedCommand(6, '104.18.40.93', stock: true), throwsArgumentError);
      expect(() => tunnelSpeedCommand(1, 'speed.cloudflare.com', stock: true), throwsArgumentError);
      expect(() => tunnelSpeedCommand(1, '1.2.3.4; reboot', stock: true), throwsArgumentError);
    });
  });

  // ID-736: the same test over the internet connection. Nothing is bound to a tunnel, so the router's own traffic
  // leaves by the WAN, and the byte counters are those of whichever interface the carrying WAN uses.
  group('wanSpeedCommand', () {
    final wan = wanSpeedCommand('162.159.140.220');
    final tunnel = tunnelSpeedCommand(1, '162.159.140.220', stock: false);

    test('starts with its own marker, so the reply is the internet connection\'s and not a tunnel\'s', () {
      expect(wan, contains('echo "$kSpeedWanMarker"'));
      expect(wan, isNot(contains(kSpeedMarker)));
      expect(tunnel, isNot(contains(kSpeedWanMarker)));
    });

    test('reads the interface from the WAN carrying the traffic, by wan1_primary, and the ppp one first', () {
      expect(wan, contains('U=0; [ "\$(nvram get wan1_primary)" = 1 ] && U=1'));
      expect(wan, contains(r'wan${U}_pppoe_ifname'));
      expect(wan, contains(r'wan${U}_ifname'));
      expect(wan, isNot(contains('wan_primary)')), reason: 'wan_primary can be stale (ID-729)');
    });

    test('counts that interface, once a second, in both directions', () {
      expect(wan, contains(r'F=/sys/class/net/$IFN/statistics/rx_bytes'));
      expect(wan, contains(r'F=/sys/class/net/$IFN/statistics/tx_bytes'));
      expect(wan, isNot(contains('wgc')), reason: 'no tunnel is named anywhere in it');
    });

    test('binds nothing and adds no rule, and otherwise asks Cloudflare exactly as the tunnel test does', () {
      expect(wan, isNot(contains('--interface')));
      expect(wan, isNot(contains('ip rule')));
      expect(tunnel, contains('--interface "wgc1"'), reason: 'control: a tunnel binds');
      for (final shared in ['--resolve "speed.cloudflare.com:443:\$IP"', "-w 'D %{size_download} %{time_total}", "-w 'U %{size_upload}", 'H \$CODE']) {
        expect(wan, contains(shared));
        expect(tunnel, contains(shared));
      }
    });

    test('refuses an address that is not an IPv4 address', () {
      expect(() => wanSpeedCommand('speed.cloudflare.com'), throwsArgumentError);
    });

    // Measured 2026-11-28: the router's ash does `$((a - b))` in 32 bits, so the WAN's counter, at 26 GB, gave a
    // difference of 0 for every second of a test that moved over 200 Mbps. A tunnel would do the same past 2 GB.
    test('subtracts the byte counters in awk, in both the internet and the tunnel test, and never in shell arithmetic', () {
      for (final script in [wan, tunnel, tunnelSpeedCommand(2, '162.159.140.220', stock: true)]) {
        expect(script, isNot(contains('CUR - LAST')));
        expect(script, contains('diffb() { awk'));
        expect(script, contains(r'$(diffb "$CUR" "$LAST")'));
      }
    });

    test('the difference function is right for counters past 2 GB', () {
      final shell = findShell();
      if (shell == null) return markTestSkipped('no POSIX shell');
      final fn = wan.split('\n').firstWhere((l) => l.startsWith('diffb()'));
      final r = Process.runSync(shell, ['-c', '$fn\ndiffb 26053179683 26050464826; echo; diffb 100 40; echo; diffb 5 5']);
      expect(('${r.stdout}'.trim().split('\n')), ['2714857', '60', '0'], reason: '${r.stderr}');
    });

    test('is a script the router\'s shell accepts', () {
      final shell = findShell();
      if (shell == null) return markTestSkipped('no POSIX shell');
      final r = Process.runSync(shell, ['-n', '-c', wan]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });
  });

  // ID-745: the test says how far it has got. Every line it prints is also appended to a file on the router, which the
  // app reads while the test runs.
  group('the speed test\'s progress (ID-745)', () {
    final scripts = {
      'tunnel, Merlin': tunnelSpeedCommand(5, '162.159.140.220', stock: false),
      'tunnel, stock': tunnelSpeedCommand(5, '162.159.140.220', stock: true),
      'internet': wanSpeedCommand('162.159.140.220'),
    };

    test('every script keeps its output in the progress file, clears it first and last, and never uses tee', () {
      for (final e in scripts.entries) {
        final s = e.value;
        expect(s, contains('rm -f $kSpeedProgressFile\n{\necho "@@SPEED'), reason: e.key);
        expect(s, contains('} | while IFS= read -r L; do echo "\$L"; echo "\$L" >> $kSpeedProgressFile; done'), reason: e.key);
        expect(s.trimRight(), endsWith('rm -f $kSpeedProgressFile'), reason: e.key);
        expect(s, isNot(contains('tee')), reason: '${e.key}: this router has no tee, and a pipe to it kills the script');
      }
    });

    test('the loop passes every line through and keeps a copy in the file, in a real shell', () async {
      final shell = findShell();
      if (shell == null) return markTestSkipped('no POSIX shell');
      final dir = Directory.systemTemp.createTempSync('speed_progress_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = '${dir.path}/progress'.replaceAll('\\', '/');
      final loop = scripts['internet']!.split('\n').firstWhere((l) => l.startsWith('} | while')).replaceAll(kSpeedProgressFile, file);
      final r = Process.runSync(shell, ['-c', '{\necho "@@SPEED wan"\necho "R D 62500000"\n$loop\ncat $file']);
      expect('${r.stdout}'.trim().split('\n'), ['@@SPEED wan', 'R D 62500000', '@@SPEED wan', 'R D 62500000'], reason: '${r.stderr}');
    });

    test('nothing printed yet is starting; the status answer is contacting; the probes are latency', () {
      expect(parseSpeedProgress('').phase, SpeedPhase.starting);
      expect(parseSpeedProgress('@@SPEED wan\n').phase, SpeedPhase.starting);
      expect(parseSpeedProgress('@@SPEED wan\nH 200\n').phase, SpeedPhase.contacting);
      expect(parseSpeedProgress('@@SPEED wan\nH 200\nL 0.19\nL 0.03\n').phase, SpeedPhase.latency);
      expect(parseSpeedProgress('H 200\nL 0.19\n').text, 'Measuring latency...');
      expect(parseSpeedProgress('H 200\n').text, 'Contacting Cloudflare...');
    });

    test('a download says the seconds done and the latest second\'s rate, from its bytes', () {
      final p = parseSpeedProgress('H 200\nL 0.19\nZ D 0\nZ D 0\nR D 50000000\nR D 62500000\nR D 75000000\n');
      expect(p.phase, SpeedPhase.download);
      expect(p.second, 3);
      expect(p.mbit, 600);
      expect(p.text, 'Download: 3 of 20 s, 600 Mbps now');
    });

    test('the baseline seconds before the window are the start of the transfer, with no rate yet', () {
      expect(parseSpeedProgress('H 200\nZ D 100\n').text, 'Download: 0 of 20 s');
    });

    test('an upload takes over once its lines appear, whatever the download printed', () {
      final p = parseSpeedProgress('H 200\nZ D 0\nR D 62500000\nZ U 0\nR U 6250000\nR U 7500000\n');
      expect(p.phase, SpeedPhase.upload);
      expect(p.second, 2);
      expect(p.text, 'Upload: 2 of 20 s, 60 Mbps now');
    });

    test('lines that are not progress are ignored, so a cut-off last line cannot break it', () {
      expect(parseSpeedProgress('H 200\nZ D 0\nR D 6\nR D').second, 1, reason: 'the line with no number is not a second');
      expect(parseSpeedProgress('garbage\n\n   \n').phase, SpeedPhase.starting);
    });
  });

  group('parseSpeedResult', () {
    test('sums the bytes of every request and divides by the window', () {
      const raw = '''
@@SPEED wgc5
D 90000000 9.0
D 90000000 9.5
D 60000000 20.0
D 90000000 9.2
D 40000000 11.0
U 20000000 4.0
U 20000000 4.5
U 12000000 20.0
''';
      final r = parseSpeedResult(raw);
      expect(r.outcome, SpeedOutcome.done);
      expect(r.downMbit, closeTo(370000000 * 8 / kSpeedSeconds / 1e6, 1e-9));
      expect(r.upMbit, closeTo(52000000 * 8 / kSpeedSeconds / 1e6, 1e-9));
    });

    // The first second of a ramp-up is 188 Mbps and the rest 284 to 438: measured on a Merlin router, 2026-11-25.
    test('with a second-by-second rate the figure is its 90th percentile, less the baseline, per direction', () {
      final rates = [23.5, 52, 49.25, 49.25, 51.75, 54.75, 43.5, 40, 36.9, 46.6, 42.25, 49, 44.1, 35.5, 47.5, 47.6, 47.4, 41.25, 45.5, 41.9];
      final raw = StringBuffer('@@SPEED wgc1\nZ D 0\nZ D 1000000\nD 90000000 9.0\nD 1 0.1\n');
      for (final r in rates) {
        raw.write('R D ${(r * 1e6 / 8).round()}\n');
      }
      raw.write('Z U 0\nU 20000000 4.0\nR U 5000000\nR U 5000000\nR U 5000000\nR U 5000000\nR U 6250000\n');
      final r = parseSpeedResult('$raw');
      // 20 samples: the 90th percentile is the 18th smallest; the baseline averages 500000 B/s, 4 Mbps.
      final sorted = [...rates]..sort();
      expect(r.downMbit, closeTo(sorted[17] - 4.0, 0.01));
      expect(r.upMbit, closeTo(50.0, 0.01), reason: '5 samples: 40, 40, 40, 40, 50 Mbps, nearest rank 5 of 5');
    });

    test('a baseline above a second\'s rate leaves that second at 0, never negative', () {
      final r = parseSpeedResult('Z D 10000000\nD 9000000 1.0\n${'R D 1000000\n' * 5}U 1 1\n');
      expect(r.downMbit, 0);
    });

    test('too few samples, or counters that read nothing, fall back to the bytes moved over the window', () {
      final few = parseSpeedResult('D 50000000 5.0\nR D 9000000\nR D 9000000\nU 20000000 2.0\n');
      expect(few.downMbit, closeTo(50000000 * 8 / kSpeedSeconds / 1e6, 1e-9));
      final zeros = parseSpeedResult('D 50000000 5.0\n${'R D 0\n' * 20}U 20000000 2.0\n${'R U 0\n' * 20}');
      expect(zeros.downMbit, closeTo(50000000 * 8 / kSpeedSeconds / 1e6, 1e-9));
      expect(zeros.upMbit, closeTo(20000000 * 8 / kSpeedSeconds / 1e6, 1e-9));
    });

    test('samples of one direction are not read as the other\'s, and a direction that moved no bytes fails whatever its counter said', () {
      final r = parseSpeedResult('${'R D 5000000\n' * 20}D 0 1.0\nU 20000000 2.0\n${'R U 1000000\n' * 20}');
      expect(r.outcome, SpeedOutcome.failed);
      expect(r.downMbit, isNull);
      expect(r.upMbit, closeTo(8.0, 1e-9));
    });

    test('latency is the median of the requests after the first, jitter the mean difference between neighbours', () {
      final (latency, jitter) = parseLatency('L 0.187593\nL 0.066768\nL 0.070875\nL 0.069671\nL 0.061969\nL 0.064615\nL 0.073440\n');
      // After the first: 66.768, 70.875, 69.671, 61.969, 64.615, 73.44; the median is the mean of 66.768 and 69.671.
      expect(latency, closeTo((66.768 + 69.671) / 2, 1e-6));
      expect(jitter, closeTo((4.107 + 1.204 + 7.702 + 2.646 + 8.825) / 5, 1e-6));
    });

    // ID-737, measured 2026-11-28 on the router over the NBN: every third probe took 1.3 to 5.3 seconds and the rest about 50
    // ms. As a latency that made the jitter about 1.5 seconds. The slow ones carry a pretransfer time of nearly as much, so
    // taking it off leaves the request's own time.
    group('a probe that had to open a connection (ID-737)', () {
      // Real probe times from the first of those runs: time to first byte, with the pretransfer time each had to carry.
      const spiky = 'L 0.150511 0.099\nL 0.052768 0.0001\nL 1.862557 1.813\nL 0.049729 0.0001\nL 0.046610 0.0001\n'
          'L 1.279000 1.232\nL 0.047600 0.0001\nL 0.047358 0.0001\nL 2.188012 2.139\nL 0.044210 0.0001\nL 0.050046 0.0001\n';

      test('has its setup time taken off, so the latency and jitter are those of the requests', () {
        final (latency, jitter) = parseLatency(spiky);
        expect(latency, inInclusiveRange(44, 53), reason: 'the median of about 50 ms requests');
        expect(jitter, lessThan(5), reason: 'was about 1500 ms with the setup in');
      });

      test('the same lines without the second number read as before, and the stalls are left out of the jitter and counted (ID-746)', () {
        final old = spiky.split('\n').map((l) => l.split(' ').take(2).join(' ')).join('\n');
        final (latency, jitter) = parseLatency(old);
        expect(latency, inInclusiveRange(48, 51), reason: 'the median does not move for the spikes');
        expect(jitter, lessThan(10), reason: 'the stalled probes are not a jitter');
        expect(stalledProbes(old), 3, reason: 'the three probes of over a second');
      });

      test('a request that is only the setup time reads as no time, and is not a probe', () {
        expect(parseLatency('L 0.5 0.5\nL 0.1 0.2\nL 0.05 0.0\nL 0.05 0.0\nL 0.05 0.0\nL 0.05 0.0\nL 0.05 0.0\n').$1, closeTo(50, 1e-6));
      });

      test('twenty probes after the one that opens the connection are asked for, and the median is of those', () {
        expect(kSpeedLatencyProbes, 20);
      });
    });

    // ID-746: the real probes of a test through wgc5 on 2026-11-28, which read 525 Mbps down and 56 up. The set-up time was
    // 0.0001 s on every probe after the first, so the 4 to 5 second probes were not connections being opened: they were
    // requests that stalled, and as a jitter they read 827 ms.
    group('stalled probes (ID-746)', () {
      const real = 'L 0.149883 0.086125\nL 0.053637 0.000232\nL 0.041261 0.000153\nL 0.210855 0.000100\nL 0.047957 0.000133\n'
          'L 0.039969 0.000137\nL 0.063862 0.000109\nL 0.054846 0.000143\nL 0.046901 0.000130\nL 0.051467 0.000115\n'
          'L 0.051083 0.000133\nL 0.075852 0.000138\nL 0.050419 0.000129\nL 0.045006 0.000121\nL 0.044676 0.000120\n'
          'L 0.316294 0.000100\nL 0.051072 0.000231\nL 0.061589 0.000096\nL 5.280286 0.000116\nL 0.048598 0.000171\n'
          'L 4.315792 0.000164\n';

      test('a probe over three times the median is counted as stalled, and left out of the jitter', () {
        final (latency, jitter) = parseLatency(real);
        expect(latency, inInclusiveRange(49, 53));
        expect(stalledProbes(real), 4, reason: '0.21, 0.32, 4.3 and 5.3 seconds');
        expect(jitter, inInclusiveRange(4, 14), reason: 'the 16 steady probes, as against 827 ms with the stalls in');
      });

      test('with no stalls nothing changes: the jitter is the mean difference, and none are counted', () {
        const steady = 'L 0.187593\nL 0.066768\nL 0.070875\nL 0.069671\nL 0.061969\nL 0.064615\nL 0.073440\n';
        expect(parseLatency(steady).$2, closeTo((4.107 + 1.204 + 7.702 + 2.646 + 8.825) / 5, 1e-6));
        expect(stalledProbes(steady), 0);
      });

      test('the limit is three times the median, and a probe at the limit is not a stall', () {
        // After the first: 10, 10, 10, 10, 30, 31 ms: the median is 10, so 30 is at the limit and 31 is over it.
        const lines = 'L 0.5\nL 0.010\nL 0.010\nL 0.010\nL 0.010\nL 0.030\nL 0.031\n';
        expect(stalledProbes(lines), 1);
        expect(kSpeedStallFactor, 3);
      });

      test('too few probes to judge give null, and the result carries the count', () {
        expect(stalledProbes('L 0.5\nL 0.01\nL 0.01\n'), isNull);
        expect(parseSpeedResult('H 200\n$real').stalledProbes, 4);
      });
    });

    test('too few latency answers, or none that are figures, give null and leave the speed alone', () {
      expect(parseLatency('L 0.19\nL 0.07\nL 0.07\n'), (null, null));
      expect(parseLatency('L x\nL 0\nL -1\nL\n'), (null, null));
      expect(parseLatency(''), (null, null));
      final r = parseSpeedResult('D 90000000 9.0\nU 20000000 4.0\nL 0.19\n');
      expect(r.outcome, SpeedOutcome.done);
      expect(r.latencyMs, isNull);
      expect(r.jitterMs, isNull);
    });

    test('an odd number of answers has the middle one for its median', () {
      final (latency, _) = parseLatency('L 1\nL 0.010\nL 0.030\nL 0.020\nL 0.050\nL 0.040\n');
      expect(latency, closeTo(30, 1e-6));
    });

    test('formatMs', () {
      expect(formatMs(66.4), '66 ms');
      expect(formatMs(2.34), '2.3 ms');
    });

    // ID-705: measured on wgc5, 2026-11-25: HTTP 429, an empty body, and Retry-After: 1967.
    test('a refused status check is the status and the wait, whatever else was printed', () {
      final r = parseSpeedResult('@@SPEED wgc5\nH 429\nRA 1967\n');
      expect(r.outcome, SpeedOutcome.refused);
      expect(r.httpStatus, 429);
      expect(r.retryAfterSeconds, 1967);
      expect(r.downMbit, isNull);
    });

    test('a refusal without a Retry-After says to try later, and a 200 or no answer is not a refusal', () {
      final r = parseSpeedResult('H 403\nRA \n');
      expect(r.outcome, SpeedOutcome.refused);
      expect(r.retryAfterSeconds, isNull);
      expect(speedRefusedText(r), '403, forbidden, try again later');
      expect(parseSpeedResult('H 000\nRA \n').outcome, SpeedOutcome.failed, reason: 'no answer at all is the generic failure');
      expect(parseSpeedResult('H 200\nD 90000000 9.0\nU 20000000 4.0\n').outcome, SpeedOutcome.done);
    });

    test('speedRefusedText names the status, what it means and the wait', () {
      String text(int status, int? wait) => speedRefusedText(SpeedResult(SpeedOutcome.refused, httpStatus: status, retryAfterSeconds: wait));
      expect(text(429, 1967), '429, test limit exceeded, try again after about 33 minutes');
      expect(text(503, 30), '503, service unavailable, try again after 30 seconds');
      expect(text(502, 7200), '502, server error, try again after about 2 hours');
      expect(text(418, null), '418, try again later');
      expect(text(429, 1967), startsWith('429'), reason: 'the HTTP code comes first');
    });

    test('formatWait reads as a wait, not to the second', () {
      expect(formatWait(30), '30 seconds');
      expect(formatWait(89), '89 seconds');
      expect(formatWait(90), 'about 2 minutes');
      expect(formatWait(1967), 'about 33 minutes');
      expect(formatWait(5399), 'about 90 minutes');
      expect(formatWait(5400), 'about 2 hours');
    });

    test('percentile90 is the nearest rank', () {
      expect(percentile90([]), isNull);
      expect(percentile90([5]), 5);
      expect(percentile90([for (var i = 1; i <= 10; i++) i.toDouble()]), 9);
      expect(percentile90([for (var i = 20; i >= 1; i--) i.toDouble()]), 18);
    });

    test('no route is reported as such, whatever else it printed', () {
      expect(parseSpeedResult('@@SPEED wgc5\n@@NOROUTE\n').outcome, SpeedOutcome.noRoute);
    });

    test('a direction with no figure fails the test, and keeps the other\'s', () {
      final r = parseSpeedResult('D 6000000 4.0\nU 0 0.0\n');
      expect(r.outcome, SpeedOutcome.failed);
      expect(r.downMbit, isNotNull);
      expect(r.upMbit, isNull);
    });

    test('nothing at all, or lines that are not figures, fail', () {
      expect(parseSpeedResult('').outcome, SpeedOutcome.failed);
      expect(parseSpeedResult('D x y\nU 1\ncurl: (28) timed out\n').outcome, SpeedOutcome.failed);
    });

    test('a request that moved nothing is left out and the others still count', () {
      final r = parseSpeedResult('D 0 20.0\nD 60000000 4.0\nU 20000000 2.0\nU 0 20.0\n');
      expect(r.outcome, SpeedOutcome.done);
      expect(r.downMbit, closeTo(60000000 * 8 / kSpeedSeconds / 1e6, 1e-9));
    });
  });

  group('the speed service', () {
    test('is Cloudflare, and the confirmation says how much, to whom, and what they see', () {
      expect(kSpeedService.host, 'speed.cloudflare.com');
      expect(speedTestDataUse(), contains('20 seconds each way'));
      expect(speedTestDataUse(), contains('about 2.5 MB for each 1 Mbps'));
      expect(speedTestDataUse(), contains('a 100 Mbps tunnel uses about 250 MB each way'));
    });
  });
}
