// test/unit/helper_pins_test.dart - the weekly helper check reads and moves the pins of jq and mailsend-go in
// lib/binary_installer.dart, and the app reads back exactly what it wrote (ID-834).
import 'dart:io';

import 'package:cfg_pia_wg/binary_installer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/helper_pins.dart';

const String _sha = '1111111111111111111111111111111111111111111111111111111111111111';

void main() {
  final source = File(kInstallerPath).readAsStringSync();

  test('the pins it reads are the ones the app installs', () {
    expect(pinnedVersions(source), {'jq': kJqBinary.version, 'mailsend-go': kMailsendBinary.version});
  });

  test("a tag is read in the pin's own spelling, and a pin only ever moves forward", () {
    expect(versionFromTag('jq', 'jq-1.8.3'), '1.8.3');
    expect(versionFromTag('mailsend-go', 'v1.0.16'), 'v1.0.16');
    expect(isNewer('1.8.2', '1.8.3'), isTrue);
    expect(isNewer('v1.0.15', 'v1.0.16'), isTrue);
    expect(isNewer('v1.0.15', 'v1.0.15'), isFalse);
    expect(isNewer('v1.0.15', 'v1.0.9'), isFalse, reason: 'compared as numbers, not text');
    expect(isNewer('1.8.2', '1.8.10'), isTrue);
  });

  test('writing the current pins back changes nothing', () {
    final m = kMailsendBinary;
    final same = withPin(source, name: 'mailsend-go', version: m.version, assets: {
      for (final e in m.assets.entries) e.key: AssetPin(e.value.url, e.value.sha256, e.value.bytes, e.value.memberName),
    });
    expect(same, source);
    final j = kJqBinary;
    final sameJq = withPin(source, name: 'jq', version: j.version, assets: {
      for (final e in j.assets.entries) e.key: AssetPin(e.value.url, e.value.sha256, e.value.bytes),
    });
    expect(sameJq, source);
  });

  test('a new mailsend-go moves its version and both assets, and leaves jq alone', () {
    final moved = withPin(source, name: 'mailsend-go', version: 'v1.0.16', assets: {
      'aarch64': const AssetPin('https://example.test/a.tar.gz', _sha, 2500000, 'mailsend-go-v1.0.16-linux-arm64'),
      'armv7l': const AssetPin('https://example.test/b.tar.gz', _sha, 2600000, 'mailsend-go-v1.0.16-linux-arm'),
    });
    expect(pinnedVersions(moved), {'jq': kJqBinary.version, 'mailsend-go': 'v1.0.16'});
    expect(moved, contains("memberName: 'mailsend-go-v1.0.16-linux-arm64',"));
    expect(moved, contains('bytes: 2600000,'));
    expect(moved.split('\n').length, source.split('\n').length, reason: 'the same shape, line for line');
    expect(moved, contains(kJqBinary.assets['aarch64']!.sha256), reason: "jq's pin is untouched");
  });

  test('a bad asset is refused, not written', () {
    expect(() => AssetPin.parse('https://x,not-a-hash,12'), throwsArgumentError);
    expect(() => AssetPin.parse('https://x,$_sha'), throwsArgumentError);
    expect(AssetPin.parse('https://x,$_sha,12').memberName, isNull);
    expect(AssetPin.parse('https://x,$_sha,12,m').memberName, 'm');
    expect(() => withPin(source, name: 'jq', version: '9', assets: {'mips': const AssetPin('u', _sha, 1)}), throwsArgumentError);
    expect(() => withPin(source, name: 'curl', version: '9', assets: const {}), throwsArgumentError);
  });

  // ID-923: a version read from the internet goes into workflow steps and branch names, so only the shape of one is taken.
  test('what is not a version number is refused, and the refusal does not repeat it', () {
    expect(versionFromTag('jq', 'jq-1.8.3'), '1.8.3');
    expect(versionFromTag('mailsend-go', 'v1.0.16'), 'v1.0.16');
    for (final bad in ['1.2.3; echo x', r'$(id)', '1.2.3\nnewer=true', '`id`', '1.2.3"', '', '1', '../1.2']) {
      for (final name in ['jq', 'mailsend-go']) {
        expect(
          () => versionFromTag(name, '${kHelpers[name]!.tagPrefix}$bad'),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('not a version number'))),
          reason: bad,
        );
      }
    }
  });
}
