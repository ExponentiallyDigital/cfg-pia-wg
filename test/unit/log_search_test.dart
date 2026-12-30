// test/unit/log_search_test.dart - what a log search finds, the saved letter size and a download's name (ID-1342).

import 'dart:io';
import 'dart:typed_data';

import 'package:cfg_pia_wg/log_download.dart';
import 'package:cfg_pia_wg/log_search.dart';
import 'package:cfg_pia_wg/log_size.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('findWords', () {
    test('finds every place, whatever the capitals', () {
      expect(findWords('Handshake 2s, handshake 4s', 'HANDSHAKE'), [(0, 9), (14, 23)]);
    });

    test('looks past the marks put round an address in Arabic', () {
      expect(findWords('to \u2066192.168.1.20\u2069 now', 'to 192'), [(0, 7)]);
    });

    test('no words find nothing', () => expect(findWords('anything', ''), isEmpty));
  });

  group('findInLog', () {
    const chunks = [
      [('No handshake', LogKind.error), ('Handshake 2s ago', LogKind.watchdog)],
      [('kernel: up', LogKind.router), ('Connected', LogKind.app)],
    ];
    List<(int, int)> found(LogQuery query) => [for (final h in findInLog(chunks, query, kRouterLogKinds)) (h.chunk, h.line)];

    test('words alone, oldest first', () => expect(found(LogQuery()..words = 'handshake'), [(0, 0), (0, 1)]));

    test('ticks alone mark whole lines', () {
      final query = LogQuery()..kinds.addAll([LogKind.error, LogKind.app]);
      expect(found(query), [(0, 0), (1, 1)]);
      expect(findInLog(chunks, query, kRouterLogKinds).first.start, isNull);
    });

    test('words and ticks together', () {
      expect(
          found(LogQuery()
            ..words = 'handshake'
            ..kinds.add(LogKind.error)),
          [(0, 0)]);
    });

    test('a tick for a type this log does not have is ignored', () {
      final query = LogQuery()..kinds.add(LogKind.warning);
      expect(query.isEmpty(kRouterLogKinds), isTrue);
      expect(found(query), isEmpty);
    });
  });

  group('the letter size', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('log_size'));
    tearDown(() => dir.deleteSync(recursive: true));
    LogSizePrefs prefs() => LogSizePrefs(directory: () async => dir);

    test('is 11 until one is saved', () async => expect(await prefs().load(), 11));

    test('is read back', () async {
      await prefs().save(20);
      expect(await prefs().load(), 20);
    });

    test('a size outside the limits is not believed', () async {
      for (final bad in ['7', '34', 'large', '']) {
        File('${dir.path}/$kLogSizeFile').writeAsStringSync(bad);
        expect(await prefs().load(), 11, reason: bad);
      }
    });

    test('is kept within 8 and 33', () {
      expect(clampLogSize(3), 8);
      expect(clampLogSize(12.4), 12);
      expect(clampLogSize(90), 33);
    });
  });

  group('a download', () {
    test('is named for the log and the minute, with no colon', () {
      expect(logFileName('watchdog-log_wgc5:pia-aus_melbourne', DateTime(2026, 12, 3, 8, 4)),
          'watchdog-log_wgc5-pia-aus_melbourne_2026-12-03_0804.txt');
    });

    test('says the folder where the phone tells it', () {
      String? said(String path) => savedFolder(Uri(scheme: 'file', path: path));
      expect(said('/document/primary:Download/a.txt'), 'Downloads');
      expect(said('/document/primary:Documents/logs/b.txt'), 'logs');
      expect(said('/document/raw:/storage/emulated/0/Download/a.txt'), 'Downloads');
      expect(said('/document/msf:1000000123'), 'Downloads');
      expect(said('/document/25'), 'Downloads', reason: 'what Android 17 gave for a file saved to Downloads');
      expect(said('/private/var/mobile/Containers/Shared/AppGroup/x/File Provider Storage/a.txt'), isNull);
      expect(said('/document/acc=1;doc=encoded'), isNull, reason: 'a drive that names nothing');
    });

    test('a cancelled save window saves nothing and says nothing', () async {
      final was = logSaver;
      addTearDown(() => logSaver = was);
      logSaver = (_, _) async => null;
      expect(await saveLog('a.txt', 'text'), isNull);
    });

    test('hands the whole text to the save window', () async {
      final was = logSaver;
      addTearDown(() => logSaver = was);
      Uint8List? got;
      logSaver = (name, bytes) async {
        got = bytes;
        return Uri.parse('file:///document/primary:Download/$name');
      };
      expect(await saveLog('a.txt', 'PIA user p1234567'), (folder: 'Downloads'));
      expect(String.fromCharCodes(got!), 'PIA user p1234567', reason: 'nothing is taken out of a download');
    });
  });
}
