// ID-1019: the app's SSH connections offer no key exchange in which the router chooses the Diffie-Hellman group,
// because dartssh2 accepts a group as small as 1024 bits.
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/router_slot_service.dart';

void main() {
  test('no group exchange is offered, and curve25519 is still preferred over the other methods', () {
    final offered = kRouterSshAlgorithms.kex;
    expect(offered, isNot(contains(SSHKexType.dhGexSha256)));
    expect(offered, isNot(contains(SSHKexType.dhGexSha1)));
    expect(offered, isNot(contains(SSHKexType.dh1Sha1)));
    expect(offered, contains(SSHKexType.x25519));
    // Otherwise dartssh2's own order, so that a change there is noticed here.
    expect(offered, [
      for (final kex in const SSHAlgorithms().kex)
        if (kex != SSHKexType.dhGexSha256) kex
    ]);
  });

  test('every SSH client in lib/ is given that list', () {
    var clients = 0;
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final source = file.readAsStringSync();
      final made = RegExp(r'\bSSHClient\(\s*\n?\s*socket').allMatches(source).length;
      expect('algorithms: kRouterSshAlgorithms'.allMatches(source).length, made, reason: file.path);
      clients += made;
    }
    expect(clients, 2);
  });
}
