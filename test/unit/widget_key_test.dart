// test/unit/widget_key_test.dart - the widget's restricted key, no device, no router (ID-376).
import 'dart:convert';

import 'package:cfg_pia_wg/widget_key.dart';
import 'package:dartssh2/dartssh2.dart' show SSHKeyPair;
import 'package:cfg_pia_wg/widget_status_service.dart' show kWidgetStatusCommand;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/ed25519.dart';

void main() {
  group('generateWidgetKeyPair', () {
    test('a 32-byte seed and a 32-byte public key', () {
      final pair = generateWidgetKeyPair();
      expect(pair.seed.length, 32);
      expect(pair.publicKeyBytes.length, 32);
    });

    test('the public key really is derived from the seed, not generated separately', () {
      final pair = generateWidgetKeyPair();
      final rebuilt = SigningKey(seed: pair.seed);
      expect(rebuilt.verifyKey.asTypedList, pair.publicKeyBytes);
    });

    // ID-1299: the others check the package against itself, and would pass if both halves changed together. This answer is
    // printed in RFC 8032, section 7.1, TEST 1. It also shows that a key saved by an older build keeps its public half.
    test('a published key gives its published public half', () {
      Uint8List bytes(String hex) => Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
      final pair = widgetKeyPairFromSeed(bytes('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60'));
      expect(pair.publicKeyBytes, bytes('d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a'));
    });

    test('two calls give two different keys', () {
      final a = generateWidgetKeyPair();
      final b = generateWidgetKeyPair();
      expect(a.seed, isNot(b.seed));
    });
  });

  group('openSshPublicKeyLine', () {
    // A fixed seed, so the encoded line is checked against a value computed by hand, not just
    // round-tripped through the same code that built it.
    final Uint8List fixedSeed = Uint8List.fromList(List.generate(32, (i) => i));
    final Uint8List fixedPublicKey = SigningKey(seed: fixedSeed).verifyKey.asTypedList;

    test('decodes back to exactly "ssh-ed25519" and the 32 public key bytes', () {
      final line = openSshPublicKeyLine(fixedPublicKey, restriction: '', comment: '');
      final b64 = line.trim().split(' ').firstWhere((p) => p != 'ssh-ed25519' && p.isNotEmpty);
      final wire = base64.decode(b64);

      // RFC 4253 5: a 4-byte big-endian length, then that many bytes - twice.
      final typeLen = ByteData.sublistView(wire, 0, 4).getUint32(0);
      final type = utf8.decode(wire.sublist(4, 4 + typeLen));
      final rest = wire.sublist(4 + typeLen);
      final keyLen = ByteData.sublistView(Uint8List.fromList(rest), 0, 4).getUint32(0);
      final key = rest.sublist(4, 4 + keyLen);

      expect(type, 'ssh-ed25519');
      expect(key, fixedPublicKey);
    });

    test('with no restriction and no comment, it is exactly "ssh-ed25519 <base64>"', () {
      final line = openSshPublicKeyLine(fixedPublicKey, restriction: '', comment: '');
      expect(line.split(' '), hasLength(2));
      expect(line.startsWith('ssh-ed25519 '), isTrue);
    });

    test('the restriction comes first, the comment last, exactly as authorized_keys expects', () {
      final line = openSshPublicKeyLine(fixedPublicKey, restriction: 'command="echo hi"', comment: 'cfg-pia-wg widget');
      expect(line, startsWith('command="echo hi" ssh-ed25519 '));
      expect(line, endsWith(' cfg-pia-wg widget'));
    });

    test('a key that is not 32 bytes is refused, not silently truncated or padded', () {
      expect(
        () => openSshPublicKeyLine(Uint8List(31), restriction: '', comment: ''),
        throwsArgumentError,
      );
      expect(
        () => openSshPublicKeyLine(Uint8List(33), restriction: '', comment: ''),
        throwsArgumentError,
      );
    });
  });

  group('openSshPrivateKeyPem', () {
    test('dartssh2 - the only reason this format exists - parses it back', () {
      final pair = generateWidgetKeyPair();
      final pem = openSshPrivateKeyPem(pair.seed, pair.publicKeyBytes, comment: kWidgetKeyComment);

      final parsed = SSHKeyPair.fromPem(pem);
      expect(parsed, hasLength(1));
      expect(parsed.single.type, 'ssh-ed25519');
    });

    test('the key it parses back is the same key, not just a valid one', () {
      final pair = generateWidgetKeyPair();
      final pem = openSshPrivateKeyPem(pair.seed, pair.publicKeyBytes);

      // The parsed pair's own public blob must equal the one we encode into authorized_keys, or
      // the router would be trusting a different key than the phone signs with.
      final encoded = SSHKeyPair.fromPem(pem).single.toPublicKey().encode();
      final expected = base64.decode(openSshPublicKeyLine(pair.publicKeyBytes, restriction: '', comment: '').split(' ')[1]);
      expect(encoded, expected);
    });

    test('it is a PEM: armoured, wrapped, and newline-terminated', () {
      final pair = generateWidgetKeyPair();
      final pem = openSshPrivateKeyPem(pair.seed, pair.publicKeyBytes);

      expect(pem, startsWith('-----BEGIN OPENSSH PRIVATE KEY-----\n'));
      expect(pem, endsWith('-----END OPENSSH PRIVATE KEY-----\n'));
      for (final line in pem.trim().split('\n').skip(1).take(1)) {
        expect(line.length, lessThanOrEqualTo(70));
      }
    });

    test('a seed or public key of the wrong length is refused', () {
      final pair = generateWidgetKeyPair();
      expect(() => openSshPrivateKeyPem(Uint8List(31), pair.publicKeyBytes), throwsArgumentError);
      expect(() => openSshPrivateKeyPem(pair.seed, Uint8List(31)), throwsArgumentError);
    });
  });

  group('widgetKeyRestriction', () {
    test('no special characters: the command passes straight through', () {
      expect(
        widgetKeyRestriction('echo hi'),
        'command="echo hi",no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty',
      );
    });

    test('a double quote in the command is escaped, not left to break the field', () {
      expect(widgetKeyRestriction('echo "hi"'), contains(r'command="echo \"hi\""'));
    });

    test('a backslash is escaped before the quotes around it are, not after', () {
      // Escaping quotes first would turn \" into \\" wrongly; backslashes must go first.
      expect(widgetKeyRestriction(r'echo \"'), contains(r'echo \\\"'));
    });

    test('the real status command round-trips through the escaping with nothing left unescaped', () {
      final line = widgetKeyRestriction(kWidgetStatusCommand);
      // Between the opening command=" and its matching closing ", every quote must be \-escaped -
      // so there is no UNESCAPED quote before the restriction's own closing one.
      final body = line.substring('command="'.length, line.indexOf('",no-port-forwarding'));
      expect(RegExp(r'(?<!\\)"').hasMatch(body), isFalse);
    });
  });

  group('replaceWidgetKeyLine and removeWidgetKeyLine', () {
    const ours = 'command="echo hi",no-pty ssh-ed25519 AAAAOURS cfg-pia-wg-widget';
    const tablet = 'command="echo hi",no-pty ssh-ed25519 AAAATABLET cfg-pia-wg-widget';
    const theirs = 'ssh-ed25519 AAAAOTHER andrew@laptop';

    test('an empty sshd_authkeys gets just the one line', () {
      expect(replaceWidgetKeyLine('', ours), ours);
    });

    test("the user's own key, if any, is carried through untouched", () {
      expect(replaceWidgetKeyLine(theirs, ours), '$theirs\n$ours');
    });

    test('installing the same key twice leaves one copy, not two', () {
      final twice = replaceWidgetKeyLine(replaceWidgetKeyLine(theirs, ours), ours);
      expect(twice, '$theirs\n$ours');
    });

    // ID-398: one widget key per phone or tablet. Until build 498 a second device's GENERATE took
    // the first device's line out, because both end in the same comment.
    test("another device's widget key stays when this one installs", () {
      expect(replaceWidgetKeyLine('$theirs\n$tablet', ours), '$theirs\n$tablet\n$ours');
    });

    test("removeWidgetKeyLine takes only this device's line out, leaving the rest", () {
      expect(removeWidgetKeyLine('$theirs\n$tablet\n$ours', 'AAAAOURS'), '$theirs\n$tablet');
    });

    test('removing when there is nothing of ours is a harmless no-op', () {
      expect(removeWidgetKeyLine('$theirs\n$tablet', 'AAAAOURS'), '$theirs\n$tablet');
    });

    test('sshKeyBlob reads the key with or without options before it, and widgetKeyBlob matches the line', () {
      expect(sshKeyBlob(ours), 'AAAAOURS');
      expect(sshKeyBlob(theirs), 'AAAAOTHER');
      expect(sshKeyBlob('ssh-rsa AAAAB3Nza andrew'), isNull, reason: 'only ed25519 lines are ours to read');
      final pair = generateWidgetKeyPair();
      final line = openSshPublicKeyLine(pair.publicKeyBytes, restriction: 'command="x",no-pty', comment: kWidgetKeyComment);
      expect(sshKeyBlob(line), widgetKeyBlob(pair.publicKeyBytes));
    });

    // ID-940: a key's comment names the kind of device and the day, so the list can be read after a phone is lost.
    group('keys that name their kind of device', () {
      const phone = 'command="echo hi",no-pty ssh-ed25519 AAAAPHONE cfg-pia-wg-widget android 2026-12-19';

      test('the comment says which, and never more', () {
        final day = DateTime(2026, 12, 19, 23, 59);
        expect(widgetKeyComment(ios: false, now: day), 'cfg-pia-wg-widget android 2026-12-19');
        expect(widgetKeyComment(ios: true, now: day), 'cfg-pia-wg-widget ios 2026-12-19');
      });

      // ID-991: the device's own name instead, in characters that are safe in a key list and on the router's page.
      test("the comment names the device when its name can be read", () {
        expect(widgetKeyComment(deviceName: 'Kitchen tablet', ios: false), 'cfg-pia-wg-widget Kitchen tablet');
        // What iOS gives without Apple's grant tells two iPhones apart only by the day.
        for (final generic in ['iPhone', 'iPad', 'iPod touch']) {
          expect(widgetKeyComment(deviceName: generic, ios: true, now: DateTime(2026, 12, 19)),
              'cfg-pia-wg-widget $generic 2026-12-19');
        }
        expect(widgetKeyComment(deviceName: ' Sam’s "phone" <2>\n;rm', ios: true), 'cfg-pia-wg-widget Sams phone 2 rm');
        expect(widgetKeyComment(deviceName: 'x' * 80, ios: true), 'cfg-pia-wg-widget ${'x' * 30}');
        expect(widgetKeyComment(deviceName: '手机', ios: false, now: DateTime(2026, 12, 19)),
            'cfg-pia-wg-widget android 2026-12-19', reason: 'nothing left of it');
        expect(widgetKeyLineCount('ssh-ed25519 AAAA ${widgetKeyComment(deviceName: 'Kitchen tablet')}'), 1);
      });

      test('old and new are both counted, and REMOVE takes both', () {
        expect(widgetKeyLineCount('$theirs\n$tablet\n$phone'), 2);
        expect(removeAllWidgetKeyLines('$theirs\n$tablet\n$phone'), theirs);
      });

      test("installing and removing one leaves the other's line as it is", () {
        expect(replaceWidgetKeyLine('$tablet\n$phone', ours), '$tablet\n$phone\n$ours');
        expect(removeWidgetKeyLine('$tablet\n$phone', 'AAAAPHONE'), tablet);
      });

      test("the user's own keys are not the widget's, whatever words they hold", () {
        for (final l in [
          'ssh-ed25519 AAAAX cfg-pia-wg-widgets',
          'ssh-ed25519 AAAAX not cfg-pia-wg-widget',
          'command="cat cfg-pia-wg-widget x" ssh-ed25519 AAAAX laptop',
        ]) {
          expect(widgetKeyLineCount(l), 0, reason: l);
        }
      });
    });

    test('blank lines in the existing value are dropped, not carried through as empty entries', () {
      expect(replaceWidgetKeyLine('\n$theirs\n\n', ours), '$theirs\n$ours');
    });
  });

  group('WidgetKeyStore', () {
    late Map<String, String> backing;

    setUp(() {
      backing = {};
      FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(backing);
    });

    test('nothing stored yet reads as null and "does not exist"', () async {
      final store = WidgetKeyStore();
      expect(await store.read(), isNull);
      expect(await store.exists(), isFalse);
    });

    test('a saved seed reads back exactly, and exists() agrees', () async {
      final store = WidgetKeyStore();
      final seed = Uint8List.fromList(List.generate(32, (i) => 31 - i));
      await store.save(seed);

      expect(await store.exists(), isTrue);
      expect(await store.read(), seed);
    });

    test('remove() clears it, and read() goes back to null', () async {
      final store = WidgetKeyStore();
      await store.save(Uint8List(32));
      await store.remove();

      expect(await store.exists(), isFalse);
      expect(await store.read(), isNull);
    });

    test('saving a second time replaces the first, not appends', () async {
      final store = WidgetKeyStore();
      await store.save(Uint8List.fromList(List.filled(32, 1)));
      await store.save(Uint8List.fromList(List.filled(32, 2)));

      expect(await store.read(), Uint8List.fromList(List.filled(32, 2)));
      expect(backing.length, 1);
    });

    test('nothing but the widget key seed, its login and its name is ever written to secure storage', () async {
      final store = WidgetKeyStore();
      await store.save(Uint8List(32));
      await store.saveLogin('admin');
      await store.saveLabel('Kitchen tablet');

      // Named one by one on purpose: a fourth key appearing here is a new thing kept on the user's
      // phone, which is a decision, not a detail - see WidgetKeyStore's header.
      expect(backing.keys.toSet(), {WidgetKeyStore.kStorageKey, WidgetKeyStore.kLoginKey, WidgetKeyStore.kLabelKey});
      expect(await store.readLabel(), 'Kitchen tablet');

      await store.remove();
      expect(backing, isEmpty, reason: 'the name goes with the key');
    });

    test('the login reads back, and remove() takes it with the key rather than orphaning it', () async {
      final store = WidgetKeyStore();
      await store.save(Uint8List(32));
      await store.saveLogin('root-admin');
      expect(await store.readLogin(), 'root-admin');

      await store.remove();
      expect(await store.readLogin(), isNull);
      expect(await store.read(), isNull);
      expect(backing, isEmpty);
    });
  });

  // ID-527: on iOS the key and its login are kept on this device only, so no backup carries them and no
  // restore puts them on another iPhone. The keychain refuses to add an item whose name is already there
  // under another setting, which this fake does too, as a key kept before ID-527 is.
  group('WidgetKeyStore on iOS, never backed up', () {
    late _KeychainFake keychain;

    setUp(() {
      keychain = _KeychainFake();
      FlutterSecureStoragePlatform.instance = keychain;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('the key and its login are both saved this device only, and not synchronised', () async {
      final store = WidgetKeyStore();
      await store.save(Uint8List(32));
      await store.saveLogin('admin');
      expect(keychain.accessibility, {
        WidgetKeyStore.kStorageKey: _thisDeviceOnly,
        WidgetKeyStore.kLoginKey: _thisDeviceOnly,
      });
      expect(keychain.synchronizable.values, everyElement('false'));
    });

    test('GENERATE over a key kept before ID-527 replaces it, rather than being refused as a duplicate', () async {
      keychain.keep(WidgetKeyStore.kStorageKey, 'b2xk', 'unlocked');
      await WidgetKeyStore().save(Uint8List(32));
      expect(keychain.accessibility[WidgetKeyStore.kStorageKey], _thisDeviceOnly);
      expect(keychain.values[WidgetKeyStore.kStorageKey], base64.encode(Uint8List(32)));
    });

    test('keepOnThisDevice moves a key and login kept before ID-527, values unchanged', () async {
      keychain.keep(WidgetKeyStore.kStorageKey, 'c2VlZA==', 'unlocked');
      keychain.keep(WidgetKeyStore.kLoginKey, 'admin', 'unlocked');
      await WidgetKeyStore().keepOnThisDevice();
      expect(keychain.values, {WidgetKeyStore.kStorageKey: 'c2VlZA==', WidgetKeyStore.kLoginKey: 'admin'});
      expect(keychain.accessibility.values, everyElement(_thisDeviceOnly));
    });

    test('keepOnThisDevice writes nothing when there is no key', () async {
      await WidgetKeyStore().keepOnThisDevice();
      expect(keychain.values, isEmpty);
    });
  });
}

const _thisDeviceOnly = 'unlocked_this_device';

/// A keychain as iOS keeps one: one item per name whatever its setting, and an add over an existing
/// name refused. Records the setting each item was written with.
class _KeychainFake extends FlutterSecureStoragePlatform {
  final Map<String, String> values = {};
  final Map<String, String> accessibility = {};
  final Map<String, String> synchronizable = {};

  void keep(String key, String value, String level) {
    values[key] = value;
    accessibility[key] = level;
  }

  @override
  Future<void> write({required String key, required String value, required Map<String, String> options}) async {
    final level = options['accessibility'] ?? 'unlocked';
    if (values.containsKey(key) && accessibility[key] != level) throw StateError('errSecDuplicateItem');
    keep(key, value, level);
    synchronizable[key] = options['synchronizable'] ?? 'false';
  }

  @override
  Future<String?> read({required String key, required Map<String, String> options}) async => values[key];

  @override
  Future<bool> containsKey({required String key, required Map<String, String> options}) async => values.containsKey(key);

  @override
  Future<void> delete({required String key, required Map<String, String> options}) async {
    values.remove(key);
    accessibility.remove(key);
    synchronizable.remove(key);
  }

  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) async => Map.of(values);

  @override
  Future<void> deleteAll({required Map<String, String> options}) async => values.clear();
}
