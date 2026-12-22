// ID-1028: a router's RSA host key under 2048 bits is refused, on both of the app's connections, and a key the app already
// recorded is still accepted by the same fingerprint. The host key a widget refresh trusts, with nobody there to ask, is
// decided by the same check.
import 'dart:io';
import 'dart:typed_data';

import 'package:cfg_pia_wg/router_host_keys.dart';
import 'package:cfg_pia_wg/router_session.dart';
import 'package:cfg_pia_wg/router_slot_service.dart' show kRouterSshAlgorithms;
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';

/// [fields] as an SSH wire format blob: each preceded by its length.
Uint8List blob(List<List<int>> fields) => Uint8List.fromList([
      for (final field in fields) ...[...(ByteData(4)..setUint32(0, field.length)).buffer.asUint8List(), ...field]
    ]);

/// An RSA host key whose modulus is [bits] long, with the leading zero SSH puts before a number whose top bit is set.
Uint8List rsa(int bits) {
  final bytes = (bits + 7) ~/ 8;
  final top = 1 << ((bits - 1) % 8);
  return blob(['ssh-rsa'.codeUnits, [1, 0, 1], [if (top == 0x80) 0, top, ...List.filled(bytes - 1, 0xff)]]);
}

void main() {
  final recorded = 'SHA256:${'A' * 43}';
  final other = 'SHA256:${'B' * 43}';
  final ed25519 = blob(['ssh-ed25519'.codeUnits, List.filled(32, 7)]);

  test('the size of an RSA key is read from its modulus, and another type has none', () {
    for (final bits in [1024, 2047, 2048, 3072, 4096]) {
      expect(rsaHostKeyBits(rsa(bits)), bits);
    }
    expect(rsaHostKeyBits(ed25519), isNull);
    expect(rsaHostKeyBits(blob(['ssh-rsa'.codeUnits])), 0, reason: 'an RSA key that cannot be read is not waved through');
    expect(rsaHostKeyBits(Uint8List.fromList([0, 0])), isNull);
  });

  test('an RSA key under 2048 bits is refused even when its fingerprint is the recorded one, and the message says why', () {
    for (final key in [rsa(1024), rsa(2047)]) {
      final check = HostKeyCheck('192.168.1.1:22', recorded);
      expect(check.verify(recorded.codeUnits, key), isFalse);
      final why = check.failure()! as RouterHostKeyTooSmall;
      expect(why.bits, rsaHostKeyBits(key));
      expect(routerConnectMessage(why, '192.168.1.1'), allOf(contains('${why.bits} bits'), contains('No password was sent')));
    }
    expect(HostKeyCheck('192.168.1.1:22', null).verify(recorded.codeUnits, rsa(1024)), isFalse, reason: 'nor recorded');
  });

  test('a long enough key is accepted when it is the recorded one, or none is recorded yet', () {
    for (final key in [rsa(2048), rsa(4096), ed25519]) {
      for (final known in [recorded, null]) {
        final check = HostKeyCheck('192.168.1.1:22', known);
        expect(check.verify(recorded.codeUnits, key), isTrue);
        expect(check.presented, recorded);
        expect(check.failure(), isNull);
      }
    }
  });

  test('a different key is refused, and a failed connection then says the key changed, naming both', () {
    final check = HostKeyCheck('192.168.1.1:22', recorded);
    expect(check.failure(), isNull, reason: 'before any key is presented there is nothing to report');
    expect(check.verify(other.codeUnits, ed25519), isFalse);
    final changed = check.failure()! as RouterHostKeyChanged;
    expect(changed.target, '192.168.1.1:22');
    expect(changed.recorded, recorded);
    expect(changed.presented, other);
  });

  test('both of the app\'s connections ask this check, and neither offers HMAC-SHA1', () {
    for (final name in ['lib/router_slot_service.dart', 'lib/widget_refresh.dart']) {
      final source = File(name).readAsStringSync();
      expect(source, contains('onVerifyHostKeyBlob: (type, fingerprint, hostKey) => check.verify(fingerprint, hostKey)'),
          reason: name);
      expect(source, contains('HostKeyCheck(id, recorded)'), reason: name);
    }
    expect(kRouterSshAlgorithms.mac, [
      for (final mac in const SSHAlgorithms().mac)
        if (mac != SSHMacType.hmacSha1) mac
    ]);
  });
}
