// log_size.dart - the size of the letters in the three logs, and remembering it (ID-1342).
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// One number for all three logs, kept in a file of its own in the app's private storage, as the language is. FORGET
// ROUTER IP leaves it.

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Filename under the app-support directory.
const String kLogSizeFile = 'log_size.txt';

const int kLogSizeMin = 8, kLogSizeMax = 33, kLogSizeDefault = 11;

/// The example lines of LOG DISPLAY SIZE, in English as a router writes them.
const String kLogExampleRoutine = 'Dec 28 03:40:00 Checking wgc5 pia-aus_melbourne';
const String kLogExampleError = 'Dec 28 03:40:12 No handshake';
const String kLogExampleSuccess = 'Dec 28 03:40:29 Reconfig SUCCESS';

/// [size] kept within what the logs offer.
int clampLogSize(num size) => size.round().clamp(kLogSizeMin, kLogSizeMax);

/// Reads and writes the picked size.
class LogSizePrefs {
  /// [directory] is a test seam. Under `flutter test` without one, the store is inert, as `LanguagePrefs` is.
  LogSizePrefs({Future<Directory> Function()? directory})
      : _directory = directory ?? (Platform.environment.containsKey('FLUTTER_TEST') ? _inert : getApplicationSupportDirectory);

  static Future<Directory> _inert() async => throw const FileSystemException('LogSizePrefs: no directory under flutter test');

  final Future<Directory> Function() _directory;

  Future<File> _file() async => File('${(await _directory()).path}/$kLogSizeFile');

  /// The saved size, or [kLogSizeDefault]. Never throws.
  Future<int> load() async {
    try {
      final n = int.tryParse((await (await _file()).readAsString()).trim());
      return n == null || n < kLogSizeMin || n > kLogSizeMax ? kLogSizeDefault : n;
    } catch (_) {
      return kLogSizeDefault;
    }
  }

  /// Keeps [size]. A failure leaves the size for this run only.
  Future<void> save(int size) async {
    try {
      await (await _file()).writeAsString('$size', flush: true);
    } catch (_) {}
  }
}
