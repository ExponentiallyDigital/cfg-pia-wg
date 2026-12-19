// test/unit/gitignore_secrets_test.dart - git refuses to pick up a signing key, certificate or
// provisioning file left in the repository's folder (ID-942).
//
// Asked of git itself, with a made-up name of each type, because a pattern in .gitignore can be undone
// by a later one.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each type of key and certificate file is ignored, wherever it is put', () {
    const names = [
      'AuthKey_ABC123DEFG.p8',
      'ios/AuthKey_ABC123DEFG',
      'signing.p8',
      'ios/distribution.p12',
      'android/upload.pem',
      'ios/distribution.cer',
      'ios/profile.mobileprovision',
      '.env',
      'android/release.jks',
      'android/key.properties',
      'play-service-account.json',
    ];
    for (final name in names) {
      final r = Process.runSync('git', ['check-ignore', '-q', '--no-index', name]);
      expect(r.exitCode, 0, reason: '$name is not ignored');
    }
  });

  test('nothing the project tracks is ignored by those patterns', () {
    final r = Process.runSync('git', ['ls-files', '-ci', '--exclude-standard']);
    expect('${r.stdout}'.trim(), isEmpty);
  });
}
