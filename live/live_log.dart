// live/live_log.dart - where a live test's log goes: one folder, one form of name (ID-1276).
//
// The log holds real addresses, so it stays in .claude/testing/, which git ignores. Until 2026-12-28 each live test named
// its own file at the top of that folder, among the run sheets and notes.
import 'dart:io';

/// The folder every live test's log is written to.
const String kLiveLogDir = '.claude/testing/logs';

/// The log file of the live test [test] that ended at [now], in [dir], which is made if it isn't there:
/// `2026-12-28_143005_live-app.log`.
File liveLogFile(String test, {DateTime? now, String dir = kLiveLogDir}) {
  final at = (now ?? DateTime.now()).toIso8601String().substring(0, 19).replaceAll(':', '').replaceFirst('T', '_');
  final file = File('$dir/${at}_live-$test.log');
  file.parent.createSync(recursive: true);
  return file;
}
