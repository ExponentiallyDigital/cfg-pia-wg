// The router's SSH host key, recorded at first connect and checked after (ID-308).
//
// These test the store and FORGET. The refusal itself - a changed key stopping the connection
// before any password is sent - happens inside dartssh2's key exchange, which needs a real SSH
// server; it was proved against the maintainer's router on 2026-09-30 (CHANGELOG ID-308). Nothing
// automated repeats it.
import 'dart:io';

import 'package:cfg_pia_wg/router_host_keys.dart';
import 'package:cfg_pia_wg/router_prefs.dart';
import 'package:cfg_pia_wg/router_slot_service.dart' show recordFirstHostKey;
import 'package:cfg_pia_wg/router_session.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

const fpA = 'SHA256:InventedFingerprintForTestsOnly00000000000A';
const fpB = 'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

void main() {
  late Directory dir;
  late RouterHostKeys keys;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('host_keys_');
    keys = RouterHostKeys(directory: () async => dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  // Hostile review (ID-346): a key that could not be stored was accepted in silence, and every
  // later connection went unchecked.
  group('after a login', () {
    test('the first key is recorded, with no warning, and APP LOG says so', () async {
      final warned = <String>[], noted = <String>[];
      await recordFirstHostKey(keys, '192.168.1.1:22',
          recorded: null, presented: fpA, onWarning: warned.add, onRecorded: noted.add);
      expect(await keys.recorded('192.168.1.1:22'), fpA);
      expect(warned, isEmpty);
      expect(noted.single, allOf(contains('Router SSH key recorded'), contains(fpA)),
          reason: 'with no prompt, this line is the only sign the key was taken on trust');
    });

    test('a key that could not be stored is warned about', () async {
      final broken = RouterHostKeys(directory: () async => throw const FileSystemException('read-only'));
      final warned = <String>[];
      await recordFirstHostKey(broken, '192.168.1.1:22', recorded: null, presented: fpA, onWarning: warned.add);
      expect(warned.single, contains('could not be recorded'));
    });

    test('a key already recorded is left alone, and nothing is said', () async {
      await keys.record('192.168.1.1:22', fpA);
      final warned = <String>[], noted = <String>[];
      await recordFirstHostKey(keys, '192.168.1.1:22',
          recorded: fpA, presented: fpA, onWarning: warned.add, onRecorded: noted.add);
      expect(await keys.recorded('192.168.1.1:22'), fpA);
      expect(warned, isEmpty);
      expect(noted, isEmpty, reason: 'only a first connect records, and only it is logged');
    });
  });

  test('nothing is recorded until a key is', () async {
    expect(await keys.recorded('192.168.1.1:22'), isNull);
  });

  test('a key is recorded per address and port, and read back', () async {
    expect(await keys.record('192.168.1.1:22', fpA), isTrue);
    expect(await keys.record('192.168.1.1:2222', fpB), isTrue);
    expect(await keys.recorded('192.168.1.1:22'), fpA);
    expect(await keys.recorded('192.168.1.1:2222'), fpB);
    expect(await keys.recorded('192.168.1.2:22'), isNull);
  });

  test('anything that is not an address:port and a SHA256 fingerprint is refused', () async {
    for (final (t, f) in [
      ('192.168.1.1', fpA),
      ('192.168.1.1:22', 'MD5:aa:bb'),
      ('192.168.1.1:22', 'SHA256:short'),
      (r'$(reboot):22', fpA),
    ]) {
      expect(await keys.record(t, f), isFalse, reason: '$t $f');
    }
    expect(File('${dir.path}/$kRouterHostKeysFile').existsSync(), isFalse);
  });

  // ID-1181: an unreadable record read as "none recorded", so the next key was trusted and sent the password.
  test('a record that can\'t be read refuses the connection, and FORGET still clears it', () async {
    final file = File('${dir.path}/$kRouterHostKeysFile');
    file.writeAsBytesSync([0xff, 0xfe, 0x00, 0xc3]);
    await expectLater(keys.recorded('192.168.1.1:22'), throwsA(isA<RouterHostKeyUnreadable>()));
    expect(await keys.record('192.168.1.2:22', fpA), isFalse, reason: 'the file is not written over');
    expect(await keys.forgetAll(), isTrue);
    expect(await keys.recorded('192.168.1.1:22'), isNull);
  });

  test('recording one router\'s key keeps another\'s line, readable or not', () async {
    final file = File('${dir.path}/$kRouterHostKeysFile');
    file.writeAsStringSync('192.168.1.9:22 not-a-fingerprint\n');
    expect(await keys.record('192.168.1.1:22', fpA), isTrue);
    expect(file.readAsStringSync(), contains('192.168.1.9:22 not-a-fingerprint'));
  });

  test('a hand-edited line that is not a fingerprint refuses that router, and no other', () async {
    File('${dir.path}/$kRouterHostKeysFile').writeAsStringSync('192.168.1.1:22 anything\n192.168.1.2:22 $fpA\n');
    await expectLater(keys.recorded('192.168.1.1:22'), throwsA(isA<RouterHostKeyUnreadable>()));
    expect(await keys.recorded('192.168.1.2:22'), fpA);
  });

  test('FORGET ROUTER IP forgets the key with the address', () async {
    await keys.record('192.168.1.1:22', fpA);
    final c = SessionController(routerPrefs: RouterPrefs(directory: () async => dir), hostKeys: keys);
    final said = await c.forgetRouterIp();
    expect(said, c.log.last.message.substring(c.log.last.message.indexOf('] ') + 2), reason: 'the screen and the log agree');
    expect(await keys.recorded('192.168.1.1:22'), isNull);
    expect(c.log.last.message, contains('Remembered router address and its SSH key deleted'));
    c.dispose();
  });

  // ID-338: forget() never throws, so "deleted" was logged whether or not it was.
  test('FORGET that could not delete the address says so', () async {
    final c = SessionController(routerPrefs: _StuckPrefs(), hostKeys: keys);
    await c.forgetRouterIp();
    expect(c.log.last.message, contains('could not be deleted'));
    c.dispose();
  });

  // ID-939: the key's deletion swallowed a failure, and the log said it was deleted.
  test("FORGET that could not delete the SSH key says so, and what to do", () async {
    await IOOverrides.runZoned(() async => expect(await keys.forgetAll(), isFalse), createFile: (_) => _UndeletableFile());
    final c = SessionController(routerPrefs: RouterPrefs(directory: () async => dir), hostKeys: _StuckKeys());
    await c.forgetRouterIp();
    expect(c.log.last.message, contains("router's SSH key could not be"));
    expect(c.log.last.message, contains('try again'));
    expect(c.log.last.isError, isTrue);
    c.dispose();

    final both = SessionController(routerPrefs: _StuckPrefs(), hostKeys: _StuckKeys());
    await both.forgetRouterIp();
    expect(both.log.last.message, contains('its SSH key could not be deleted'));
    both.dispose();
  });

  test('forgetAll is true when the key is gone, and when there was none', () async {
    expect(await keys.forgetAll(), isTrue);
    await keys.record('192.168.1.1:22', fpA);
    expect(await keys.forgetAll(), isTrue);
  });

  test('a changed key is explained on screen, not reported as an unreachable router', () {
    final e = RouterHostKeyChanged('192.168.1.1:22', fpA, fpB);
    final m = routerConnectMessage(e, '192.168.1.1')!;
    expect(m, contains('different SSH key'));
    expect(m, contains('No password was sent'));
    expect(m, contains('FORGET ROUTER IP'));
    expect(m, contains(fpA));
    expect(m, contains(fpB));
  });

  test('under flutter test with no directory, the store is inert and records nothing', () async {
    final inert = RouterHostKeys();
    expect(await inert.record('192.168.1.1:22', fpA), isFalse);
    expect(await inert.recorded('192.168.1.1:22'), isNull);
  });
}

/// A store whose delete does nothing, as a read-only or failing storage would leave it.
/// A file the phone won't delete.
class _UndeletableFile extends Fake implements File {
  @override
  Future<bool> exists() async => true;
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async => throw const FileSystemException('in use');
}

class _StuckKeys extends RouterHostKeys {
  @override
  Future<bool> forgetAll() async => false;
}

class _StuckPrefs extends RouterPrefs {
  _StuckPrefs() : super(directory: () async => Directory.systemTemp);
  @override
  Future<String> load() async => '192.168.1.1';
  @override
  Future<void> forget() async {}
}
