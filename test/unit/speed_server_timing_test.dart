// ID-749: the latency has Cloudflare's own time on each probe taken off, and the tunnel's ping is the baseline.
//
// The figures are from the router, 2026-11-29: the probes through wgc5 (Melbourne) as `raw/server` pairs, in
// milliseconds, and one whole test through wgc1 (Auckland) kept in `.claude/testing/`.

import 'package:cfg_pia_wg/tunnel_status.dart';
import 'package:flutter_test/flutter_test.dart';

/// [pairs] as the router prints them: a first probe that opens the connection, then each `raw/server` pair as an `L` line
/// (seconds, no set-up time) and, when [withServerTime], an `S` line.
String _probes(String pairs, {bool withServerTime = true}) {
  final out = StringBuffer('L 0.300000 0.200000\n');
  final server = StringBuffer('S 3 20\n');
  for (final pair in pairs.split(' ')) {
    final p = pair.split('/');
    out.writeln('L ${double.parse(p[0]) / 1000} 0.0001');
    server.writeln('S 0 ${p[1]}');
  }
  return withServerTime ? '$out$server' : out.toString();
}

const _wgc5 = '46.4/28 54.7/42 34.9/22 38.6/26 37.5/24 39.4/25 35.5/22 39.0/26 53.4/41 39.4/26 '
    '46.6/33 40.8/27 155.6/142 40.7/27 36.0/22 95.0/80 51.3/38 66.0/51 40.2/27 39.6/26';

void main() {
  group('the latency, less Cloudflare\'s time on each request', () {
    test('through wgc5 it reads the path, and the jitter is the path\'s', () {
      final (latency, jitter) = parseLatency(_probes(_wgc5));
      expect(latency, closeTo(13.6, 0.3), reason: 'the ping to the same server was 10 to 12 ms');
      expect(jitter, lessThan(1.5), reason: 'it was 24 ms before, with the probes of 95 and 155 ms');
    });

    test('without the server times the probes stand as they were', () {
      final (latency, jitter) = parseLatency(_probes(_wgc5, withServerTime: false));
      expect(latency, closeTo(40.5, 0.3));
      expect(jitter, greaterThan(5));
    });

    test('a different number of server times is not matched to the probes', () {
      final raw = '${_probes(_wgc5, withServerTime: false)}S 0 20\nS 0 20\n';
      final (latency, _) = parseLatency(raw);
      expect(latency, closeTo(40.5, 0.3));
    });

    test('a request less its server time that is not above 0 is left out', () {
      final (latency, _) = parseLatency(_probes('10/30 20/5 20/5 20/5 20/5 20/5 20/5'));
      expect(latency, closeTo(15, 0.1));
    });
  });

  group('the tunnel ping', () {
    test('is the median of the replies and their jitter', () {
      final (ping, jitter) = parseTunnelPing('T 44.175\nT 45.304\nT 45.271\nT 43.738\nT 45.637\nT 42.94\nT 45.001\nT 44.849\n');
      expect(ping, closeTo(44.9, 0.1));
      expect(jitter, closeTo(1.36, 0.05));
    });

    test('is null with fewer than five replies, or none', () {
      expect(parseTunnelPing('T 44.1\nT 45.3\nT 45.2\nT 43.7\n'), (null, null));
      expect(parseTunnelPing(''), (null, null));
    });

    test('ignores lines that are not replies', () {
      expect(parseTunnelPing('H 200\nT x\nT 0\nL 0.07 0.0001\n'), (null, null));
    });
  });

  group('the whole test through wgc1', () {
    const raw = '''@@SPEED wgc1
H 200
T 44.175
T 45.304
T 45.271
T 43.738
T 45.637
T 42.94
T 45.001
T 44.849
L 0.531153 0.122562
L 0.071330 0.000195
L 0.068695 0.000109
L 0.065837 0.000093
L 0.066669 0.000094
L 0.073043 0.000107
L 0.099495 0.000121
L 0.069143 0.000132
L 0.096576 0.000120
L 0.073236 0.000218
L 0.067676 0.000148
L 0.081640 0.000105
L 0.065667 0.000181
L 0.095254 0.000147
L 0.072115 0.000165
L 0.064722 0.000155
L 0.066123 0.000144
L 0.062990 0.000104
L 0.065831 0.000097
L 0.071933 0.000108
L 0.094403 0.000230
S 3 19
S 3 16
S 3 17
S 3 16
S 4 15
S 3 19
S 3 48
S 2 19
S 2 44
S 3 22
S 3 16
S 3 32
S 2 15
S 4 44
S 3 18
S 4 14
S 3 16
S 3 13
S 3 16
S 4 18
S 3 42
D 90000000 7.636667
D 90000000 7.786362
D 90000000 7.869684
D 90000000 7.905198
D 90000000 7.452457
D 90000000 7.793316
D 90000000 7.847274
D 90000000 8.049898
U 25000000 8.2
U 25000000 8.2
''';

    test('reads a latency near the ping, a small jitter and no stalls', () {
      final r = parseSpeedResult(raw);
      expect(r.latencyMs, closeTo(48.2, 0.2), reason: 'the tunnel ping was 44.9 ms');
      expect(r.jitterMs, lessThan(3));
      expect(r.stalledProbes, 0);
      expect(r.pingMs, closeTo(44.9, 0.1));
      expect(r.pingJitterMs, closeTo(1.36, 0.05));
    });
  });

  group('the command', () {
    test('pings the tunnel\'s inside gateway before the probes, and keeps Cloudflare\'s server times', () {
      final c = tunnelSpeedCommand(3, '172.66.0.218', stock: false);
      expect(c, contains('ping -c $kSpeedPingCount -W 2 -I wgc3 "\$GWA"'));
      expect(c, contains('nvram get wgc3_addr'));
      expect(c, contains('-D "\$LH"'));
      expect(c, contains('cfSpeedWorker'));
      expect(c.indexOf('ping -c'), lessThan(c.indexOf('cfSpeedWorker')), reason: 'the ping is first, while the tunnel is idle');
    });

    test('the internet connection\'s test has no tunnel to ping', () {
      final c = wanSpeedCommand('172.66.0.218');
      expect(c, isNot(contains('ping -c')));
      expect(c, contains('cfSpeedWorker'));
    });

    test('a ping reply shows the test has reached the latency stage', () {
      expect(parseSpeedProgress('@@SPEED wgc1\nH 200\nT 44.1\n').phase, SpeedPhase.latency);
    });
  });
}
