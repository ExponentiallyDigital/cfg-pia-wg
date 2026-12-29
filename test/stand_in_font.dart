// A font made in memory, with the line measurements of a phone's Chinese font and no pictures of characters (ID-1158).
// A helper, not a test.
//
// The test font's line is as tall as its size, and a phone's Chinese line is 1.448 times it (Noto Sans CJK, copied from the
// emulator on 2026-12-26: 1000 units, ascender 1160, descender 288). The main menu fitted in a test and scrolled on a
// phone for that reason alone. The real font is 20 MB and isn't in the repository; only its measurements decide a layout.
import 'package:flutter/services.dart';

const int _kUnitsPerEm = 1000;

/// Latin and punctuation get one advance width and Chinese another, close to the real faces, so lines break about where
/// they do on a phone.
const int _kLatinAdvance = 560, _kWideAdvance = 1000;

/// Loads the stand-in as [family], replacing whatever the test would draw it with.
Future<void> loadStandInFont(String family, {int ascender = 1160, int descender = 288}) async {
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(standInFont(ascender, descender))));
  await loader.load();
}

/// The bytes of a TrueType font with empty glyphs: 0 for a missing character, 1 for Latin, 2 for Chinese.
Uint8List standInFont(int ascender, int descender) {
  final head = _Table()
    ..u32(0x00010000)
    ..u32(0x00010000)
    ..u32(0)
    ..u32(0x5F0F3CF5)
    ..u16(3)
    ..u16(_kUnitsPerEm)
    ..zeros(16)
    ..i16(0)
    ..i16(-descender)
    ..i16(_kUnitsPerEm)
    ..i16(ascender)
    ..u16(0)
    ..u16(8)
    ..i16(2)
    ..i16(0)
    ..i16(0);
  final hhea = _Table()
    ..u32(0x00010000)
    ..i16(ascender)
    ..i16(-descender)
    ..i16(0)
    ..u16(_kWideAdvance)
    ..i16(0)
    ..i16(0)
    ..i16(_kWideAdvance)
    ..i16(1)
    ..zeros(14)
    ..u16(3);
  final maxp = _Table()
    ..u32(0x00010000)
    ..u16(3)
    ..zeros(8)
    ..u16(2)
    ..zeros(16);
  final hmtx = _Table()
    ..u16(_kWideAdvance)
    ..i16(0)
    ..u16(_kLatinAdvance)
    ..i16(0)
    ..u16(_kWideAdvance)
    ..i16(0);
  // Format 13: every character in a range maps to the one glyph.
  // Cyrillic and Arabic are as wide as Latin in a phone's monospace, and kana as wide as Chinese. Without them each letter
  // was drawn as the missing character, 1000 wide, and Russian looked cut off where it isn't (ID-1304).
  const ranges = [
    (0x20, 0x7E, 1), (0xA0, 0x24F, 1), (0x400, 0x4FF, 1), (0x600, 0x6FF, 1), (0x2000, 0x206F, 1),
    (0x3000, 0x30FF, 2), (0x4E00, 0x9FFF, 2), (0xFF00, 0xFFEF, 2),
  ];
  final cmap = _Table()
    ..u16(0)
    ..u16(1)
    ..u16(3)
    ..u16(10)
    ..u32(12)
    ..u16(13)
    ..u16(0)
    ..u32(16 + 12 * ranges.length)
    ..u32(0)
    ..u32(ranges.length);
  for (final (first, last, glyph) in ranges) {
    cmap
      ..u32(first)
      ..u32(last)
      ..u32(glyph);
  }
  final os2 = _Table()
    ..u16(4)
    ..i16(_kWideAdvance)
    ..u16(400)
    ..u16(5)
    ..zeros(60)
    ..i16(ascender)
    ..i16(-descender)
    ..i16(0)
    ..u16(ascender)
    ..u16(descender)
    ..zeros(18);
  final name = _Table()
    ..u16(0)
    ..u16(0)
    ..u16(6);
  final post = _Table()
    ..u32(0x00030000)
    ..zeros(28);
  return _assemble({
    'OS/2': os2,
    'cmap': cmap,
    'glyf': _Table()..zeros(4),
    'head': head,
    'hhea': hhea,
    'hmtx': hmtx,
    'loca': _Table()..zeros(8),
    'maxp': maxp,
    'name': name,
    'post': post,
  });
}

class _Table {
  final List<int> bytes = [];

  void u16(int v) => bytes.addAll([(v >> 8) & 0xFF, v & 0xFF]);
  void i16(int v) => u16(v & 0xFFFF);
  void u32(int v) => bytes.addAll([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);
  void zeros(int n) => bytes.addAll(List<int>.filled(n, 0));
}

/// The font file: a directory in tag order, then each table on a four-byte boundary.
Uint8List _assemble(Map<String, _Table> tables) {
  final directory = _Table()
    ..u32(0x00010000)
    ..u16(tables.length)
    ..u16(128)
    ..u16(3)
    ..u16(tables.length * 16 - 128);
  final body = _Table();
  final start = 12 + 16 * tables.length;
  tables.forEach((tag, table) {
    directory
      ..bytes.addAll(tag.codeUnits)
      ..u32(0)
      ..u32(start + body.bytes.length)
      ..u32(table.bytes.length);
    body
      ..bytes.addAll(table.bytes)
      ..zeros((4 - table.bytes.length % 4) % 4);
  });
  return Uint8List.fromList([...directory.bytes, ...body.bytes]);
}
