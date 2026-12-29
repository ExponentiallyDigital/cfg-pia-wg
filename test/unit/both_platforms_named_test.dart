// The privacy policy, SECURITY.md and README's Privacy section say what happens on an iPhone wherever they say what happens on Android (ID-1271).
//
// iOS was added after both were written, and on 2026-12-28 Andrew found the policy still describing Android's Keystore
// and sandbox alone. A paragraph that names Android's side and not Apple's fails here, unless it is on the list below
// with the reason it is about Android only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _android = RegExp(r'Android|Keystore|Google (Play|Drive|account)|SecureRandom', caseSensitive: false);
final RegExp _apple = RegExp(r'iPhone|iPad|iOS|Apple|App Store|Keychain');

/// How a paragraph that is rightly about Android alone begins, and why it is.
const Map<String, String> _androidOnly = {
  'The app also keeps the language it last showed and,': 'uninstalling, which it names first, is on both',
  '- **CodeQL** over': 'what one scanner reads; the next item names the one that reads the iOS source',
  '- **The RevenueCat public key is injected at build time**': 'one key a store, handled alike; it names Android\'s keystore only as a comparison',
  '- **Strict lockfile enforcements:**': 'how the build fetches its packages, on either platform',
  'The Android app bundle has a build attestation:': 'the section ends by saying the iOS app has none',
  '- **Overlays (Android):**': 'iOS lets no app draw over another',
  '- **Native screen capture protection (Android):**': 'the item before it gives the iPhone side',
};

/// The paragraphs and list items of a page, as plain text.
List<String> htmlParagraphs(String html) => [
      for (final m in RegExp(r'<(p|li)\b[^>]*>(.*?)</\1>', dotAll: true).allMatches(html))
        m.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll(RegExp(r'\s+'), ' ').trim(),
    ];

/// Those of [paragraphs] that name Android's side and not Apple's.
List<String> oneSided(Iterable<String> paragraphs) => [
      for (final p in paragraphs)
        if (_android.hasMatch(p) && !_apple.hasMatch(p) && !_androidOnly.keys.any(p.startsWith)) p,
    ];

void main() {
  test('a paragraph with one side only is found, and one with both, or neither, is not', () {
    final page = htmlParagraphs('<p>Kept in Android\'s\n <b>Keystore</b>.</p><p>Android or iPhone.</p><ul><li>Neither.</li></ul>');
    expect(page, hasLength(3));
    expect(oneSided(page), ["Kept in Android's Keystore."]);
  });

  test('the privacy policy names both', () {
    final page = htmlParagraphs(File('play-store/privacy.html').readAsStringSync());
    expect(page.where(_android.hasMatch), isNotEmpty, reason: 'the page was read');
    expect(oneSided(page), isEmpty, reason: 'say what happens on iPhone and iPad, or that it is Android only');
  });

  // ID-1273: the policy was put right in build 635, and README's own Privacy section was not.
  test("README's Privacy section names the Keychain beside the Keystore, in every language", () {
    final readmes = [for (final f in Directory('.').listSync().whereType<File>()) if (RegExp(r'README(\.\w+)?\.md$').hasMatch(f.path)) f];
    expect(readmes, hasLength(12));
    for (final f in readmes) {
      final lines = f.readAsLinesSync();
      final start = lines.lastIndexWhere((l) => RegExp(r'^## 10\.').hasMatch(l));
      expect(start, isNonNegative, reason: f.path);
      final named = lines.skip(start).where((l) => l.contains('Keystore')).toList();
      expect(named, hasLength(1), reason: f.path);
      expect(named.single, allOf(contains('Android'), contains('iPhone'), contains('iPad')), reason: f.path);
    }
  });

  test('SECURITY.md names both, and every exception is still there', () {
    final lines = File('SECURITY.md').readAsLinesSync();
    expect(lines.where(_android.hasMatch), isNotEmpty, reason: 'the file was read');
    expect([for (final p in oneSided(lines)) p.length > 160 ? p.substring(0, 160) : p], isEmpty,
        reason: 'say what happens on an iPhone, or add it to the list with the reason');
    final all = [...lines, ...htmlParagraphs(File('play-store/privacy.html').readAsStringSync())];
    expect([for (final start in _androidOnly.keys) if (!all.any((l) => l.startsWith(start))) start], isEmpty);
  });
}
