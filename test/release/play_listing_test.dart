// test/release/play_listing_test.dart - the Play Store listing check in play_listing.yml (ID-045).
//
// The full description stops at 4,000 characters or more, deliberately one under Google Play's limit;
// the short description accepts Play's 80 in full, because every character counts in that field.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/play_listing.dart';

String _chars(int n) => 'a' * n;

void main() {
  group('the full description', () {
    test('passes at 3,999 characters', () {
      expect(checkListing(name: 'n', full: _chars(3999), short: 'ok'), isEmpty);
    });

    test('stops at 4,000, saying why, how long it is and how far over', () {
      final errors = checkListing(name: 'n', full: _chars(4000), short: 'ok');
      expect(errors, hasLength(1));
      expect(errors.single, contains(kFullDescriptionPath));
      expect(errors.single, contains('is 4,000 characters'));
      expect(errors.single, contains('stops at 4,000 or more'));
      expect(errors.single, contains('this is 1 over'));
      expect(errors.single, contains('Nothing was sent to Google Play'));
    });

    test('reports the real distance over', () {
      expect(checkListing(name: 'n', full: _chars(4012), short: 'ok').single, contains('this is 13 over'));
    });

    test('an empty file is refused', () {
      expect(checkListing(name: 'n', full: '', short: 'ok').single, contains('$kFullDescriptionPath is empty'));
    });
  });

  group('the short description', () {
    test('passes at exactly 80 characters', () {
      expect(checkListing(name: 'n', full: 'ok', short: _chars(80)), isEmpty);
    });

    test('stops at 81, saying why, how long it is and how far over', () {
      final errors = checkListing(name: 'n', full: 'ok', short: _chars(81));
      expect(errors.single, contains(kShortDescriptionPath));
      expect(errors.single, contains('is 81 characters'));
      expect(errors.single, contains('at most 80'));
      expect(errors.single, contains('this is 1 over'));
    });

    test('both failing report both', () {
      expect(checkListing(name: 'n', full: _chars(5000), short: _chars(100)), hasLength(2));
    });
  });

  group('what is counted is what is sent', () {
    test('counts characters, not UTF-16 units', () {
      expect(characterCount('🙂🙂'), 2);
      expect(checkListing(name: 'n', full: 'ok', short: '🙂' * 80), isEmpty);
    });

    test('an editor\'s line endings and final newline are neither counted nor sent', () {
      expect(listingText('line one\r\nline two\r\n'), 'line one\nline two');
      expect(characterCount(listingText('${_chars(80)}\n')), 80);
    });

    test('the request body carries the language and both descriptions exactly', () {
      final body = jsonDecode(listingRequestBody(name: 'n', full: 'Full text.\nSecond line.', short: 'Short.')) as Map;
      expect(body, {'language': 'en-AU', 'fullDescription': 'Full text.\nSecond line.', 'shortDescription': 'Short.'});
    });
  });

  // The files as they stand, ready to upload, in every language (ID-1048).
  test('the real listing files pass', () {
    expect(readListings(), {'ar': 'play-store/ar', 'en-AU': 'play-store', 'de-DE': 'play-store/de', 'es-419': 'play-store/es', 'es-ES': 'play-store/es', 'fr-FR': 'play-store/fr', 'fr-CA': 'play-store/fr', 'it-IT': 'play-store/it', 'ja-JP': 'play-store/ja', 'nl-NL': 'play-store/nl', 'pt-BR': 'play-store/pt', 'ru-RU': 'play-store/ru', 'zh-CN': 'play-store/zh', 'zh-TW': 'play-store/zh_Hant', 'zh-HK': 'play-store/zh_Hant'});
    for (final folder in readListings().values.toSet()) {
      final full = listingText(File('$folder/description.md').readAsStringSync());
      final short = listingText(File('$folder/description_short.md').readAsStringSync());
      expect(checkListing(name: listingName(folder), full: full, short: short, folder: folder), isEmpty);
    }
  });

  test('another language is sent with the app\'s name, which Play needs to add it', () {
    final body = jsonDecode(listingRequestBody(full: 'f', short: 's', name: 'its own name', language: 'es-ES')) as Map;
    expect(body, {'language': 'es-ES', 'title': 'its own name', 'fullDescription': 'f', 'shortDescription': 's'});
  });

  // ID-1244, ID-1245: the names Andrew approved on 2026-12-27, which both stores take from app-store/<folder>/listing.md.
  test('each language has its approved name', () {
    expect({for (final folder in readListings().values.toSet()) folder: listingName(folder)}, {
      'play-store': 'cfg-pia-wg: router VPN manager',
      'play-store/ar': 'إدارة VPN للراوتر: cfg-pia-wg',
      'play-store/de': 'cfg-pia-wg: Router-VPN-Manager',
      'play-store/es': 'cfg-pia-wg: gestor VPN router',
      'play-store/fr': 'cfg-pia-wg: gérer routeur VPN',
      'play-store/nl': 'cfg-pia-wg: router-VPN-manager',
      'play-store/it': 'cfg-pia-wg: gestire VPN router',
      'play-store/ja': 'cfg-pia-wg: ルーターVPN管理',
      'play-store/pt': 'cfg-pia-wg: gerir VPN roteador',
      'play-store/ru': 'cfg-pia-wg: управление VPN',
      'play-store/zh': 'cfg-pia-wg: 路由器 VPN 管理器',
      'play-store/zh_Hant': 'cfg-pia-wg: 路由器 VPN 管理器',
    });
  });

  test('a name that is missing or over 30 characters is refused', () {
    expect(listingName('play-store/none'), isEmpty);
    expect(checkListing(name: '', full: 'ok', short: 'ok').single, contains('is 0 characters'));
    expect(checkListing(name: _chars(30), full: 'ok', short: 'ok'), isEmpty);
    expect(checkListing(name: _chars(31), full: 'ok', short: 'ok').single, contains('is 31 characters'));
  });
}
