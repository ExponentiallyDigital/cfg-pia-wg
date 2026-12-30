// log_download.dart - saving a log where the reader chooses, and saying where that was (ID-1342).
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
// The phone's own save window, through the file_picker package, so the app asks for no permission to write anywhere.
// Nothing is taken out of the text: that is what a download is for, and the pop-up before it says so.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Opens the save window. Null when the reader cancelled.
typedef LogSaver = Future<Uri?> Function(String name, Uint8List bytes);

/// Replaced by tests, which have no save window.
@visibleForTesting
LogSaver logSaver = _pickAndSave;

Future<Uri?> _pickAndSave(String name, Uint8List bytes) => FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'text/plain');

/// A saved log, and the folder it went to, or null where the phone doesn't tell.
typedef SavedLog = ({String? folder});

/// Saves [text], offering [name]. Null when the reader cancelled.
Future<SavedLog?> saveLog(String name, String text) async {
  final uri = await logSaver(name, utf8.encode(text));
  return uri == null ? null : (folder: savedFolder(uri));
}

/// `router-log_2026-12-30_1842.txt`. A colon isn't allowed in a file's name, so a VPN's label takes a dash.
String logFileName(String prefix, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  final safe = prefix.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-');
  return '${safe}_${now.year}-${two(now.month)}-${two(now.day)}_${two(now.hour)}${two(now.minute)}.txt';
}

/// Folders whose names mean nothing to the reader: an app's own, or a cloud drive's inner one.
final RegExp _innerFolder = RegExp(r'^(File Provider Storage|com~apple~CloudDocs|tmp|Documents|[0-9A-Fa-f]{8}-[0-9A-Fa-f-]{27})$');

/// The folder [uri] is in, as the phone names it, or null where the address doesn't tell.
String? savedFolder(Uri uri) {
  var path = uri.path;
  try {
    path = Uri.decodeComponent(path);
  } catch (_) {}
  // Android's `/document/primary:Download/x.txt`, `/document/raw:/storage/.../Download/x.txt`, and a number alone, `25` or
  // `msf:37`, which is how its Downloads names a file (seen on the emulator, Android 17, 2026-12-30).
  if (RegExp(r'/document/(ms[fd]:)?\d+$').hasMatch(path)) return 'Downloads';
  final parts = path.substring(path.lastIndexOf(':') + 1).split('/').where((p) => p.isNotEmpty).toList();
  if (parts.length < 2 || !parts.last.contains('.')) return null;
  final folder = parts[parts.length - 2];
  if (folder == 'document' || _innerFolder.hasMatch(folder)) return null;
  // Android's folder is called Download and shown as Downloads.
  return folder == 'Download' ? 'Downloads' : folder;
}
