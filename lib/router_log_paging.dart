// router_log_paging.dart - reading a very large router log backwards, in pages.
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
// `/tmp/syslog.log` reached 512 KB on the maintainer's router in a day, and the firmware rotates it
// to `syslog.log-1` rather than truncating - so the history a user wants can span two files and
// three quarters of a megabyte. Pulling all of that over SSH and putting it in one text widget on a
// phone is not something to do on screen entry.
//
// So it is read in pages, newest first, and older pages are fetched only when the reader scrolls
// back far enough to need them. The paging is pure so it can be tested without a router: this file
// decides WHICH bytes to ask for, and the screen does the asking.
import 'dart:math';

/// One page. 32 KB is roughly 400-600 lines of the router's log - a comfortable screen's worth of
/// scrollback, and small enough that fetching one is not felt.
const int kLogPageBytes = 32768;

/// One piece of a reading of the whole log, which is not drawn until all of it is here. Each piece is a round trip to the
/// router, so they are large, and there are still a few of them for the progress bar and STOP.
const int kLogPieceBytes = 8 * kLogPageBytes;

/// The live log, then the rotated one. Both are read the same way; the second simply continues
/// where the first runs out, which is what makes "scroll back far enough" reach yesterday.
const List<String> kRouterLogFiles = ['/tmp/syslog.log', '/tmp/syslog.log-1'];

/// Asks the router for the size of each log file that exists, in one round trip.
///
/// A file that is absent contributes nothing rather than an error: the rotated log only appears
/// once the live one has filled up at least once, so its absence is the ordinary case on a router
/// that rebooted recently.
String buildLogSizesCommand([List<String> files = kRouterLogFiles]) =>
    files.map((f) => "[ -f '$f' ] && wc -c < '$f' || echo 0").join('; ');

/// Parses [buildLogSizesCommand]'s output: one byte count per line, in the order asked for.
List<int> parseLogSizes(String raw, {int expected = 2}) {
  final out = <int>[];
  for (final line in raw.split('\n')) {
    final n = int.tryParse(line.trim());
    if (n != null) out.add(n);
  }
  while (out.length < expected) {
    out.add(0);
  }
  return out.take(expected).toList();
}

/// Which bytes of which file a page covers.
/// Who wrote a syslog line, as far as this app can tell.
enum RouterLogSource {
  /// Neither this app nor its watchdog - the firmware, the kernel, dropbear, everything else.
  other,

  /// This app, over SSH.
  app,

  /// The watchdog script running on the router.
  watchdog,
}

/// Both the app and the deployed watchdog write to syslog under the tag `cfg-pia-wg`. The script
/// prefixes every line with its interface, and that prefix is the only thing separating them:
///
/// ```text
/// cfg-pia-wg: wgc1: Checking wgc1 pia-region_name connectivity   <- the watchdog, on the router
/// cfg-pia-wg: Laptop (192.168.1.20) -> wgc5 reassigned           <- this app, over SSH
/// ```
///
/// Giving the script a tag of its own would be unambiguous, but a tag change only reaches a router
/// on the next watchdog deploy, so every router already in the field would go on emitting the old
/// one. This costs nothing and works today.
RouterLogSource classifyLogLine(String line) {
  final m = _tagPattern.firstMatch(line);
  if (m == null) return RouterLogSource.other;
  return m.group(1) == null ? RouterLogSource.app : RouterLogSource.watchdog;
}

/// True for a line this app or its watchdog wrote that reports a fault, which the router log screen
/// shows in red. Only OUR lines: the firmware says "failed" about plenty of things that are none of
/// this app's business, and turning those red would bury the ones that are.
///
/// Matched on the wording the app and the script actually use - "ERROR", "failed", "Connectivity
/// lost", "down or absent", "never answered", "no Internet" - rather than on a new tag, which would
/// only reach a router on its next watchdog deploy.
bool isRouterLogError(String line) => classifyLogLine(line) != RouterLogSource.other && readsAsError(line);

/// Whether [text] is worded as a fault. Shared with the watchdog log, so a line is red on both screens
/// or on neither (ID-158).
bool readsAsError(String text) => _errorPattern.hasMatch(text);

/// How one line of the watchdog's own log reads (ID-117, ID-158): a fault, a rebuild that worked, or neither. The watchdog log
/// screen and the HTML alert email (ID-884) both colour a line from this, so a line looks the same in both.
enum WatchdogLogTone { error, success, normal }

/// The tone of [line]: red for a fault by [readsAsError]'s own rule, teal for a rebuild that worked or an alert that got out.
WatchdogLogTone watchdogLogTone(String line) {
  if (readsAsError(line)) return WatchdogLogTone.error;
  if (_wdSuccessPattern.hasMatch(line)) return WatchdogLogTone.success;
  return WatchdogLogTone.normal;
}

final RegExp _wdSuccessPattern = RegExp(r'Deploy SUCCESS|Reconfig SUCCESS|Alert email sent \(SUCCESS\)');

/// The two patterns of [watchdogLogTone] as POSIX extended expressions, for the watchdog script that colours the alert email's
/// log box in shell (ID-885): `grep -iE` with the first, which has no `\b` because BusyBox's regex may not know it, and `grep -E` with
/// the second. A test runs both against the Dart ones on the same lines.
const String kShellLogErrorPattern =
    '(^|[^A-Za-z0-9_])(error|failed)([^A-Za-z0-9_]|\$)|connectivity lost|down or absent|never answered|no internet';
const String kShellLogSuccessPattern = r'Deploy SUCCESS|Reconfig SUCCESS|Alert email sent \(SUCCESS\)';

final RegExp _errorPattern = RegExp(
  r'\berror\b|\bfailed\b|connectivity lost|down or absent|never answered|no internet',
  caseSensitive: false,
);

