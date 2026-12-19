// The watchdog script, run for real against a fake stock router (test/watchdog_harness.dart): a rebuild, part two.
//
// Each group reproduces something found on hardware, so the fault it guards against can never come
// back unnoticed. Skipped where no POSIX shell is on the PATH.

// Two minutes a test, not the default 30 s: these run real router scripts under a POSIX shell, and on
// Windows, with the split files running side by side, one took up to 20 s and some passed 30 (2026-10-01).
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:cfg_pia_wg/pia_ca.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_harness.dart';

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;
  late WatchdogHarness h;

  setUp(() {
    if (shell != null) h = WatchdogHarness.create(shell: shell)!;
  });
  tearDown(() {
    if (shell != null) h.dispose();
  });

  group('the watchdog on a stock router', () {
    group('a rebuild', () {

    WatchdogConfig withDoh() => WatchdogConfig(
          slotIndex: 1,
          cronIntervalMinutes: 5,
          primaryIp: '8.8.8.8',
          secondaryIp: '1.1.1.1',
          piaUsername: 'p123456789',
          piaPassword: 'secret',
          dohUrl: 'https://freedns.controld.com/p1',
          dohIp: '76.76.2.1',
        );

    // ID-927: the script carries PIA's CA, so a router with none writes it and asks nobody for it.
    test('writes the certificate it carries when the router has none, and downloads nothing', () async {
      h.tunnelUp(handshakeAgo: null);
      h.noCachedCert();
      await h.run(config: withDoh());
      expect(h.log, contains(startsWith("PIA's CA certificate written to ")));
      expect(File('${h.root.path}/jffs/cfg-pia-wg/pia_ca.rsa.4096.crt').readAsStringSync(), kPiaCaPem);
      expect(h.curls.where((u) => u.contains('githubusercontent')), isEmpty);
      expect(h.log.last, startsWith('Reconfig SUCCESS'));
    });

    // ID-331: a DELETE made while a rebuild was under way was undone by it - the run wrote enable=1
    // and restarted the tunnel the user had just removed.
    test('a watchdog deleted mid-rebuild stops the rebuild before it writes anything', () async {
      h.tunnelUp(handshakeAgo: null);
      h.deletedDuringRebuild();
      await h.run();
      expect(h.log, contains("wgc1's watchdog was deleted while this run was rebuilding; stopping before writing anything"));
      expect(h.nvramWrites.where((w) => w.startsWith('set wgc1_')), isEmpty);
      expect(h.services, isEmpty, reason: 'nothing restarted');
    });

    // ID-927: whatever is in the CA's place, only PIA's is used. curl trusts every certificate in the file, so one added
    // after PIA's counts as another file too, which a fingerprint of the first would have passed.
    const someoneElse = '-----BEGIN CERTIFICATE-----\nSOMEONE-ELSE\n-----END CERTIFICATE-----\n';
    for (final (what, text) in [('another certificate', someoneElse), ('PIA\'s with another added', '$kPiaCaPem$someoneElse')]) {
      test('$what in the CA\'s place is replaced, and both logs say so', () async {
        h.tunnelUp(handshakeAgo: null);
        File('${h.root.path}/jffs/cfg-pia-wg/pia_ca.rsa.4096.crt').writeAsStringSync(text);
        await h.run();
        expect(h.log, contains("PIA's CA certificate on the router was not the one the app carries, and has been replaced"));
        expect(File('${h.root.path}/jffs/cfg-pia-wg/pia_ca.rsa.4096.crt').readAsStringSync(), kPiaCaPem);
        expect(h.log.last, startsWith('Reconfig SUCCESS'));
      });
    }

    test('PIA\'s own is left as it is, and nothing is said', () async {
      h.tunnelUp(handshakeAgo: null);
      await h.run();
      expect(h.log.where((l) => l.contains('CA certificate')), isEmpty);
    });

    // ID-926: ASUS's curl writes its command line to flash and ps shows it, so the token goes in on stdin, as the login does.
    test('the token and the new key never reach a command line', () async {
      h.tunnelUp(handshakeAgo: null);
      await h.run();
      final argv = File('${h.root.path}/state/curl_argv').readAsStringSync();
      expect(argv, contains('addKey'));
      expect(argv, isNot(contains('tok123')));
      expect(argv, isNot(contains('pubkey')));
      expect(File('${h.root.path}/state/addkey_cfg').readAsStringSync(), contains('data-urlencode = "pubkey='));
    });

    // The CA pin, as measured on ASUS's curl 2026-09-30: --cacert is honoured, so a file that isn't PIA's CA stops the
    // rebuild at addKey rather than trusting whoever answered (ID-341). The comparison is taken out to see it.
    test('with the comparison taken out, addKey refuses a server when the CA is not PIA\'s', () async {
      h.tunnelUp(handshakeAgo: null);
      File('${h.root.path}/jffs/cfg-pia-wg/pia_ca.rsa.4096.crt').writeAsStringSync(someoneElse);
      await h.run(edit: (s) => s.replaceFirst('ca_ready() {\n  ca_is_pias && return 0', 'ca_ready() {\n  return 0'));
      // curl's own line in the router log; the email's in words (ID-844).
      expect(h.log, contains(startsWith('addKey: curl exit 60')));
      expect(h.log, contains(allOf(startsWith("ERROR: Couldn't register this tunnel's new key with the PIA server"),
          contains("(the secure connection failed: the server's certificate wasn't trusted)"))));
      expect(h.log.where((l) => l.startsWith('Reconfig SUCCESS')), isEmpty);
    });

    // What MRL-8 found on 2026-09-30 (ID-307): the router's own resolver is down, and because ASUS's
    // curl ignores --doh-url, "encrypted DNS" was never a way round it. The script's own lookup is.
    test('with the router resolver down, the rebuild still finds PIA through its own DoH lookups (ID-307)', () async {
      h.tunnelUp(handshakeAgo: null);
      h.noCachedCert();
      h.systemDnsDown();
      await h.run(config: withDoh());
      expect(h.resolvedBySystem, isEmpty, reason: 'nothing asked of the ordinary resolver');
      expect(h.log.last, startsWith('Reconfig SUCCESS'));
    });

    test('a DoH pair stored the wrong way round is named in the log, not passed off as none (ID-221)', () async {
      h.tunnelUp(handshakeAgo: null);
      await h.run(
          config: WatchdogConfig(
        slotIndex: 1,
        cronIntervalMinutes: 5,
        primaryIp: '8.8.8.8',
        secondaryIp: '1.1.1.1',
        piaUsername: 'p123456789',
        piaPassword: 'secret',
        dohUrl: '76.76.2.1',
        dohIp: 'https://freedns.controld.com/p1',
      ));
      expect(h.log, contains(startsWith('Name lookups are NOT encrypted: encrypted DNS is set')));
    });

    test('clears the DNS strike count', () async {
        h.tunnelUp(handshakeAgo: null);
        File('${h.root.path}/tmp/watchdog_dnsfail_wgc1').writeAsStringSync('1');
        await h.run();
        expect(h.dnsFailFile, isEmpty);
      });
    });
  }, skip: skip);
}
