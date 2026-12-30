// test/release/picture_build.dart - the build every README and store picture is drawn at (ID-949, ID-950).
//
// Everything a picture says about the build comes from here, the header's version, the invented logs' and the emails'
// alike, so a redraw can't leave an old one behind. The day is the newest CHANGELOG block's: a log older than its own
// script is as wrong as an old version.
import 'dart:convert';
import 'dart:io';

import '../../tool/patient_save.dart';

final RegExpMatch pictureVersion =
    RegExp(r'^version:\s*([\d.]+)\.(\d+)\+(\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!;

/// `v0.8.248 build 618`.
final String pictureLabel = 'v${pictureVersion.group(1)}.${pictureVersion.group(2)} build ${pictureVersion.group(3)}';

/// The build before it, for the older script that ABOUT offers to update.
final String pictureLabelBefore =
    'v${pictureVersion.group(1)}.${int.parse(pictureVersion.group(2)!) - 1} build ${int.parse(pictureVersion.group(3)!) - 1}';

/// `2026-12-19`.
final String pictureIsoDay =
    RegExp(r'^(\d{4}-\d{2}-\d{2}) v[\d.]+ build \d+', multiLine: true).firstMatch(File('CHANGELOG.md').readAsStringSync())!.group(1)!;

final String pictureDay = _syslogDay(DateTime.parse('${pictureIsoDay}T12:00:00Z'));
final String pictureDayBefore = _syslogDay(DateTime.parse('${pictureIsoDay}T12:00:00Z').subtract(const Duration(days: 1)));

/// The router log's own form of a date: `Dec 19`, and `Dec  9` with two spaces.
String _syslogDay(DateTime d) =>
    '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${'${d.day}'.padLeft(2)}';

/// Records that [path] was drawn at this build, which scripts/check_pictures.py then reads in the picture (ID-1350).
void recordPicture(String path) {
  final file = File('test/release/picture_builds.json');
  final builds = file.existsSync() ? Map<String, dynamic>.from(jsonDecode(file.readAsStringSync()) as Map) : <String, dynamic>{};
  builds[path] = pictureLabel;
  final sorted = {for (final k in builds.keys.toList()..sort()) k: builds[k]};
  savePatiently(file, '${const JsonEncoder.withIndent('  ').convert(sorted)}\n');
}
