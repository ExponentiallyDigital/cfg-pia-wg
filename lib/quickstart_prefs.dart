// quickstart_prefs.dart - remembers that the quick start pop-up is not to be shown again (ID-866).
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
// A file of its own, whose presence is the whole of what it says: router_prefs.dart holds the router address and nothing
// else. It is on the phone, not the router, because the pop-up shows before there is a router login, and someone using
// STANDALONE alone has no router.
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Filename under the app-support directory. It is written only when "Don't ask again" was ticked.
const String kQuickStartPrefsFile = 'quickstart-off';

class QuickStartPrefs {
  /// [directory] is a test seam, as in RouterPrefs: a test has no path_provider channel to answer it.
  QuickStartPrefs({Future<Directory> Function()? directory}) : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> _file() async => File('${(await _directory()).path}/$kQuickStartPrefsFile');

  /// Whether the pop-up has been turned off. Never throws: unreadable means it has not been.
  Future<bool> turnedOff() async {
    try {
      return await (await _file()).exists();
    } catch (_) {
      return false;
    }
  }

  /// Turns the pop-up off for good. Returns false when that could not be stored.
  Future<bool> turnOff() async {
    try {
      await (await _file()).create(recursive: true);
      return true;
    } catch (_) {
      return false;
    }
  }
}
