// script_fingerprint.dart - a short fingerprint of the code in each script the app writes to the router, so two
// binaries of the same build can be told apart (ID-839).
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
// The check at the first connection (ID-487) replaces a script whose header names an older build. A build in progress
// keeps its number through many binaries, so a router kept the guard an earlier binary of build 607 wrote on 2026-12-03,
// without ID-823's record, through a login on 2026-12-11. The header now ends with this fingerprint, after the `;` that
// ends the version, so the version's readers don't see it, and the check also replaces a same-build script whose
// fingerprint differs. It finds a change, nothing more: FNV-1a, not a security hash, and it needs no package.

/// The header placeholder each script template carries, replaced by its fingerprint.
const String kFingerprintPlaceholder = '[__FP__]';

/// Eight hex digits of FNV-1a over [text]'s UTF-16 code units.
String scriptFingerprint(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

final RegExp _fingerprint = RegExp(r'\[([0-9a-f]{8})\]\s*$');

/// The fingerprint at the end of a script's header line, or null for a script written before build 607 had one.
String? parseScriptFingerprint(String headerLine) => _fingerprint.firstMatch(headerLine)?.group(1);