final RegExp _tagPattern = RegExp(r'cfg-pia-wg:\s*(wgc\d+:)?');

class LogPage {
  const LogPage({
    required this.file,
    required this.fromEnd,
    required this.length,
    required this.reachesStart,
    required this.size,
    required this.liveSize,
  });

  /// How big [file] and the live log were when the reading began.
  final int size, liveSize;

  /// The file to read.
  final String file;

  /// How many bytes from the END of that file this page ENDS at. Page 0 ends at the end.
  final int fromEnd;

  /// How many bytes this page holds.
  final int length;

  /// True when this page reaches byte 0 of its file, so the file has nothing older left.
  final bool reachesStart;

  /// The command that fetches it, doing the work on the router so only [length] bytes cross SSH.
  ///
  /// `head -c N | tail -c M` rather than `dd` or `tail -c +N`: BusyBox has both of these and they
  /// need no arithmetic on the router. The bytes are counted from the file's START, at the size it had when the reading
  /// began: counted from its end, every line the router added meanwhile moved the later pages along, repeating some
  /// lines and losing others, which a reading of the whole log would do for certain (ID-1342). A live log now shorter
  /// than it was has been rotated, and the page says so instead of answering with another log's bytes.
  ///
  /// Wrapped in `[` and `]`, which [textOf] takes off again. Every command's output is trimmed of
  /// whitespace at both ends before the app sees it, and a page cut at a byte offset can start or
  /// end on a space or a line break - which was then lost, joining two words or two lines at every
  /// page boundary. Nothing trims through a bracket.
  String get command => "if [ \$(wc -c < '${kRouterLogFiles.first}') -lt $liveSize ]; then printf '$kLogRotated'; "
      "else printf '['; head -c ${size - fromEnd} '$file' 2>/dev/null | tail -c $length; printf ']'; fi";

  /// The page's text out of [answer], [command]'s output, or null when it isn't all there: [command] hides what `head` and
  /// `tail` say, and a connection lost on the way ends the output early. Either is an error, never an empty page, or a
  /// download would have a hole in it and say nothing.
  String? textOf(String answer) =>
      answer.length > 2 && answer.startsWith('[') && answer.endsWith(']') ? answer.substring(1, answer.length - 1) : null;
}

/// What [LogPage.command] answers when the router has rotated its log since the reading began.
const String kLogRotated = 'ROTATED';

/// The next page to fetch, or null when there is nothing older to read.
///
/// [consumed] is how many bytes have already been read from each file, in the order of [sizes].
/// Pages walk backwards through the first file, then backwards through the second.
LogPage? nextLogPage({
  required List<int> sizes,
  required List<int> consumed,
  List<String> files = kRouterLogFiles,
  int bytes = kLogPageBytes,
}) {
  for (var i = 0; i < files.length && i < sizes.length; i++) {
    final size = sizes[i];
    final done = i < consumed.length ? consumed[i] : 0;
    if (done >= size) continue; // this file is exhausted, fall through to the older one
    final length = min(bytes, size - done);
    return LogPage(
      file: files[i],
      fromEnd: done,
      length: length,
      reachesStart: done + length >= size,
      size: size,
      liveSize: sizes.first,
    );
  }
  return null;
}

/// A page split into the fragment it starts with and the complete lines after it.
///
/// Every page except the one that reaches the start of its file begins mid-line, because the cut is
/// made at a byte offset rather than a line boundary. That fragment is the END of the line the next
/// older page finishes with, so it is held back rather than shown - half a line at the top of the
/// screen reads as corruption - and joined onto that older page when it loads.
///
/// It used to be dropped. The older page then ended on half a line with no line break, which ran
/// into the next page's first line, and the rest of the cut line was lost:
/// `cfg-pia-wg: wgc1: WaSep 27 03:00:00 cfg-pia-wg: wgc3: ...`. Seen on screen and in COPY on
/// 2026-09-27, and first mistaken for watchdogs writing over each other.
({String fragment, String lines}) splitPage(String page, {required bool reachesStart}) {
  if (reachesStart) return (fragment: '', lines: page);
  final nl = page.indexOf('\n');
  if (nl < 0) return (fragment: page, lines: '');
  return (fragment: page.substring(0, nl + 1), lines: page.substring(nl + 1));
}

/// [splitPage]'s complete lines alone, for a page shown without the one below it.
String trimPartialFirstLine(String page, {required bool reachesStart}) =>
    splitPage(page, reachesStart: reachesStart).lines;

/// How far back the router's log has been read, from the newest line there was when it began.
class LogReading {
  LogReading(this.sizes);

  /// How big each of [kRouterLogFiles] was then.
  final List<int> sizes;
  final List<int> _consumed = [0, 0];

  /// The start of the oldest page read, up to its first line break: the end of a line whose beginning is in the page
  /// before it, not read yet. Joined onto that page when it comes.
  String _held = '';

  /// The next page to read, at most [bytes] long, or null at the start of the log.
  LogPage? next({int bytes = kLogPageBytes}) => nextLogPage(sizes: sizes, consumed: _consumed, bytes: bytes);

  bool get complete => next() == null;
  int get readKb => (_consumed[0] + _consumed[1]) ~/ 1024;
  int get totalKb => (sizes[0] + sizes[1]) ~/ 1024;

  /// Takes in [page]'s [text], and gives the whole lines that go above everything read before.
  ///
  /// The page ends exactly where the held fragment begins, byte for byte, so the two together are the line the cut went
  /// through. A page that starts a new file holds nothing.
  String add(LogPage page, String text) {
    final split = splitPage(text + _held, reachesStart: page.reachesStart);
    _held = split.fragment;
    _consumed[kRouterLogFiles.indexOf(page.file)] += page.length;
    return split.lines;
  }
}
